-- FS.AH: the shared auction house request queue, wired to the client.
-- The state machine is QueueCore.lua (pure, tested); this file does the client calls and events.
-- Purchase and post calls are only ever added to this file, in its buy section (Warden R1, CI check_buy_calls.py).
local _, ns = ...
local FS = ns.FS
local Q = ns.QueueCore

local API = C_AuctionHouse
local TICK = 0.1

local COMMODITY_SORTS = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
local ITEM_SORTS = {
  { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false },
  { sortOrder = Enum.AuctionHouseSortOrder.Bid, reverseSort = false },
}

local function itemKeyOf(task)
  if task.itemKey then return task.itemKey end
  return API.MakeItemKey(task.itemID)
end

local function send(action, task)
  if action == "browse" then
    API.SendBrowseQuery(task.query)
  elseif task.kind == "commodity" then
    if action == "refresh" then
      API.RefreshCommoditySearchResults(task.itemID)
    else
      API.SendSearchQuery(itemKeyOf(task), COMMODITY_SORTS, true)
    end
  elseif action == "refresh" then
    API.RefreshItemSearchResults(itemKeyOf(task))
  elseif action == "sell" then
    -- Item level and suffix cleared: every suffix version in one reply (TSM's approach; probe on 1.60.1).
    API.SendSellSearchQuery(API.MakeItemKey(task.itemID), ITEM_SORTS, true)
  else
    API.SendSearchQuery(itemKeyOf(task), ITEM_SORTS, true)
  end
end

-- Normalised results: { itemKey, isCommodity, rows = { {unitPrice, quantity, isOwn, auctionID, itemID, itemLevel,
-- suffix}, ... } }. For a browse: rows = { {itemKey, minPrice, totalQuantity, itemID, itemLevel, suffix}, ... }.
-- Called while the client still holds the raw results, so a callback may also read the Blizzard getters.
local function collect(task)
  local rows = {}
  if task.kind == "browse" then
    for _, r in ipairs(API.GetBrowseResults() or {}) do
      local k = r.itemKey or {}
      rows[#rows + 1] = { itemKey = k, minPrice = r.minPrice, totalQuantity = r.totalQuantity,
        itemID = k.itemID, itemLevel = k.itemLevel, suffix = k.itemSuffix }
    end
    return { rows = rows }
  end
  if task.kind == "commodity" then
    local id = task.itemID
    for i = 1, API.GetNumCommoditySearchResults(id) or 0 do
      local r = API.GetCommoditySearchResultInfo(id, i)
      if r then
        rows[#rows + 1] = { unitPrice = r.unitPrice, quantity = r.quantity, isOwn = r.containsOwnerItem or false,
          auctionID = r.auctionID, itemID = id }
      end
    end
    return { itemKey = itemKeyOf(task), isCommodity = true, rows = rows }
  end
  local key = task.kind == "sell" and API.MakeItemKey(task.itemID) or itemKeyOf(task)
  for i = 1, API.GetNumItemSearchResults(key) or 0 do
    local r = API.GetItemSearchResultInfo(key, i)
    if r then
      local k = r.itemKey or key
      rows[#rows + 1] = { unitPrice = r.buyoutAmount, quantity = r.quantity, isOwn = r.containsOwnerItem or false,
        auctionID = r.auctionID, itemID = k.itemID, itemLevel = k.itemLevel, suffix = k.itemSuffix }
    end
  end
  return { itemKey = key, isCommodity = false, rows = rows }
end

local core = Q.New({
  now = function() return GetTime() end,
  ready = function() return API.IsThrottledMessageSystemReady() end,
  send = send,
  collect = collect,
  notify = function(state, message)
    if state == "stuck" then ns.Log.Warn(message) end
    FS.Bus:Fire("FS_AH_QUEUE_STATE", state)
  end,
  onError = function(err) geterrorhandler()(err) end,
})
ns.ahQueue = core

------------------------------------------------------------------ public API

FS.AH = {}

-- See QueueCore Q:Request for the fields. Returns a request id.
function FS.AH:Request(req) return core:Request(req) end
function FS.AH:Cancel(id) core:Cancel(id) end
function FS.AH:CancelOwner(owner) core:CancelOwner(owner) end
-- While a module's Buy button shows a buyable deal, the queue keeps CLICK_GAP after each lock opening free.
function FS.AH:SetBuyArmed(owner, on) core:SetBuyArmed(owner, on) end
-- For UI hints only (never to gate a purchase: purchases are never queued).
function FS.AH:canSendNow() return core:CanSendNow() end
function FS.AH:Stats() return core:Stats() end

------------------------------------------------------------------ events

local function keyOfEventItem(itemKey)
  return Q.Key("item", itemKey)
end

local ticker
local function startTicker()
  if not ticker then ticker = C_Timer.NewTicker(TICK, function() core:Pump() end) end
end
local function stopTicker()
  if ticker then ticker:Cancel(); ticker = nil end
end

local bus = "core:ah"
FS.Bus:On("AUCTION_HOUSE_SHOW", bus, function() core:SetOpen(true); startTicker() end)
FS.Bus:On("AUCTION_HOUSE_CLOSED", bus, function() stopTicker(); core:SetOpen(false) end)
FS.Bus:On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", bus, function() core:OnLockReady(); core:Pump() end)
FS.Bus:On("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", bus, function() core:OnDropped() end)
FS.Bus:On("COMMODITY_SEARCH_RESULTS_UPDATED", bus, function(_, itemID) core:OnAnswer("commodity", Q.Key("commodity", itemID)) end)
FS.Bus:On("ITEM_SEARCH_RESULTS_UPDATED", bus, function(_, itemKey) core:OnAnswer("item", keyOfEventItem(itemKey)) end)
FS.Bus:On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", bus, function() core:OnAnswer("browse") end)

-- Every addon's requests count toward the budget; another addon's search marks its item as held.
-- (Our own sends run inside core:Pump with core.sending set, so they are not counted twice.)
local function searchedKeys(itemKey)
  if type(itemKey) ~= "table" or not itemKey.itemID then return {} end
  -- Commodity or gear is not known from the key alone, so both are marked: a wrong "held" only costs
  -- one refresh that falls back to a search.
  return { Q.Key("commodity", itemKey.itemID), Q.Key("item", itemKey) }
end
hooksecurefunc(API, "SendSearchQuery", function(itemKey) core:NoteSend("search", searchedKeys(itemKey)) end)
hooksecurefunc(API, "SendSellSearchQuery", function(itemKey)
  core:NoteSend("sell", { Q.Key("sell", itemKey and itemKey.itemID) })
end)
hooksecurefunc(API, "SendBrowseQuery", function() core:NoteSend("browse") end)
hooksecurefunc(API, "RefreshCommoditySearchResults", function(itemID) core:NoteSend("refresh", { Q.Key("commodity", itemID) }) end)
hooksecurefunc(API, "RefreshItemSearchResults", function(itemKey) core:NoteSend("refresh", { Q.Key("item", itemKey) }) end)

ns.AddSelftest(function()
  local s = core:Stats()
  return { ("AH queue: %s, %s, in flight %d, queued %d, sends in last 60 s %d"):format(
    s.open and "open" or "closed", s.state, s.inFlight, s.queued, s.used60s) }
end)

------------------------------------------------------------------ buy section
-- The only place in the suite that may call PlaceBid, StartCommoditiesPurchase, ConfirmCommoditiesPurchase,
-- CancelCommoditiesPurchase, PostItem or PostCommodity (Warden R1; CI tools/check_buy_calls.py).
-- Rules:
-- * A purchase starts only inside the OnClick of a button made by FS.AH:CreateBuyButton: a real click or a
--   key-bound /click macro, never the bus, a timer, OnUpdate or a coroutine.
-- * One purchase per click. The module's armed state clears after every click.
-- * Session caps (gold and items) are checked here before every purchase, including purchases still on their way.
-- * A commodity purchase is Start -> price quote -> Confirm, counted as one purchase. Only one Start may be
--   pending; Confirm happens only for the Start from that click, within 2 s, and only if the quoted total is within
--   the unit ceiling x quantity and the caps. Otherwise it is cancelled with a reason.
--   Exception to "only inside the click", agreed with Warden: Confirm runs in the COMMODITY_PRICE_UPDATED handler for
--   the Start that click made (as Salvager does). Probe on 1.60.1; if Confirm needs its own hardware event, the next
--   click confirms instead.
local Caps = ns.SessionCaps
local QUOTE_WINDOW = 2      -- s from Start to an acceptable quote
local CONFIRM_WAIT = 5      -- s to wait for a confirmed commodity purchase's result

local session         -- ForeverSuite_DB.ahSession
local inClick = false
local commodity       -- the pending commodity purchase, or nil
local lastMoney
local itemTokens = {}  -- auctionID -> reservation token of an item purchase on its way

local function report(owner, status, info)
  FS.Bus:Fire("FS_AH_BUY", owner, status, info)
end

local function cancelCommodity(reason)
  local p = commodity
  if not p then return end
  commodity = nil
  pcall(API.CancelCommoditiesPurchase)
  Caps.Release(session, p.token)
  report(p.owner, "cancelled", { reason = reason, itemID = p.itemID, quantity = p.quantity })
end

local function buyItem(owner, deal)
  local ok, reason = Caps.Check(session, deal.buyout, 1)
  if not ok then return false, reason end
  local token = Caps.Reserve(session, deal.buyout, 1, GetTime())
  itemTokens[deal.auctionID] = token
  API.PlaceBid(deal.auctionID, deal.buyout)
  report(owner, "sent", { auctionID = deal.auctionID, buyout = deal.buyout, token = token })
  return true
end

local function buyCommodity(owner, deal)
  if commodity then return false, "busy" end
  local qty, ceiling = deal.quantity, deal.unitCeiling
  if type(qty) ~= "number" or qty < 1 or type(ceiling) ~= "number" then return false, "badPrice" end
  local ok, reason = Caps.Check(session, ceiling * qty, qty)
  if not ok then return false, reason end
  local token = Caps.Reserve(session, ceiling * qty, qty, GetTime())
  local p = { owner = owner, itemID = deal.itemID, quantity = qty, ceiling = ceiling, token = token, at = GetTime() }
  commodity = p
  API.StartCommoditiesPurchase(deal.itemID, qty)
  C_Timer.After(QUOTE_WINDOW, function()
    if commodity == p and not p.confirmed then cancelCommodity("noQuote") end
  end)
  report(owner, "sent", { itemID = deal.itemID, quantity = qty })
  return true
end

-- deal = { kind = "item", auctionID, buyout } or { kind = "commodity", itemID, quantity, unitCeiling }
local function buy(owner, deal)
  if not inClick or coroutine.running() then return false, "notClick" end
  if not core.open then return false, "ahClosed" end
  if type(deal) ~= "table" then return false, "noDeal" end
  if deal.kind == "commodity" then return buyCommodity(owner, deal) end
  if deal.kind == "item" and deal.auctionID and type(deal.buyout) == "number" then return buyItem(owner, deal) end
  return false, "badDeal"
end

-- Makes the button a module's Buy runs through. getDeal() returns the deal to buy now (or nil);
-- onDone(ok, reason, deal) is told at once. Bind a key with a "/click <name>" macro.
function FS.AH:CreateBuyButton(name, parent, owner, getDeal, onDone)
  local button = CreateFrame("Button", name, parent or UIParent, "UIPanelButtonTemplate")
  button:SetScript("OnClick", function()
    if inClick then return end
    inClick = true
    local deal
    local ok, bought, reason = pcall(function()
      deal = getDeal()
      return buy(owner, deal)
    end)
    inClick = false
    core:SetBuyArmed(owner, false)
    if not ok then
      geterrorhandler()(bought)
      bought, reason = false, "error"
    end
    if not bought then report(owner, "refused", { reason = reason }) end
    if onDone then onDone(bought, reason, deal) end
  end)
  return button
end

-- Starts a new session: spending and item counts go back to zero. The only way caps reset.
function FS.AH:StartSession(limits)
  assert(type(limits) == "table" and type(limits.maxCopper) == "number" and type(limits.maxItems) == "number",
    "AH:StartSession{maxCopper, maxItems}")
  cancelCommodity("newSession")
  return Caps.Start(session, limits, time())
end

function FS.AH:SetSessionLimits(limits) return Caps.SetLimits(session, limits) end
function FS.AH:Session() return Caps.Snapshot(session) end

FS.Bus:On("FS_CORE_READY", bus, function()
  ns.db.ahSession = ns.db.ahSession or {}
  session = ns.db.ahSession
  Caps.OnLoad(session)
end)
-- Purchases are counted on the game's success events, never on money changes (deposits, postage and repairs
-- also lower money). Money drops are only logged, as a cross-check for the in-game test.
-- Released item purchases are remembered for LATE_WINDOW s, so a success that arrives after a release still counts.
local LATE_WINDOW = 30
local released = {} -- auctionID -> { buyout, at }

