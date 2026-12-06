-- Time-limited cache for TSM values. Pure: the clock is injected.
local _, ns = ...

local TSMCache = {}
TSMCache.__index = TSMCache
ns.TSMCache = TSMCache

-- hitTTL: seconds a found value is kept; missTTL: seconds a "no value"/error answer is kept.
function TSMCache.New(now, hitTTL, missTTL)
  return setmetatable({ now = now, hitTTL = hitTTL, missTTL = missTTL, entries = {} }, TSMCache)
end

function TSMCache:Get(key)
  local e = self.entries[key]
  if e and self.now() < e.expires then
    return true, e.value, e.status
  end
  self.entries[key] = nil
  return false
end

function TSMCache:Set(key, value, status)
  local ttl = (status == "ok") and self.hitTTL or self.missTTL
  self.entries[key] = { value = value, status = status, expires = self.now() + ttl }
end

function TSMCache:Clear()
  self.entries = {}
end
