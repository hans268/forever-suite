-- Module start: opens the saved log, registers with the core, starts live prices, adds /fs de.
local ADDON, ns = ...
local Model, Prices = ns.Model, ns.Prices

ns.SCAN_KEEP_DAYS = 14     -- liveScans rows older than this are dropped at load
ns.SCAN_KEEP_ROWS = 20000  -- and never more than this many (Warden: the list grows by thousands a week)

--- Trims liveScans: drops rows older than keepDays, then the oldest beyond keepRows. Returns how many went.
function ns.PruneScans(log, now, keepDays, keepRows)
  local list, kept = log.liveScans, {}
  local cutoff = now - keepDays * 86400
  for _, r in ipairs(list) do
    if (r.ts or 0) >= cutoff then kept[#kept + 1] = r end
  end
  local from = math.max(1, #kept - keepRows + 1)
  local removed = #list - (#kept - from + 1)
  for i = 1, #list do list[i] = nil end
  for i = from, #kept do list[#list + 1] = kept[i] end
  return removed
end

-- ForeverDE_Log: the contract with Ledger's app (frozen 6 Dec, see project memory). The app reads this file with
-- the game closed. Every list gets entries in later PRs; schemaVersion and the lists are fixed now.
ns.LOG_SPEC = {
  schema = 1,
  defaults = {
    sessions = {},   -- { id, start, stop, goldCap, itemCap }
    purchases = {},  -- { sessionId, ts, itemID, itemLevel, price }
    deResults = {},  -- { deId, sessionId, ts, srcItemID, ilvl, quality, classID, matItemID, qty, salvager }
    liveScans = {},  -- { ts, itemID, minBuyout, qty }
    itemInfo = {},   -- [itemID] = { ilvl, quality, equipLoc, classID }
  },
  migrations = {},
}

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
  if not FS.Store:IsReadOnly("ForeverDE_Log") then
    ns.PruneScans(log, time(), ns.SCAN_KEEP_DAYS, ns.SCAN_KEEP_ROWS)
  end
  local defaults = {}
  for k, v in pairs(Model.DEFAULTS) do defaults[k] = v end
  for k, v in pairs(Prices.DEFAULTS) do defaults[k] = v end
  for k, v in pairs(ns.Sniper.DEFAULTS) do defaults[k] = v end
  for k, v in pairs(ns.Disenchanter.DEFAULTS) do defaults[k] = v end
  FS.Settings:Defaults("Disenchant", defaults)
  FS:RegisterModule({
    name = "Disenchant",
    addon = ADDON,
    onEnable = function()
      ns.Live.Init(FS)
      ns.Sniper.Init(FS)
      ns.UI.Init(FS)
      ns.UI.Create()
      ns.Disenchanter.Init(FS)
      ns.Mail.Init(FS)
      FS.Slash:Register("de", function(rest) ns.Commands.Run(FS, rest) end, "disenchant module (/fs de for help)")
    end,
  })
  ns.FS = FS
end)
