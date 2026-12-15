-- The public API table. Modules get it only through ForeverSuite:Require(major, addonName).
local ADDON, ns = ...

local FS = {}
ns.FS = FS
ns.ADDON = ADDON
ns.modules = {}

FS.API_MAJOR = 1
FS.VERSION = "0.1.0" -- lockstep suite version; Warden's release step bumps it with every TOC

-- Character key for per-character data: name + faction. Realm names are "" on Forever,
-- and a surname (second return of UnitName) is ignored on purpose.
function ns.CharKey()
  local name = UnitName("player")
  local faction = UnitFactionGroup("player")
  if not name or name == "" or not faction then
    return nil
  end
  return name .. "-" .. faction
end

-- Returns the API for a module that asks for exactly this major version, or nil with a chat message.
function FS:Require(major, addonName)
  if major ~= FS.API_MAJOR then
    local msg = ("%s needs Forever Suite core API %s, but this core provides %d (core %s). Update all Forever Suite addons together.")
      :format(tostring(addonName or "A module"), tostring(major), FS.API_MAJOR, FS.VERSION)
    if ns.Log then
      ns.Log.Warn(msg)
    end
    return nil, msg
  end
  return FS
end

-- spec = { name = "Disenchant", addon = "ForeverSuite_Disenchant", onEnable = fn(FS), onDisable = fn(FS) }
-- Call from the module's own ADDON_LOADED. onEnable runs at once; an error there disables the module.
function FS:RegisterModule(spec)
  assert(type(spec) == "table" and type(spec.name) == "string", "RegisterModule{name = ...}")
  if ns.modules[spec.name] then
    return nil, "already registered"
  end
  local module = { name = spec.name, addon = spec.addon, spec = spec, enabled = false }
  ns.modules[spec.name] = module
  if spec.onEnable then
    -- Calls inside onEnable that take an owner (FS.Slash:Register) default to this module's addon.
    ns.enablingAddon = spec.addon or spec.name
    local ok, err = pcall(spec.onEnable, FS)
    ns.enablingAddon = nil
    if not ok then
      ns.Log.Warn(("%s failed to start and is disabled for this session: %s"):format(spec.name, tostring(err)))
      return nil, err
    end
  end
  module.enabled = true
  FS.Bus:Fire("FS_MODULE_ENABLED", spec.name)
  return module
end

_G.ForeverSuite = FS
