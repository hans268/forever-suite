local H = dofile("addon/spec/helper.lua")

-- A fake client for the pure queue: a clock, a lock, a log of sends, and results per key.
local function setup()
  local Q = H.loadPure("Util", "QueueCore").QueueCore
  local env = { t = 0, isReady = true, sends = {}, results = {}, errors = {}, notes = {} }
  env.now = function() return env.t end
  env.ready = function() return env.isReady end
  env.send = function(action, task) env.sends[#env.sends + 1] = { action = action, key = task.key, kind = task.kind } end
  env.collect = function(task)
    return { rows = env.results[task.key or "browse"] or {}, key = task.key }
  end
  env.notify = function(state, msg) env.notes[#env.notes + 1] = { state, msg } end
  env.onError = function(err) env.errors[#env.errors + 1] = err end
  local q = Q.New(env)
  q:SetOpen(true)
  return q, env, Q
end

local function req(kind, id, extra)
  local r = { owner = "Disenchant", kind = kind, priority = "scan", got = {}, failed = {} }
  if kind == "item" then r.itemKey = { itemID = id, itemLevel = 20, itemSuffix = 0 } else r.itemID = id end
  r.onResult = function(result, meta) r.got[#r.got + 1] = { result = result, meta = meta } end
  r.onFail = function(reason) r.failed[#r.failed + 1] = reason end
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end

describe("AH queue core", function()
  it("keeps exactly one request in flight", function()
    local q, env = setup()
    q:Request(req("commodity", 1))
    q:Request(req("commodity", 2))
    q:Request(req("commodity", 3))
    assert.equal(1, #env.sends)
    q:Pump()
    assert.equal(1, #env.sends)
    q:OnAnswer("commodity", "c:1")
    assert.equal(2, #env.sends)
    assert.equal(1, q:Stats().inFlight)
  end)

  it("never more than one in flight under random answer delays", function()
    local q, env = setup()
    math.randomseed(7)
    for i = 1, 40 do q:Request(req("commodity", i)) end
    local maxFlying = 0
    for _ = 1, 2000 do
      env.t = env.t + 0.05
      if q.flying and math.random() < 0.2 then q:OnAnswer("commodity", q.flying.key) end
      q:Pump()
      maxFlying = math.max(maxFlying, q:Stats().inFlight)
      assert.is_true(#env.sends <= 40 * 3)
    end
    assert.equal(1, maxFlying)
    assert.equal(0, q:Stats().queued)
  end)

  it("refreshes an item the client already holds instead of searching it again", function()
    local q, env = setup()
    q:Request(req("commodity", 5))
    env.t = 1
    q:OnAnswer("commodity", "c:5")
    q:Request(req("commodity", 5))
    assert.same({ "search", "refresh" }, { env.sends[1].action, env.sends[2].action })
  end)

  it("treats another addon's search as holding that item", function()
    local q, env = setup()
    q:NoteSend("search", { "c:9" })
    env.t = 0.5
    q:OnAnswer("commodity", "c:9")
    q:Request(req("commodity", 9))
    assert.equal("refresh", env.sends[1].action)
  end)

  it("ignores a refresh answer that comes from the client's cache", function()
    local q, env = setup()
    q:Request(req("commodity", 5)); env.t = 1; q:OnAnswer("commodity", "c:5")
    local r = req("commodity", 5)
    q:Request(r)
    env.t = 1.05
    q:OnAnswer("commodity", "c:5")
    assert.equal(0, #r.got)
    env.t = 1.4
    q:OnAnswer("commodity", "c:5")
    assert.equal(1, #r.got)
  end)

  it("coalesces two requests for the same item into one send with both callbacks", function()
    local q, env = setup()
    q:Request(req("commodity", 1)) -- in flight
    local a, b = req("commodity", 2), req("commodity", 2, { owner = "Planner" })
    q:Request(a); q:Request(b)
    q:OnAnswer("commodity", "c:1")
    q:OnAnswer("commodity", "c:2")
    assert.equal(2, #env.sends)
    assert.equal(1, #a.got); assert.equal(1, #b.got)
  end)

  it("joins a request for the item already in flight", function()
    local q, env = setup()
    local a, b = req("commodity", 1), req("commodity", 1)
    q:Request(a); q:Request(b)
    q:OnAnswer("commodity", "c:1")
    assert.equal(1, #env.sends)
    assert.equal(1, #b.got)
  end)

  it("orders click before scan before shop, and a merged request takes the higher priority", function()
    local q, env = setup()
    q:Request(req("commodity", 100)) -- occupies the slot
    q:Request(req("commodity", 1, { priority = "shop" }))
    q:Request(req("commodity", 2, { priority = "scan" }))
    q:Request(req("commodity", 3, { priority = "click" }))
    q:Request(req("commodity", 1, { priority = "click" })) -- bumps item 1
    for _, id in ipairs({ 100, 3, 1, 2 }) do q:OnAnswer("commodity", "c:" .. id) end
    local order = {}
    for i, s in ipairs(env.sends) do order[i] = s.key end
    assert.same({ "c:100", "c:3", "c:1", "c:2" }, order)
  end)

  it("serves a fresh cached result without sending", function()
    local q, env = setup()
    q:Request(req("commodity", 1)); env.t = 1; q:OnAnswer("commodity", "c:1")
    env.t = 20
    local r = req("commodity", 1, { maxAge = 30 })
    q:Request(r)
    assert.equal(1, #env.sends)
    assert.is_true(r.got[1].meta.fromCache)
    assert.equal(19, r.got[1].meta.age)
    env.t = 40
    q:Request(req("commodity", 1, { maxAge = 30 }))
    assert.equal(2, #env.sends)
  end)

  it("drops cancelled requests and all of an owner's requests", function()
    local q, env = setup()
    q:Request(req("commodity", 100))
    local a = req("commodity", 1)
    local id = q:Request(a)
    local b = req("commodity", 2, { owner = "Planner" })
    q:Request(b)
    q:Request(req("commodity", 3))
    q:Cancel(id)
    q:CancelOwner("Disenchant")
    assert.equal(1, q:Stats().queued)
    q:OnAnswer("commodity", "c:100")
    q:OnAnswer("commodity", "c:2")
    assert.equal(0, #a.got)
    assert.equal(1, #b.got)
    assert.equal(2, #env.sends)
  end)

  it("retries a timed-out request twice, then fails it", function()
    local q, env = setup()
    local r = req("commodity", 1)
    q:Request(r)
    for i = 1, 3 do
      env.t = env.t + 3
      q:Pump()
      assert.equal(math.min(i + 1, 3), #env.sends)
    end
    assert.same({ "timeout" }, r.failed)
  end)

  it("uses a late answer for a request waiting to be retried", function()
    local q, env = setup()
    q:Request(req("commodity", 100, { priority = "click" }))
    local r = req("commodity", 1)
    q:Request(r)
    q:OnAnswer("commodity", "c:100")
    env.t = 3; q:Pump() -- item 1 timed out and is queued again; the lock is shut so it waits
    env.isReady = false
    q:Request(req("commodity", 100, { priority = "click" }))
    env.t = 3.2
    q:OnAnswer("commodity", "c:1")
    assert.equal(1, #r.got)
  end)

  it("resends a dropped request at most twice", function()
    local q, env = setup()
    local r = req("commodity", 1)
    q:Request(r)
    q:OnDropped(); q:OnDropped(); q:OnDropped()
    assert.equal(3, #env.sends)
    assert.same({ "dropped" }, r.failed)
  end)

  it("ignores a drop long after our send", function()
    local q, env = setup()
    q:Request(req("commodity", 1))
    env.t = 2.5
    q:OnDropped()
    assert.equal(1, #env.sends)
    assert.equal(1, q:Stats().inFlight)
  end)

  it("forces a send after the lock is shut 1.2 s, then 2 s, then 4 s", function()
    local q, env = setup()
    env.isReady = false
    for i = 1, 4 do q:Request(req("commodity", i)) end
    local function at(t) env.t = t; q:Pump() end
    at(1.1); assert.equal(0, #env.sends)
    at(1.2); assert.equal(1, #env.sends)
    q:OnAnswer("commodity", "c:1")
    at(3.1); assert.equal(1, #env.sends)
    at(3.2); assert.equal(2, #env.sends)
    q:OnAnswer("commodity", "c:2")
    at(7.1); assert.equal(2, #env.sends)
    at(7.2); assert.equal(3, #env.sends)
  end)

  it("stops and tells the player when the lock stays shut 30 s with nothing in flight", function()
    local q, env = setup()
    local Q = q
    env.isReady = false
    env.t = 0; q:Pump()
    local r = req("commodity", 1)
    -- block the forced sends: something else holds the slot
    env.t = 29.9; Q:Pump()
    assert.equal("ok", q:Stats().state)
    env.t = 30; q:Pump()
    assert.equal("stuck", q:Stats().state)
    q:Request(r)
    env.t = 100; q:Pump()
    assert.equal(0, #env.sends)
    assert.equal("stuck", env.notes[1][1])
    env.isReady = true
    q:Pump()
    assert.equal("ok", q:Stats().state)
    assert.equal(1, #env.sends)
  end)

  it("counts other addons' sends toward the 60 s budget and waits at 80", function()
    local q, env = setup()
    for _ = 1, 80 do q:NoteSend("browse") ; q.flying = nil end
    q:Request(req("commodity", 1))
    assert.equal(0, #env.sends)
    assert.equal(80, q:Stats().used60s)
    env.t = 60
    q:Pump()
    assert.equal(1, #env.sends)
  end)

  it("lets another addon's request hold the slot until its answer or 3 s", function()
    local q, env = setup()
    q:NoteSend("browse")
    q:Request(req("commodity", 1))
    assert.equal(0, #env.sends)
    q:OnAnswer("browse")
    assert.equal(1, #env.sends)
    q:OnAnswer("commodity", "c:1")
    q:NoteSend("search", { "c:7" })
    q:Request(req("commodity", 2))
    env.t = 3; q:Pump()
    assert.equal(2, #env.sends)
  end)

  it("keeps the click gap free while a module's Buy is armed", function()
    local q, env = setup()
    q:SetBuyArmed("Disenchant", true)
    env.isReady = false; q:Pump()
    env.t = 1; env.isReady = true
    q:Request(req("commodity", 1))
    assert.equal(0, #env.sends)
    env.t = 1.5; q:Pump()
    assert.equal(1, #env.sends)
    q:OnAnswer("commodity", "c:1")
    env.isReady = false; q:Pump()
    env.t = 2; env.isReady = true
    q:Request(req("commodity", 2, { priority = "click" }))
    assert.equal(2, #env.sends) -- the player's own request is not held
  end)

  it("fails everything with ahClosed when the AH closes, and refuses requests while closed", function()
    local q, env = setup()
    local a, b = req("commodity", 1), req("commodity", 2)
    q:Request(a); q:Request(b)
    q:SetOpen(false)
    assert.same({ "ahClosed" }, a.failed)
    assert.same({ "ahClosed" }, b.failed)
    local c = req("commodity", 3)
    q:Request(c)
    assert.same({ "ahClosed" }, c.failed)
    assert.equal(1, #env.sends)
  end)

  it("falls back from a refresh to a search when the client holds nothing", function()
    local q, env = setup()
    q:Request(req("commodity", 1)); env.t = 1; q:OnAnswer("commodity", "c:1")
    q:SetOpen(false); q:SetOpen(true)
    local r = req("commodity", 1)
    q:Request(r)
    assert.equal("refresh", env.sends[2].action)
    env.t = 4.5; q:Pump()
    assert.equal("search", env.sends[3].action)
  end)

  it("matches gear replies by item and suffix, and a sell search by any suffix", function()
    local q, env = setup()
    local r = req("item", 10)
    q:Request(r)
    q:OnAnswer("item", "i:10:99")
    assert.equal(0, #r.got)
    q:OnAnswer("item", "i:10:0")
    assert.equal(1, #r.got)
    local s = req("sell", 11)
    q:Request(s)
    assert.equal("sell", env.sends[2].action)
    q:OnAnswer("item", "i:11:1234")
    assert.equal(1, #s.got)
  end)

  it("matches browse replies by order and never caches them", function()
    local q, env = setup()
    env.results.browse = { { itemID = 1 } }
    local r = req("browse", nil, { query = { searchString = "" } })
    r.itemID = nil
    q:Request(r)
    q:OnAnswer("browse")
    assert.equal(1, #r.got[1].result.rows)
    assert.is_nil(next(q.cache))
  end)

  it("keeps the queue running when a callback errors", function()
    local q, env = setup()
    q:Request(req("commodity", 1, { onResult = function() error("module bug") end }))
    local b = req("commodity", 2)
    q:Request(b)
    q:OnAnswer("commodity", "c:1")
    q:OnAnswer("commodity", "c:2")
    assert.equal(1, #b.got)
    assert.equal(1, #env.errors)
  end)

  it("refreshes the second sell search for the same green (rule 2)", function()
    local q, env = setup()
    q:Request(req("sell", 11))
    env.t = 0.5
    q:OnAnswer("item", "i:11:0")
    q:Request(req("sell", 11))
    assert.same({ "sell", "refresh" }, { env.sends[1].action, env.sends[2].action })
  end)

  it("frees the slot when another addon's sell search is answered with an item key", function()
    local q, env = setup()
    q:NoteSend("sell", { "s:11" })
    q:Request(req("commodity", 1))
    assert.equal(0, #env.sends)
    q:OnAnswer("item", "i:11:1234")
    assert.equal(1, #env.sends)
  end)

  it("opens the click gap when the lock reopens during our flight", function()
    local q, env = setup()
    q:SetBuyArmed("Disenchant", true)
    q:Request(req("commodity", 1))       -- sent at t=0
    env.isReady = false; q:Pump()         -- lock shuts while it flies
    env.t = 0.7; env.isReady = true; q:Pump() -- reopens while it still flies
    q:Request(req("commodity", 2))
    env.t = 0.8; q:OnAnswer("commodity", "c:1")
    assert.equal(1, #env.sends)           -- held: within 0.5 s of the opening
    env.t = 1.2; q:Pump()
    assert.equal(2, #env.sends)
  end)

  it("starts the click gap on THROTTLED_SYSTEM_READY", function()
    local q, env = setup()
    q:SetBuyArmed("Disenchant", true)
    q:Request(req("commodity", 100)); env.t = 0.3; q:OnAnswer("commodity", "c:100")
    env.t = 1; q:OnLockReady()
    q:Request(req("commodity", 1))
    assert.equal(1, #env.sends)
    env.t = 1.5; q:Pump()
    assert.equal(2, #env.sends)
  end)

  it("asks a browse again when another addon browsed while ours was in flight", function()
    local q, env = setup()
    local r = req("browse", nil, { query = {} })
    r.itemID = nil
    q:Request(r)
    q:NoteSend("browse")
    q:OnAnswer("browse")
    assert.equal(0, #r.got)
    assert.equal(2, #env.sends)
    q:OnAnswer("browse")
    assert.equal(1, #r.got)
  end)
end)
