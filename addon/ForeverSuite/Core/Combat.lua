-- Run work now, or after combat ends if the player is in combat lockdown.
local _, ns = ...
local FS = ns.FS

FS.Combat = {}
local pending = {}

local function flush()
  FS.Bus:Off("core:combat", "PLAYER_REGEN_ENABLED")
  local jobs = pending
  pending = {}
  for _, fn in ipairs(jobs) do
    xpcall(fn, geterrorhandler())
  end
end

-- Returns true if fn ran now, false if it was deferred.
function FS.Combat:Defer(fn)
  if not InCombatLockdown() then
    fn()
    return true
  end
  pending[#pending + 1] = fn
  FS.Bus:On("PLAYER_REGEN_ENABLED", "core:combat", flush)
  return false
end
