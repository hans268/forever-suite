-- The shared auction house request gate: pure state machine (no game API; time and client calls are injected).
-- Ported from Salvager's Queue.lua (MIT, (c) 2026 rojo; see LICENSE-THIRD-PARTY.md), to Rook's spec
-- (rook/ah-queue-spec.md) and the core design doc. ../AH.lua wires it to the client.
--
-- Hard rules (PR blockers):
-- 1. One message in flight. The next goes only when the last was answered or timed out AND the lock is ready.
-- 2. Never a second SendSearchQuery for an item the client holds results for: refresh it instead.
-- 3. No purchase or post call here. Buying lives in AH.lua's buy section, inside a click.
-- 4. Every addon's searches count toward the rolling 60 s budget (AH.lua hooks the client calls).
--
-- env = {
--   now()            seconds (GetTime)
--   ready()          C_AuctionHouse.IsThrottledMessageSystemReady()
--   send(action, t)  does the client call; action = "search" | "refresh" | "sell" | "browse"
--   collect(t)       reads the client's results for task t -> normalised result table
--   notify(state, message)  queue state changes ("stuck", "ok")
--   onError(err)     a callback raised
-- }
local _, ns = ...

local Q = {}
Q.__index = Q
ns.QueueCore = Q

Q.REPLY_TIMEOUT = 3      -- s to wait for an answer (~0.3 s normally, >2 s while purchases resolve)
Q.MAX_TRIES = 2          -- times a request is sent again after no answer
Q.DROP_WINDOW = 2        -- a THROTTLED_MESSAGE_DROPPED this soon after our send is about ours
Q.DROP_RESENDS = 2       -- times a dropped request is sent again
Q.LOCK_FORCE = { 1.2, 2, 4 } -- s of a shut lock before one request goes anyway (then backing off)
Q.CLICK_GAP = 0.5        -- s after the lock opens kept free for the player's Buy click while a module is armed
Q.WATCHDOG = 30          -- s of a shut lock with nothing in flight before the queue stops and says so
Q.BUDGET_WINDOW = 60     -- s of the rolling budget
Q.BUDGET_SOFT = 80       -- sends (all addons) per window before we wait; documented limit is 100/min
Q.CACHE_GAP = 0.1        -- an answer this soon after a refresh is the client's cache, not the answer
Q.FOREIGN_TIMEOUT = 3    -- s another addon's request holds the slot without an answer

local PRIO = { click = 1, scan = 2, shop = 3 }
Q.PRIO = PRIO

Q.STUCK_MESSAGE = "Auction house requests are stuck. Close and reopen the auction house; if that fails, restart the game."

-- Keys. Gear is keyed by item and suffix ("of the Bear" and "of the Eagle" share an item ID).
-- A sell search returns every suffix in one reply, so it is keyed by item only.
function Q.Key(kind, item)
  if kind == "commodity" then
    local id = type(item) == "table" and item.itemID or item
    return id and ("c:" .. id) or nil
  elseif kind == "item" then
    return type(item) == "table" and ("i:%d:%d"):format(item.itemID or 0, item.itemSuffix or 0) or nil
  elseif kind == "sell" then
    local id = type(item) == "table" and item.itemID or item
    return id and ("s:" .. id) or nil
  end
  return nil -- browse: never coalesced or cached
end

function Q.New(env)
  return setmetatable({
    env = env, open = false, state = "ok",
    waiting = {}, flying = nil, byId = {}, nextId = 0,
    held = {}, cache = {}, window = {}, armed = {},
    shutSince = nil, forced = 0, openAt = nil, seenShut = false, notReadySince = nil,
    sending = false,
  }, Q)
end

------------------------------------------------------------------ helpers

local function safeCall(self, fn, ...)
  local args = { n = select("#", ...), ... }
  return xpcall(function() return fn(unpack(args, 1, args.n)) end, function(err)
    if self.env.onError then self.env.onError(err) end
    return err
  end)
end

local function insert(self, task, front)
  local at = #self.waiting + 1
  for i, t in ipairs(self.waiting) do
    if t.prio > task.prio or (front and t.prio == task.prio) then
      at = i
      break
    end
  end
  table.insert(self.waiting, at, task)