FS.Bus:On("AUCTION_HOUSE_PURCHASE_COMPLETED", bus, function(_, auctionID)
  local token = itemTokens[auctionID]
  if token then
    itemTokens[auctionID] = nil
    Caps.Settle(session, token)
    report(nil, "bought", { auctionID = auctionID })
    return
  end
  local r = released[auctionID]
  if r and GetTime() - r.at <= LATE_WINDOW then
    released[auctionID] = nil
    Caps.Settle(session, Caps.Reserve(session, r.buyout, 1, GetTime()))
    report(nil, "bought", { auctionID = auctionID, late = true })
  end
end)

-- Only these errors mean a purchase failed; the event also fires for search and other errors.
-- Names are resolved from the client's enum; one missing on 1.60.1 just never releases (probe list).
local PURCHASE_FAILURES = {}
for _, name in ipairs({ "NotEnoughMoney", "ItemNotFound", "BidOwn", "HigherBid" }) do
  local code = Enum.AuctionHouseError and Enum.AuctionHouseError[name]
  if code ~= nil then PURCHASE_FAILURES[code] = true end
end

FS.Bus:On("AUCTION_HOUSE_SHOW_ERROR", bus, function(_, code)
  if not PURCHASE_FAILURES[code] then return end
  -- The error names no auction. Release only when exactly one item purchase is on its way; otherwise keep
  -- every reservation (over-counting is safe, under-counting is not).
  local onlyID, count = nil, 0
  for auctionID in pairs(itemTokens) do onlyID, count = auctionID, count + 1 end
  if count == 1 then
    local token = itemTokens[onlyID]
    itemTokens[onlyID] = nil
    for _, p in ipairs(session.pending) do
      if p.token == token then released[onlyID] = { buyout = p.copper, at = GetTime() } end
    end
    Caps.Release(session, token)
    report(nil, "failed", { auctionID = onlyID, code = code })
  end
end)
FS.Bus:On("PLAYER_LOGIN", bus, function() lastMoney = GetMoney() end)
FS.Bus:On("PLAYER_MONEY", bus, function()
  local now = GetMoney()
  if lastMoney and now < lastMoney then
    ns.Log.Debug(("money -%d copper (cross-check only)"):format(lastMoney - now))
  end
  lastMoney = now
end)

