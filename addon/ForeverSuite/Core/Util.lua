-- Pure helpers. No game API: loaded by busted as well as the client.
local _, ns = ...

local Util = {}
ns.Util = Util

function Util.DeepCopy(value, seen)
  if type(value) ~= "table" then
    return value
  end
  seen = seen or {}
  if seen[value] then
    return seen[value]
  end
  local copy = {}
  seen[value] = copy
  for k, v in pairs(value) do
    copy[Util.DeepCopy(k, seen)] = Util.DeepCopy(v, seen)
  end
  return copy
end

-- Fill keys missing from target with copies of defaults, recursively.
-- Existing values, including false, are never overwritten.
function Util.ApplyDefaults(target, defaults)
  if type(defaults) ~= "table" then
    return target
  end
  for k, v in pairs(defaults) do
    if target[k] == nil then
      target[k] = Util.DeepCopy(v)
    elseif type(v) == "table" and type(target[k]) == "table" then
      Util.ApplyDefaults(target[k], v)
    end
  end
  return target
end

function Util.Trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Parse a module's "## X-FS-LoadOn:" TOC field.
-- "aura:1283701, event:MAIL_SHOW, slash:de" -> { {kind="aura", value=1283701}, ... }
-- Unknown kinds and malformed entries are returned in the second result, so the loader can report them.
local KINDS = { aura = "number", event = "string", slash = "string" }

function Util.ParseLoadOn(field)
  local triggers, bad = {}, {}
  if type(field) ~= "string" then
    return triggers, bad
  end
  for entry in field:gmatch("[^,]+") do
    entry = Util.Trim(entry)
    if entry ~= "" then
      local kind, value = entry:match("^(%a+):(%S+)$")
      local want = kind and KINDS[kind:lower()]
      if want == "number" then
        value = tonumber(value)
      end
      if want and value then
        triggers[#triggers + 1] = { kind = kind:lower(), value = value }
      else
        bad[#bad + 1] = entry
      end
    end
  end
  return triggers, bad
end
