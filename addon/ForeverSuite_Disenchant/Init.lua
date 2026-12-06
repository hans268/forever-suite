-- Module start: opens the saved log, registers with the core, adds /fs de.
local ADDON, ns = ...
local Data, Model = ns.Data, ns.Model

-- ForeverDE_Log: the contract with Ledger's app (frozen 6 Dec, see project memory). The app reads this file with
-- the game closed. Every list gets entries in later PRs; schemaVersion and the lists are fixed now.
ns.LOG_SPEC = {
  schema = 1,
  defaults = {
    sessions = {},   -- { id, start, stop, goldCap, itemCap }
    purchases = {},  -- { sessionId, ts, itemID, itemLevel, price }
    deResults = {},  -- { sessionId, ts, srcItemID, matItemID, qty, salvager }
    liveScans = {},  -- { ts, itemID, minBuyout, qty }
    itemInfo = {},   -- [itemID] = { ilvl, quality, equipLoc, classID }
  },
  migrations = {},
}

local function money(copper)
  copper = math.floor((copper or 0) + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  if g > 0 then return ("%dg %02ds %02dc"):format(g, s, c) end
  if s > 0 then return ("%ds %02dc"):format(s, c) end
  return ("%dc"):format(c)
end
ns.Money = money

local function settings(FS)
  local function get(key) return FS.Settings:Get("Disenchant", key) end
  return { cut = get("cut"), salvager = get("salvager"), bonusChance = get("bonusChance"),
    margin = get("margin"), minProfit = get("minProfit") }
end

-- /fs de bands [armor|weapon]: value and buy cap per band, priced with TSM market value. A sanity check against
-- LO's sheet until live prices arrive (next PR). TSM values are hours old: never a buy price.
local function printBands(FS, which)
  local classID = (which == "weapon") and Data.CLASS_WEAPON or Data.CLASS_ARMOR
  if not FS.TSM:Available() then
    FS.Log:Print("TSM is not loaded: band values need prices. Live prices come with the next update.")
    return
  end
  local opts = settings(FS)
  local function priceOf(id)
    local v, status = FS.TSM:Value("DBMarket", id)
    if status == "ok" then return v end
  end
  FS.Log:Print(("Disenchant value per %s band (TSM market value, NOT live; %s, cut %d%%):")
    :format(which == "weapon" and "weapon" or "armor", opts.salvager and "with Arcane Salvager" or "no Salvager",
      math.floor(opts.cut * 100 + 0.5)))
  for _, b in ipairs(Model.Bands(classID)) do
    local value, _, missing = Model.Value(b.outcomes, priceOf, opts)
    if value then
      FS.Log:Print(("  %s: value %s, buy under %s"):format(b.key, money(value), money(Model.BuyCap(value, opts))))
    else
      FS.Log:Print(("  %s: no TSM price for %d material(s)"):format(b.key, #missing))
    end
  end
end

local function onSlash(FS, rest)
  local cmd, arg = rest:match("^(%S*)%s*(.*)$")
  cmd = (cmd or ""):lower()
  if cmd == "bands" then
    printBands(FS, (arg or ""):lower())
  else
    FS.Log:Print("Disenchant: /fs de bands [armor|weapon] shows value and buy cap per item level band.")
  end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, _, name)
  if name ~= ADDON then return end
  self:UnregisterEvent("ADDON_LOADED")
  local FS = ForeverSuite and ForeverSuite:Require(1, ADDON)
  if not FS then return end
  local log = FS.Store:Define("ForeverDE_Log", ns.LOG_SPEC)
  if not log then return end -- the core has said why; the module stays off
  ns.log = log
  FS.Settings:Defaults("Disenchant", Model.DEFAULTS)
  FS:RegisterModule({
    name = "Disenchant",
    addon = ADDON,
    onEnable = function()
      FS.Slash:Register("de", function(rest) onSlash(FS, rest) end, "disenchant module (/fs de for help)")
    end,
  })
  ns.FS = FS
end)
