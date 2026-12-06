-- FS.Store:Define opens a saved table through Schema.Open at its owner's ADDON_LOADED.
local _, ns = ...
local FS = ns.FS
local Schema = ns.Schema

FS.Store = {}
local states = {} -- svName -> state

-- Returns the table to use and its state. On "failed" returns nil: the caller must disable itself.
-- On "readonly" the table is returned but must not be written; Store:Prune refuses it.
function FS.Store:Define(svName, spec)
  assert(type(svName) == "string" and type(spec) == "table" and type(spec.schema) == "number",
    "Store:Define(svName, {schema = N, defaults, migrations})")
  local result, state, err = Schema.Open(_G[svName], spec)
  states[svName] = state
  if state == "failed" then
    ns.Log.Warn(("Saved data %s could not be opened (%s). It was left untouched; this addon is off until it is fixed.")
      :format(svName, tostring(err)))
    return nil, state
  end
  if state == "readonly" then
    ns.Log.Warn(("Saved data %s is from a newer version (%s). It is read-only this session, so nothing is lost.")
      :format(svName, tostring(err)))
    return result, state
  end
  if state == "migrated" then
    ns.Log.Debug(("Saved data %s migrated to version %d"):format(svName, spec.schema))
  end
  _G[svName] = result
  return result, state
end

function FS.Store:State(svName)
  return states[svName]
end

function FS.Store:IsReadOnly(svName)
  return states[svName] == "readonly"
end

-- Prune _G[svName][listKey] entries with id <= lastId, keeping the newest keepLatest (default 3).
-- Does nothing for a read-only or unopened table. Returns the number removed.
function FS.Store:Prune(svName, listKey, idField, lastId, keepLatest)
  local state = states[svName]
  if state == nil or state == "readonly" or state == "failed" then
    return 0
  end
  local sv = _G[svName]
  return Schema.PruneUpTo(sv and sv[listKey], idField, lastId, keepLatest or 3)
end
