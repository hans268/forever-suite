-- Loads load-on-demand modules on the triggers each one lists in its own TOC:
--   ## X-FS-LoadOn: aura:1283701, event:MAIL_SHOW, slash:de
-- LoadWith (e.g. Blizzard_AuctionHouseUI) is handled by the game itself, not here.
-- The core never names a module: it reads every ForeverSuite_* addon at PLAYER_LOGIN.
local _, ns = ...
local FS = ns.FS
local Util = ns.Util

local Loader = {}
ns.Loader = Loader

local armed = {} -- addonName -> { owners = {busOwner = event}, slashes = {sub = owner} }
local deferred = {} -- addonName -> true while a load waits for combat to end

function Loader.Clear(name)
  local entry = armed[name]
  if not entry then
    return
  end
  for owner, event in pairs(entry.owners) do
    FS.Bus:Off(owner, event)
  end
  for sub, owner in pairs(entry.slashes) do
    ns.Slash.Unregister(sub, owner)
  end
  armed[name] = nil
end

-- Returns true if the addon is loaded after the call.
function Loader.Load(name, why)
  if C_AddOns.IsAddOnLoaded(name) then
    Loader.Clear(name)
    return true
  end
  if InCombatLockdown() then
    -- Modules create secure buttons while loading, which combat lockdown forbids.
    -- UNIT_AURA fires often in combat: queue one load per addon, not one per event.
    if not deferred[name] then
      deferred[name] = true
      ns.Log.Debug(("%s will load after combat (%s)"):format(name, tostring(why)))
      FS.Combat:Defer(function()
        deferred[name] = nil
        Loader.Load(name, why)
      end)
    end
    return false
  end
  local loaded, reason = C_AddOns.LoadAddOn(name)
  if loaded then
    ns.Log.Debug(("loaded %s (%s)"):format(name, tostring(why)))
    Loader.Clear(name)
    return true
  end
  if reason == "DISABLED" then
    ns.Log.Debug(("%s is disabled in the AddOns list"):format(name))
  else
    ns.Log.Warn(("Could not load %s: %s"):format(name, tostring(reason)))
  end
  return false
end

local function hasPlayerAura(spellID)
  if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then
    return false
  end
  local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
  return ok and aura ~= nil
end

local function arm(name, trigger)
  local entry = armed[name]
  local owner = ("loader:%s:%s:%s"):format(name, trigger.kind, tostring(trigger.value))
  if trigger.kind == "event" then
    entry.owners[owner] = trigger.value
    FS.Bus:On(trigger.value, owner, function()
      Loader.Load(name, "event " .. trigger.value)
    end)
  elseif trigger.kind == "aura" then
    entry.owners[owner] = "UNIT_AURA"
    FS.Bus:On("UNIT_AURA", owner, function(_, unit)
      if unit == "player" and hasPlayerAura(trigger.value) then
        Loader.Load(name, "aura " .. trigger.value)
      end
    end)
    if hasPlayerAura(trigger.value) then -- the buff may already be up after a /reload
      Loader.Load(name, "aura " .. trigger.value)
    end
  elseif trigger.kind == "slash" then
    local sub = trigger.value:lower()
    entry.slashes[sub] = owner
    ns.Slash.Register(sub, function(rest)
      if Loader.Load(name, "/fs " .. sub) and ns.Slash.Owner(sub) ~= owner then
        ns.Slash.Run(sub, rest) -- hand the same command to the module's own handler
      end
    end, "load " .. name, owner)
  end
end

function Loader.Start()
  for i = 1, C_AddOns.GetNumAddOns() do
    local name = C_AddOns.GetAddOnInfo(i)
    if type(name) == "string" and name:find("^ForeverSuite_")
      and C_AddOns.IsAddOnLoadOnDemand(name) and not C_AddOns.IsAddOnLoaded(name) then
      local triggers, bad = Util.ParseLoadOn(C_AddOns.GetAddOnMetadata(name, "X-FS-LoadOn"))
      for _, entry in ipairs(bad) do
        ns.Log.Debug(("%s: ignored load trigger '%s'"):format(name, entry))
      end
      if #triggers > 0 then
        armed[name] = { owners = {}, slashes = {} }
        for _, trigger in ipairs(triggers) do
          if armed[name] then -- an aura trigger can load the addon while arming
            arm(name, trigger)
          end
        end
      end
    end
  end
end

function Loader.Armed()
  return armed
end