end

local function removeWaiting(self, task)
  for i = #self.waiting, 1, -1 do
    if self.waiting[i] == task then
      table.remove(self.waiting, i)
    end
  end
end

local function findWaiting(self, key)
  if not key then return nil end
  for _, t in ipairs(self.waiting) do
    if t.key == key then return t end
  end
end

local function finish(self, task, ok, payload, fromCache, age)
  for _, w in ipairs(task.waiters) do
    self.byId[w.id] = nil
  end
  local waiters = task.waiters
  task.waiters = {}
  for _, w in ipairs(waiters) do
    if ok then
      safeCall(self, w.onResult, payload, { fromCache = fromCache or false, age = age or 0, requestId = w.id })
    elseif w.onFail then
      safeCall(self, w.onFail, payload)
    end
  end
end

local function prune(self, now)
  local keep = {}
  for _, at in ipairs(self.window) do
    if now - at < Q.BUDGET_WINDOW then keep[#keep + 1] = at end
  end
  self.window = keep
end

local function collect(self, task)
  local ok, result = safeCall(self, self.env.collect, task)
  if ok and type(result) == "table" then return result end
  return nil
end

------------------------------------------------------------------ requests

-- req = { owner, kind = "commodity"|"item"|"sell"|"browse", itemKey (or itemID for commodity/sell), query,
--         priority = "click"|"scan"|"shop", maxAge = s, onResult(result, meta), onFail(reason) }
-- Returns a request id. onFail reasons: "ahClosed", "timeout", "dropped", "watchdog", "error".
function Q:Request(req)
  assert(type(req) == "table" and req.owner and PRIO[req.priority or "scan"] and type(req.onResult) == "function",
    "AH:Request{owner, kind, priority, onResult}")
  self.nextId = self.nextId + 1
  local id = self.nextId
  local waiter = { id = id, owner = req.owner, onResult = req.onResult, onFail = req.onFail }
  local item = req.itemKey or req.itemID
  local key = Q.Key(req.kind, item)
  if req.kind ~= "browse" and not key then
    error("AH:Request needs an itemKey or itemID for kind " .. tostring(req.kind), 2)
  end
  if not self.open then
    if waiter.onFail then safeCall(self, waiter.onFail, "ahClosed") end
    return id
  end
  local now = self.env.now()
  if key and req.maxAge then
    local c = self.cache[key]
    if c and now - c.at <= req.maxAge then
      safeCall(self, waiter.onResult, c.result, { fromCache = true, age = now - c.at, requestId = id })
      return id
    end
  end
  local prio = PRIO[req.priority or "scan"]
  local f = self.flying
  if key and f and not f.foreign and f.key == key then
    f.waiters[#f.waiters + 1] = waiter
    self.byId[id] = f
    return id
  end
  local task = findWaiting(self, key)
  if task then
    task.waiters[#task.waiters + 1] = waiter
    if prio < task.prio then
      task.prio = prio
      removeWaiting(self, task)
      insert(self, task)
    end
  else
    task = { key = key, kind = req.kind, itemKey = type(item) == "table" and item or nil,
      itemID = type(item) == "number" and item or (type(item) == "table" and item.itemID or nil),
      query = req.query, prio = prio, waiters = { waiter }, tries = 0, resends = 0 }
    insert(self, task)
  end
  self.byId[id] = task
  self:Pump()
  return id
end

local function dropWaiter(self, task, id)
  for i = #task.waiters, 1, -1 do
    if task.waiters[i].id == id then table.remove(task.waiters, i) end
  end
  if #task.waiters == 0 and task ~= self.flying then
    removeWaiting(self, task)
  end
end

-- Callbacks of a cancelled request are never called. A request in flight still lands (it cannot be unsent).
function Q:Cancel(id)
  local task = self.byId[id]
  if not task then return end
  self.byId[id] = nil
  dropWaiter(self, task, id)
end

function Q:CancelOwner(owner)
  local ids = {}
  for id, task in pairs(self.byId) do
    for _, w in ipairs(task.waiters) do
      if w.id == id and w.owner == owner then ids[#ids + 1] = id end
    end
  end
  for _, id in ipairs(ids) do self:Cancel(id) end
end

function Q:SetBuyArmed(owner, on)
  self.armed[owner] = on and true or nil
end

local function anyArmed(self)
  return next(self.armed) ~= nil
end

------------------------------------------------------------------ the lock

local function lockOpen(self, now)
  if self.env.ready() then
    self.shutSince, self.forced = nil, 0
    return true
  end
  self.shutSince = self.shutSince or now
  local wait = Q.LOCK_FORCE[math.min(self.forced + 1, #Q.LOCK_FORCE)]
  if now - self.shutSince >= wait then
    self.forced = self.forced + 1
    self.shutSince = now
    return true, true
  end
  return false
end

-- The lock opened (THROTTLED_SYSTEM_READY, or seen open after being shut): start of the click gap.
function Q:OnLockReady()
  self.openAt = self.env.now()
  self.seenShut = false
end

local function trackLock(self, now)
  if self.env.ready() then
    if self.seenShut then
      self.openAt, self.seenShut = now, false
    end
  else
    self.seenShut = true
  end
end

local function watch(self, now)
  if self.env.ready() then
    self.notReadySince = nil
    if self.state == "stuck" then
      self.state = "ok"
      if self.env.notify then self.env.notify("ok") end
    end
    return
  end
  self.notReadySince = self.notReadySince or now
  if self.state ~= "stuck" and now - self.notReadySince >= Q.WATCHDOG then
    self.state = "stuck"
    local waiting = self.waiting
    self.waiting = {}
    for _, t in ipairs(waiting) do finish(self, t, false, "watchdog") end
    if self.env.notify then self.env.notify("stuck", Q.STUCK_MESSAGE) end
  end
end

------------------------------------------------------------------ sending

local function actionFor(self, task)
  if task.kind == "browse" then return "browse" end
  if self.held[task.key] then return "refresh" end
  return task.kind == "sell" and "sell" or "search"
end

local function expire(self, now)
  local f = self.flying
  if not f or now - f.sentAt < f.timeout then return end
  self.flying = nil
  if f.foreign then return end
  if f.action == "refresh" then
    -- A refresh with no event: use what the client holds, if it holds anything (Salvager).
    local result = collect(self, f)
    if result and result.rows and #result.rows > 0 then
      self.cache[f.key] = { result = result, at = now }
      finish(self, f, true, result)
      return
    end
    -- It holds nothing after all (e.g. after the AH was reopened): search again, not refresh.
    self.held[f.key] = nil
  end
  if f.tries < Q.MAX_TRIES then
    f.tries = f.tries + 1
    insert(self, f, true)
  else
    finish(self, f, false, "timeout")
  end
end

function Q:Pump()
  if not self.open then return end
  local now = self.env.now()
  trackLock(self, now) -- also while a request is in flight: the lock usually shuts and reopens then
  expire(self, now)
  if self.flying then return end
  watch(self, now)
  if self.state == "stuck" then return end
  local task = self.waiting[1]
  if not task then
    self.shutSince = nil
    return
  end
  prune(self, now)
  if #self.window >= Q.BUDGET_SOFT then return end
  if anyArmed(self) and task.prio ~= PRIO.click and self.openAt and now - self.openAt < Q.CLICK_GAP then
    return
  end
  local open = lockOpen(self, now)
  if not open then return end
  table.remove(self.waiting, 1)
  task.action = actionFor(self, task)
  task.sentAt, task.timeout = now, Q.REPLY_TIMEOUT
  self.flying = task
  self.window[#self.window + 1] = now
  self.sending = true
  local ok, err = pcall(self.env.send, task.action, task)
  self.sending = false
  if not ok then
    self.flying = nil
    if self.env.onError then self.env.onError(err) end
    finish(self, task, false, "error")
  end
end

------------------------------------------------------------------ client events (from AH.lua)

-- Another addon (or Blizzard's UI) sent a request. kind = "search" | "sell" | "browse" | "refresh".
-- keys = list of queue keys it touches (marked as held for searches).
function Q:NoteSend(kind, keys)
  if self.sending then return end -- our own send, already counted
  local now = self.env.now()
  self.window[#self.window + 1] = now
  if kind == "browse" and self.flying and not self.flying.foreign and self.flying.kind == "browse" then
    self.flying.tainted = true
  end
  if kind == "search" or kind == "sell" then
    for _, k in ipairs(keys or {}) do self.held[k] = true end
  end
  if self.open and not self.flying then
    self.flying = { foreign = true, kind = kind, keys = keys or {}, sentAt = now, timeout = Q.FOREIGN_TIMEOUT,
      waiters = {} }
  end
end

local function matches(f, kind, key)
  if kind == "browse" then return f.kind == "browse" end
  local sellKey = kind == "item" and key and ("s:" .. key:match("^i:(%d+)")) or nil
  if f.foreign then
    for _, k in ipairs(f.keys) do
      if k == key or k == sellKey then return true end
    end
    return false
  end
  if f.key == key then return true end
  -- A sell search's reply arrives as an item reply.
  return f.kind == "sell" and sellKey ~= nil and f.key == sellKey
end

-- A result event. kind = "commodity" | "item" | "browse"; key = Q.Key of the event's item (nil for browse).
function Q:OnAnswer(kind, key)
  local now = self.env.now()
  if key then self.held[key] = true end
  local f = self.flying
  if f and matches(f, kind, key) then
    if f.foreign then
      self.flying = nil
    else
      if f.action == "refresh" and now - f.sentAt < Q.CACHE_GAP then
        return -- the client's cached answer; the real one follows
      end
      self.flying = nil
      if f.tainted then
        -- Another addon browsed while ours was in flight: this reply may be theirs. Ask again.
        f.tainted = false
        f.tries = f.tries + 1
        if f.tries <= Q.MAX_TRIES then
          insert(self, f, true)
        else
          finish(self, f, false, "error")
        end
        self:Pump()
        return
      end
      if f.key then self.held[f.key] = true end -- covers sell searches, whose reply carries an item key
      local result = collect(self, f)
      if result then
        if f.key then self.cache[f.key] = { result = result, at = now } end
        finish(self, f, true, result)
      else
        finish(self, f, false, "error")
      end
    end
    self:Pump()
    return
  end
  -- A late answer to a request waiting to be sent again: use it instead.
  local t = findWaiting(self, key)
  if t and t.tries > 0 then
    removeWaiting(self, t)
    local result = collect(self, t)
    if result then
      self.cache[t.key] = { result = result, at = now }
      finish(self, t, true, result)
    end
  end
end

function Q:OnDropped()
  local f = self.flying
  local now = self.env.now()
  if not f or f.foreign or now - f.sentAt > Q.DROP_WINDOW then return end
  self.flying = nil
  if f.resends < Q.DROP_RESENDS then
    f.resends = f.resends + 1
    insert(self, f, true)
  else
    finish(self, f, false, "dropped")
  end
  self:Pump()
end

function Q:SetOpen(open)
  if open then
    self.open, self.state = true, "ok"
    self.notReadySince, self.shutSince, self.forced = nil, nil, 0
    return
  end
  self.open = false
  local tasks = self.waiting
  self.waiting = {}
  if self.flying and not self.flying.foreign then
    tasks[#tasks + 1] = self.flying
  end
  self.flying = nil
  for _, t in ipairs(tasks) do finish(self, t, false, "ahClosed") end
  self.cache = {}
  self.armed = {}
  self.byId = {}
  -- `held` is kept: whether the client still holds results after a reopen is unverified; a refresh that gets
  -- no answer falls back to a full search (see expire), so either way nothing hangs.
end

function Q:CanSendNow()
  return self.open and self.state ~= "stuck" and not self.flying and self.env.ready() and true or false
end

function Q:Stats()
  prune(self, self.env.now())
  return { inFlight = self.flying and 1 or 0, queued = #self.waiting, used60s = #self.window,
    state = self.state, open = self.open }
end
