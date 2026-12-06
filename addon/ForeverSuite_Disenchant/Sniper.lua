-- The sniper: finds greens under their band's buy cap, keeps the deal book, runs sniping sessions and the Buy Top
-- button. Buying itself is the core's (FS.AH:CreateBuyButton): one purchase per click, session caps checked there.
local _, ns = ...
local Data, Model, Deals = ns.Data, ns.Model, ns.Deals

local Sniper = {}
ns.Sniper = Sniper

Sniper.OWNER = "Disenchant"
Sniper.ROUND_EVERY = 60     -- s between browse rounds over the green bands
Sniper.REFRESH_EVERY = 15   -- s between item searches for the items behind the top deals (deals live 30 s)
Sniper.REFRESH_TOP = 3      -- how many top deals' items are kept fresh
Sniper.MAX_ITEM_SEARCHES = 20 -- per round, best margin first, so material price searches are never crowded out
Sniper.FIRST_ROUND = 20     -- s after the AH opens: the first material prices are in by then (24 x ~0.7 s)
Sniper.REQ_LEVEL_GAP = 8    -- browse by required level = item level - 8 (Salvager's measured rule of thumb)
Sniper.DEFAULTS = { goldCap = 3000000, itemCap = 200 } -- 300g and 200 items per session until LO changes them

local FS
local book = Deals.NewBook()
local pending = {}          -- auctionID -> deal clicked and on its way
local ticker, refresher
local ahOpen = false        -- a Start scheduled before the AH closed must not launch the tickers (Warden, #14)
local roundSearches = 0
local listeners = {}
local candOf = {}           -- itemID .. ":" .. ilvl -> the candidate behind a booked deal

function Sniper.Book() return book end
function Sniper.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed()
  FS.AH:SetBuyArmed(Sniper.OWNER, book:Top(GetTime()) ~= nil)
  for _, fn in ipairs(listeners) do fn() end
end

local function setting(key) return FS.Settings:Get("Disenchant", key) end

local function modelOpts()
  return { cut = setting("cut"), salvager = setting("salvager"), bonusChance = setting("bonusChance"),
    margin = setting("margin"), minProfit = setting("minProfit") }
end

--- Value and cap of one item, from live prices only (never TSM: TSM is hours old).
--- @return number|nil value, number cap, boolean partial
function Sniper.ValueOf(classID, quality, ilvl)
  local outcomes = Model.Outcomes(quality, classID, ilvl)
  if not outcomes then return nil, 0, false end
  local opts = modelOpts()
  local value, _, _, partial = Model.Value(outcomes, function(id) return (ns.Live.UnitValue(id)) end, opts)
  if not value then return nil, 0, false end
  return value, Model.BuyCap(value, opts), partial
end

local function capOf(classID, quality, ilvl)
  local _, cap = Sniper.ValueOf(classID, quality, ilvl)
  return cap
end

-- Item level, quality and class: the log's cache first, then the client (nil until it has the item).
function Sniper.InfoOf(itemID)
  local log = ns.log
  local cached = log and log.itemInfo[itemID]
  if cached then return cached end
  local _, _, quality, ilvl, _, _, _, _, equipLoc, _, _, classID = GetItemInfo(itemID)
  if not quality or not ilvl or not classID then return nil end
  local info = { ilvl = ilvl, quality = quality, equipLoc = equipLoc, classID = classID }
  if log and not FS.Store:IsReadOnly("ForeverDE_Log") then log.itemInfo[itemID] = info end
  return info
end

local function searchItems(cand)
  FS.AH:Request({
    owner = Sniper.OWNER, kind = "item", itemKey = cand.itemKey, priority = "scan", maxAge = 20,
    onResult = function(result)
      candOf[cand.itemID .. ":" .. cand.ilvl] = cand
      book:Update(cand, result.rows, function(c, q, i) return (Sniper.ValueOf(c, q, i)) end, GetTime())
      changed()
    end,
  })
end

-- Keeps the top deals fresh between browse rounds, so a deal does not run out of life before the next round.
function Sniper.Refresh()
  local seen = {}
  for i, d in ipairs(book:List(GetTime())) do
    if i > Sniper.REFRESH_TOP then break end
    local key = d.itemID .. ":" .. d.ilvl
    if not seen[key] and candOf[key] then
      seen[key] = true
      searchItems(candOf[key])
    end
  end
end

local function browseQuery(low, up)
  local filters = {}
  if Enum.AuctionHouseFilter and Enum.AuctionHouseFilter.UncommonQuality then
    filters[1] = Enum.AuctionHouseFilter.UncommonQuality
  end
  return {
    searchString = "",
    sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } },
    minLevel = math.max(1, low - Sniper.REQ_LEVEL_GAP), maxLevel = math.max(1, up - Sniper.REQ_LEVEL_GAP),
    filters = filters,
    itemClassFilters = { { classID = Data.CLASS_ARMOR }, { classID = Data.CLASS_WEAPON } },
  }
