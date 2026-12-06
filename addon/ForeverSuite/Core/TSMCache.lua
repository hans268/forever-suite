-- Time-limited cache for TSM values. Pure: the clock is injected.
local _, ns = ...

local TSMCache = {}
TSMCache.__index = TSMCache
ns.TSMCache = TSMCache

-- hitTTL: seconds a found value is kept; missTTL: seconds a "no value"/error answer is kept.
function TSMCache.New(now, hitTTL, missTTL)
  return setmetatable({ now = now, hitTTL = hitTTL, missTTL = missTTL, entries = {}, sets = 0 }, TSMCache)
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
  -- Scans touch thousands of items: drop expired entries every EVICT_EVERY writes so the table does not grow all session.
  self.sets = self.sets + 1
  if self.sets >= TSMCache.EVICT_EVERY then
    self:Evict()
  end
end

TSMCache.EVICT_EVERY = 500

-- Removes expired entries; returns how many were removed.
function TSMCache:Evict()
  local t, removed = self.now(), 0
  for key, e in pairs(self.entries) do
    if t >= e.expires then
      self.entries[key] = nil
      removed = removed + 1
    end
  end
  self.sets = 0
  return removed
end

function TSMCache:Clear()
  self.entries = {}
end
