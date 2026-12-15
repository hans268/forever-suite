-- Opens the core's saved data at ADDON_LOADED and starts the loader at PLAYER_LOGIN.
local ADDON, ns = ...
local FS = ns.FS
local Util = ns.Util

ns.DB_SPEC = {
  schema = 1,
  defaults = {
    debug = false,
    profiles = { Default = { modules = {} } },
    profileKeys = {}, -- charKey -> profile name
    chars = {},       -- charKey -> module -> data (cross-character store)
    cache = { commodity = {} }, -- itemID -> true/false, stable once seen at the AH
    diag = { lines = {}, next = 1 },
    ahSession = {}, -- session caps for auction purchases (AH.lua)
    ui = { positions = {} }, -- panel name -> { point, relPoint, x, y }
  },
  migrations = {},
}

ns.blocked = { ADDON_ACTION_BLOCKED = 0, ADDON_ACTION_FORBIDDEN = 0 }

local function onBlocked(event, addon, func)
  if type(addon) == "string" and addon:find("^ForeverSuite") then
    ns.blocked[event] = ns.blocked[event] + 1
    ns.Log.Debug(("%s by %s: %s"):format(event, addon, tostring(func)))
  end
end
FS.Bus:On("ADDON_ACTION_BLOCKED", "core:blocked", onBlocked)
FS.Bus:On("ADDON_ACTION_FORBIDDEN", "core:blocked", onBlocked)

FS.Bus:On("ADDON_LOADED", "core:init", function(_, name)
  if name ~= ADDON then
    return
  end
  FS.Bus:Off("core:init", "ADDON_LOADED")
  local db, state = FS.Store:Define("ForeverSuite_DB", ns.DB_SPEC)
  if state == "failed" then
    db = Util.DeepCopy(ns.DB_SPEC.defaults) -- work from memory; the saved file is left as it was
  elseif state == "readonly" then
    -- Changes this session are not saved over newer data. Defaults fill what this version needs.
    db = Util.ApplyDefaults(Util.DeepCopy(db), ns.DB_SPEC.defaults)
  end
  ns.db = db
  ns.Log.FlushEarly()
  FS.Bus:Fire("FS_CORE_READY")
end)

FS.Bus:On("PLAYER_LOGIN", "core:init", function()
  FS.Bus:Off("core:init", "PLAYER_LOGIN")
  ns.Loader.Start()
end)

ns.AddSelftest(function()
  local lines = {
    ("core %s, API %d, saved data %s"):format(FS.VERSION, FS.API_MAJOR, tostring(FS.Store:State("ForeverSuite_DB"))),
    ("character key %s, profile %s"):format(tostring(ns.CharKey()), FS.Settings:GetProfile()),
    ("ADDON_ACTION_BLOCKED %d, ADDON_ACTION_FORBIDDEN %d (ForeverSuite addons, this session)")
      :format(ns.blocked.ADDON_ACTION_BLOCKED, ns.blocked.ADDON_ACTION_FORBIDDEN),
  }
  local names = {}
  for name, module in pairs(ns.modules) do
    names[#names + 1] = ("%s (%s)"):format(name, module.enabled and "on" or "off")
  end
  table.sort(names)
  lines[#lines + 1] = "modules: " .. (#names > 0 and table.concat(names, ", ") or "none loaded")
  for i = 1, C_AddOns.GetNumAddOns() do
    local name = C_AddOns.GetAddOnInfo(i)
    if type(name) == "string" and name:find("^ForeverSuite") then
      lines[#lines + 1] = ("addon %s: %s, version %s"):format(name,
        C_AddOns.IsAddOnLoaded(name) and "loaded" or "not loaded",
        tostring(C_AddOns.GetAddOnMetadata(name, "Version")))
    end
  end
  return lines
end)