end

--- One round: a browse per green band; keys under the cap get an item search.
function Sniper.Round()
  roundSearches = 0
  for i, row in ipairs(Data.GREEN) do
    local low = (i == 1) and 1 or (Data.GREEN[i - 1].up + 1)
    FS.AH:Request({
      owner = Sniper.OWNER, kind = "browse", query = browseQuery(low, math.min(row.up, 80)), priority = "scan",
      onResult = function(result)
        local cands, waiting = Deals.Candidates(result.rows, Sniper.InfoOf, capOf)
        for _, id in ipairs(waiting) do
          if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
        end
        table.sort(cands, function(a, b) return a.minPrice / a.cap < b.minPrice / b.cap end)
        for _, cand in ipairs(cands) do
          if roundSearches >= Sniper.MAX_ITEM_SEARCHES then break end
          roundSearches = roundSearches + 1
          searchItems(cand)
        end
      end,
    })
  end
end

function Sniper.Start()
  if ticker or not ahOpen then return end
  Sniper.Round()
  ticker = C_Timer.NewTicker(Sniper.ROUND_EVERY, Sniper.Round)
  refresher = C_Timer.NewTicker(Sniper.REFRESH_EVERY, Sniper.Refresh)
end

function Sniper.Stop()
  if ticker then ticker:Cancel() end
  if refresher then refresher:Cancel() end
  ticker, refresher = nil, nil
  candOf = {}
  book:Clear()
  changed()
end

------------------------------------------------------------------ sessions and buying

--- Starts a sniping session: caps go back to zero (the only way they reset). Logs it for Ledger.
function Sniper.StartSession(goldCap, itemCap)
  goldCap, itemCap = goldCap or setting("goldCap"), itemCap or setting("itemCap")
  local id = FS.AH:StartSession({ maxCopper = goldCap, maxItems = itemCap })
  local log = ns.log
  if log and not FS.Store:IsReadOnly("ForeverDE_Log") then
    local last = log.sessions[#log.sessions]
    if last and not last.stop then last.stop = time() end
    log.sessions[#log.sessions + 1] = { id = id, start = time(), goldCap = goldCap, itemCap = itemCap }
  end
  changed()
  return id
end

-- The deal for this click. Called by the core inside the click; the core checks the caps.
local function getDeal()
  local d = book:Top(GetTime())
  if not d then return nil end
  pending[d.auctionID] = d
  return { kind = "item", auctionID = d.auctionID, buyout = d.price }
end

local REASONS = { goldCap = "session gold cap reached", itemCap = "session item cap reached",
  noSession = "start a sniping session first", noDeal = "no deal right now", ahClosed = "the AH is closed" }

local function onDone(ok, reason, deal)
  if deal and deal.auctionID then book:Remove(deal.auctionID) end
  if not ok and reason then
    if deal and deal.auctionID then pending[deal.auctionID] = nil end
    FS.Log:Print("Buy: " .. (REASONS[reason] or reason))
  end
  changed()
end

local function onBuyEvent(_, _, status, info)
  local id = info and info.auctionID
  local d = id and pending[id]
  if not d then return end
  if status == "bought" then
    pending[id] = nil
    local log = ns.log
    if log and not FS.Store:IsReadOnly("ForeverDE_Log") then
      log.purchases[#log.purchases + 1] = { sessionId = FS.AH:Session().id, ts = time(), itemID = d.itemID,
        itemLevel = d.ilvl, price = d.price }
    end
  elseif status == "failed" then
    pending[id] = nil
  end
  changed()
end

function Sniper.CreateBuyButton(parent)
  return FS.AH:CreateBuyButton("ForeverDE_BuyTop", parent, Sniper.OWNER, getDeal, onDone)
end

function Sniper.Init(fs)
  FS = fs
  FS.Bus:On("FS_AH_BUY", "Disenchant:sniper", onBuyEvent)
  FS.Bus:On("AUCTION_HOUSE_SHOW", "Disenchant:sniper", function()
    ahOpen = true
    C_Timer.After(Sniper.FIRST_ROUND, Sniper.Start)
  end)
  FS.Bus:On("AUCTION_HOUSE_CLOSED", "Disenchant:sniper", function()
    ahOpen = false
    Sniper.Stop()
  end)
  if AuctionHouseFrame and AuctionHouseFrame:IsShown() then
    ahOpen = true
    C_Timer.After(Sniper.FIRST_ROUND, Sniper.Start)
  end
end
