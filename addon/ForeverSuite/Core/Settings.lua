-- Per-module settings in profiles. Each character uses a profile ("Default" unless changed).
local _, ns = ...
local FS = ns.FS

FS.Settings = {}
local defaults = {} -- module -> { key = default }

local function currentProfile()
  local db = ns.db
  local charKey = ns.CharKey()
  local name = (charKey and db.profileKeys[charKey]) or "Default"
  local profile = db.profiles[name]
  if not profile then
    profile = { modules = {} }
    db.profiles[name] = profile
  end
  profile.modules = profile.modules or {}
  return profile, name
end

function FS.Settings:Defaults(module, tbl)
  defaults[module] = tbl
end

function FS.Settings:Get(module, key)
  local values = currentProfile().modules[module]
  local value = values and values[key]
  if value == nil and defaults[module] then
    value = defaults[module][key]
  end
  return value
end

-- Fires FS_SETTING_CHANGED(module, key, value, old) when the value changes.
function FS.Settings:Set(module, key, value)
  local profile = currentProfile()
  local values = profile.modules[module]
  if not values then
    values = {}
    profile.modules[module] = values
  end
  local old = FS.Settings:Get(module, key)
  values[key] = value
  if old ~= value then
    FS.Bus:Fire("FS_SETTING_CHANGED", module, key, value, old)
  end
end

-- fn(key, value, old). owner must be unique per listener, e.g. "Disenchant:settings".
function FS.Settings:OnChange(module, owner, fn)
  FS.Bus:On("FS_SETTING_CHANGED", owner, function(_, changedModule, key, value, old)
    if changedModule == module then
      fn(key, value, old)
    end
  end)
end

function FS.Settings:GetProfile()
  local _, name = currentProfile()
  return name
end

-- Switch this character to a profile, creating it if needed. Fires FS_PROFILE_CHANGED(name).
function FS.Settings:SetProfile(name)
  assert(type(name) == "string" and name ~= "", "SetProfile(name)")
  local charKey = ns.CharKey()
  if not charKey then
    return false
  end
  ns.db.profileKeys[charKey] = name
  currentProfile()
  FS.Bus:Fire("FS_PROFILE_CHANGED", name)
  return true
end
