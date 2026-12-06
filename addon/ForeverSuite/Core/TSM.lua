-- Optional TSM access. Never raises: every call returns value, status.
--   "ok"       TSM returned a number (copper for price sources)
--   "novalue"  TSM is loaded but has no value for this item and source
--   "absent"   TSM is not installed or its API is not ready
--   "error"    the call failed inside pcall, or the item could not be read; details go to the debug log.
--              In the first seconds after login TSM can be loaded but not ready and errors: that is normal,
--              so show it as "TSM loading", not as a fault. Errors are cached only 30 s.
-- TSM values are TSM data (hours old at best), never live AH prices.
local _, ns = ...
local FS = ns.FS

FS.TSM = {}
local HIT_TTL, MISS_TTL = 300, 30 -- TSM can finish loading its data after login, so misses expire fast
local cache = ns.TSMCache.New(function() return GetTime() end, HIT_TTL, MISS_TTL)
ns.tsmCache = cache
local errorCount = {} -- source -> errors this session; only the first is logged

function FS.TSM:Available()
  return type(TSM_API) == "table" and type(TSM_API.GetCustomPriceValue) == "function"
end

-- itemID, item link, or a TSM item string ("i:2772") -> TSM item string, or nil.
local function toItemString(item)
  if type(item) == "number" then
    return "i:" .. math.floor(item)
  end
  if type(item) ~= "string" then
    return nil
  end
  if item:find("^[ip]:%d") then
    return item
  end
  if item:find("item:%d") then
    if type(TSM_API.ToItemString) == "function" then
      local ok, s = pcall(TSM_API.ToItemString, item)
      if ok and type(s) == "string" then
        return s
      end
    end
    -- Fallback on purpose: base item only, suffix and bonus IDs dropped. That is the right key for
    -- disenchant values, which do not depend on the suffix. Do not "fix" it to keep the suffix.
    local id = item:match("item:(%d+)")
    return id and ("i:" .. id) or nil
  end
  return nil
end

function FS.TSM:Value(source, item)
  if not FS.TSM:Available() then
    return nil, "absent"
  end
  local itemString = toItemString(item)
  if not itemString or type(source) ~= "string" then
    ns.Log.Debug(("TSM: cannot read item %s for source %s"):format(tostring(item), tostring(source)))
    return nil, "error"
  end
  local key = source .. "|" .. itemString
  local found, value, status = cache:Get(key)
  if found then
    return value, status
  end
  local ok, result = pcall(TSM_API.GetCustomPriceValue, source, itemString)
  if not ok then
    local n = (errorCount[source] or 0) + 1
    errorCount[source] = n
    if n == 1 then
      ns.Log.Debug(("TSM error for %s: %s (later errors for this source are counted, not logged)"):format(key, tostring(result)))
    end
    value, status = nil, "error"
  elseif type(result) == "number" then
    value, status = result, "ok"
  else
    value, status = nil, "novalue"
  end
  cache:Set(key, value, status)
  return value, status
end

-- For fractional region values (DBRegionSaleRate, DBRegionSoldPerDay), which TSM rounds:
-- asks for "<source> * 1000" and divides, so 0.004 does not come back as 0.
function FS.TSM:Rate(source, item)
  local value, status = FS.TSM:Value(source .. " * 1000", item)
  if value then
    return value / 1000, status
  end
  return nil, status
end

ns.AddSelftest(function()
  if not FS.TSM:Available() then
    return { "TSM: not loaded" }
  end
  local lines = { "TSM: loaded" }
  for source, n in pairs(errorCount) do
    lines[#lines + 1] = ("TSM errors for %s: %d"):format(source, n)
  end
  if type(TSM_API.GetPriceSourceKeys) == "function" then
    local keys = {}
    local ok, err = pcall(TSM_API.GetPriceSourceKeys, keys)
    if ok then
      table.sort(keys)
      lines[#lines + 1] = ("TSM price sources (%d): %s"):format(#keys, table.concat(keys, ", "))
    else
      lines[#lines + 1] = "TSM GetPriceSourceKeys failed: " .. tostring(err)
    end
  end
  return lines
end)
