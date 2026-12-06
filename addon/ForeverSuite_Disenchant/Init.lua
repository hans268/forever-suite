-- Module start: opens the saved log, registers with the core, starts live prices, adds /fs de.
local ADDON, ns = ...
local Model, Prices = ns.Model, ns.Prices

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
  local defaults = {}
  for k, v in pairs(Model.DEFAULTS) do defaults[k] = v end
  for k, v in pairs(Prices.DEFAULTS) do defaults[k] = v end
  FS.Settings:Defaults("Disenchant", defaults)
  FS:RegisterModule({
    name = "Disenchant",
    addon = ADDON,
    onEnable = function()
      ns.Live.Init(FS)
      FS.Slash:Register("de", function(rest) ns.Commands.Run(FS, rest) end, "disenchant module (/fs de for help)")
    end,
  })
  ns.FS = FS
end)
