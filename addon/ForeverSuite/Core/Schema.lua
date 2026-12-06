-- Saved-table versioning and migrations. Pure: no game API.
--
-- Schema.Open(tbl, spec) -> result, state, err
--   spec = { schema = N, defaults = {...}, migrations = { [k] = function(t) ... end } }
--   migrations[k] upgrades a table from version k-1 to k, in place.
-- States:
--   "new"      tbl was nil: a fresh table from defaults.
--   "current"  tbl is at version N: defaults filled in, returned as is.
--   "migrated" tbl was older: migrated on a copy; the copy is returned. The original is untouched.
--   "readonly" tbl is newer than this code (downgrade): returned untouched; callers must not write or prune it.
--   "failed"   a migration is missing or raised an error, or tbl is not a table: result is nil, original untouched.
local _, ns = ...
local Util = ns.Util

local Schema = {}
ns.Schema = Schema

function Schema.Open(tbl, spec)
  local target = spec.schema
  if tbl == nil then
    local fresh = Util.DeepCopy(spec.defaults or {})
    fresh.schemaVersion = target
    return fresh, "new"
  end
  if type(tbl) ~= "table" then
    return nil, "failed", "saved data is not a table"
  end
  local version = tonumber(tbl.schemaVersion) or 0
  if version > target then
    return tbl, "readonly", ("saved data is version %d, this code knows %d"):format(version, target)
  end
  if version == target then
    Util.ApplyDefaults(tbl, spec.defaults)
    return tbl, "current"
  end
  local copy = Util.DeepCopy(tbl)
  local migrations = spec.migrations or {}
  for step = version + 1, target do
    local migrate = migrations[step]
    if type(migrate) ~= "function" then
      return nil, "failed", ("no migration to version %d"):format(step)
    end
    local ok, err = pcall(migrate, copy)
    if not ok then
      return nil, "failed", ("migration to version %d failed: %s"):format(step, tostring(err))
    end
  end
  copy.schemaVersion = target
  Util.ApplyDefaults(copy, spec.defaults)
  return copy, "migrated"
end

-- Remove entries whose id is <= lastId, but always keep the newest keepLatest entries (by id).
-- Order of the remaining entries is preserved. Returns the number removed.
function Schema.PruneUpTo(list, idField, lastId, keepLatest)
  if type(list) ~= "table" or lastId == nil then
    return 0
  end
  keepLatest = keepLatest or 0
  local ids = {}
  for i = 1, #list do
    local id = list[i][idField]
    if id ~= nil then
      ids[#ids + 1] = id
    end
  end
  table.sort(ids, function(a, b) return a > b end)
  local floor = ids[keepLatest] -- entries with id >= floor are among the newest
  local kept, removed = {}, 0
  for i = 1, #list do
    local id = list[i][idField]
    local isNewest = keepLatest > 0 and (floor == nil or id >= floor)
    if id ~= nil and id <= lastId and not isNewest then
      removed = removed + 1
    else
      kept[#kept + 1] = list[i]
    end
  end
  for i = 1, #list do
    list[i] = kept[i]
  end
  return removed
end