FS.Bus:On("COMMODITY_PRICE_UPDATED", bus, function(_, _, totalPrice)
  local p = commodity
  if not p or p.confirmed then return end
  if GetTime() - p.at > QUOTE_WINDOW then return cancelCommodity("lateQuote") end
  if type(totalPrice) ~= "number" or totalPrice > p.ceiling * p.quantity then return cancelCommodity("overCeiling") end
  Caps.Release(session, p.token)
  local ok, reason = Caps.Check(session, totalPrice, p.quantity)
  if not ok then
    p.token = Caps.Reserve(session, p.ceiling * p.quantity, p.quantity, GetTime()) -- released again by the cancel
    return cancelCommodity(reason)
  end
  p.token = Caps.Reserve(session, totalPrice, p.quantity, GetTime())
  p.confirmed = true
  API.ConfirmCommoditiesPurchase(p.itemID, p.quantity)
  C_Timer.After(CONFIRM_WAIT, function()
    -- No result: the purchase stays reserved (counted against the caps); only the pending slot is freed.
    if commodity == p then commodity = nil end
  end)
  report(p.owner, "confirmed", { itemID = p.itemID, quantity = p.quantity, total = totalPrice })
end)
FS.Bus:On("COMMODITY_PRICE_UNAVAILABLE", bus, function() cancelCommodity("noQuote") end)
FS.Bus:On("COMMODITY_PURCHASE_SUCCEEDED", bus, function()
  local p = commodity
  commodity = nil
  if p then
    Caps.Settle(session, p.token)
    report(p.owner, "bought", { itemID = p.itemID, quantity = p.quantity })
  end
end)
FS.Bus:On("COMMODITY_PURCHASE_FAILED", bus, function()
  local p = commodity
  commodity = nil
  if p then
    Caps.Release(session, p.token)
    report(p.owner, "failed", { itemID = p.itemID })
  end
end)
FS.Bus:On("AUCTION_HOUSE_CLOSED", "core:ahbuy", function() cancelCommodity("ahClosed") end)
