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
-- (Purchase and post calls, the session caps and the buy button come in the next PR.)
