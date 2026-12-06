-- Live material prices: while the auction house is open, every material is searched through the core queue on
-- open and then every SCAN_EVERY seconds. Results feed the unit values (Prices.lua). Fires FS_DE_PRICES.
local _, ns = ...
local Data, Prices = ns.Data, ns.Prices

local Live = {}
ns.Live = Live

Live.SCAN_EVERY = 45   -- s between rounds (24 materials: about 32 searches a minute, under the 80/min budget)
Live.LOG_EVERY = 300   -- s: one liveScans log row per material at most this often
Live.OWNER = "Disenchant"

local FS
local entries = {}     -- itemID -> { rows = { {unitPrice, quantity, isOwn} }, at = GetTime() }
local loggedAt = {}    -- itemID -> GetTime() of the last log row
local ticker

function Live.Entry(id) return entries[id] end
function Live.Entries() return entries end

local function logScan(id, rows, now)
  local log = ns.log
  if not log or FS.Store:IsReadOnly("ForeverDE_Log") then return end
  if loggedAt[id] and now - loggedAt[id] < Live.LOG_EVERY then return end
  local total = 0
  for _, r in ipairs(rows) do
    if not r.isOwn then total = total + (r.quantity or 0) end
  end
  loggedAt[id] = now
  log.liveScans[#log.liveScans + 1] = { ts = time(), itemID = id, minBuyout = Prices.MinPrice(rows), qty = total }
end

local function onResult(id, result)
  local rows = {}
  for _, r in ipairs(result.rows or {}) do
    rows[#rows + 1] = { unitPrice = r.unitPrice, quantity = r.quantity, isOwn = r.isOwn }
  end
  local now = GetTime()
  entries[id] = { rows = rows, at = now }
  logScan(id, rows, now)
  FS.Bus:Fire("FS_DE_PRICES", id)
end

-- One round: a request per material. The queue coalesces repeats, serves fresh cache, and refreshes held results.
function Live.Scan()
  for _, m in ipairs(Data.MATERIALS) do
    local id = m.id
    FS.AH:Request({
      owner = Live.OWNER, kind = "commodity", itemID = id, priority = "scan", maxAge = Live.SCAN_EVERY - 5,
      onResult = function(result) onResult(id, result) end,
      onFail = function(reason) FS.Log:Debug(("price search for %d failed: %s"):format(id, tostring(reason))) end,
    })
  end
end

function Live.Start()
  if ticker then return end
  Live.Scan()
  ticker = C_Timer.NewTicker(Live.SCAN_EVERY, Live.Scan)
end

function Live.Stop()
  if ticker then ticker:Cancel() end
  ticker = nil
  FS.AH:CancelOwner(Live.OWNER)
end

--- Unit value for the caps (nil when there is no fresh live price), with why and the thin-market flag.
function Live.UnitValue(id)
  local tsm = {}
  local market, ms = FS.TSM:Value("DBMarket", id)
  if ms == "ok" then tsm.market = market end
  local spd, ss = FS.TSM:Rate("DBRegionSoldPerDay", id)
  if ss == "ok" then tsm.soldPerDay = spd end
  local get = function(key) return FS.Settings:Get("Disenchant", key) end
  local m = Data.MATERIAL_BY_ID[id]
  return Prices.UnitValue(id, entries[id], GetTime(), tsm, {
    units = Prices.OutputUnits(m and m.kind, get("depthUnits")), maxAge = get("maxAge"),
    haircutFloor = get("haircutFloor"), thinFactor = get("thinFactor") })
end

function Live.Init(fs)
  FS = fs
  -- The module loads with the AH UI, so the AH may already be open by the time this runs.
  FS.Bus:On("AUCTION_HOUSE_SHOW", "Disenchant:live", function() C_Timer.After(0, Live.Start) end)
  FS.Bus:On("AUCTION_HOUSE_CLOSED", "Disenchant:live", Live.Stop)
  if AuctionHouseFrame and AuctionHouseFrame:IsShown() then C_Timer.After(0, Live.Start) end
end
