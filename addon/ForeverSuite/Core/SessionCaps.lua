-- Per-session gold and item caps for auction purchases (Warden R2). Pure: no game API.
-- The session table lives in ForeverSuite_DB.ahSession, so caps survive /reload and relog.
-- Caps reset only in Caps.Start (an explicit new session): never on a timer.
--
-- A purchase is first reserved (counted against the caps while it is on its way), then settled when the
-- player's money drops, or released if it never does. Checks always include reservations, so two quick
-- clicks can never pass a cap between them.
local _, ns = ...

local Caps = {}
ns.SessionCaps = Caps

function Caps.Start(s, limits, now)
  s.id = (s.id or 0) + 1
  s.startedAt = now
  s.maxCopper, s.maxItems = limits.maxCopper, limits.maxItems
  s.spent, s.items = 0, 0
  s.pending, s.nextToken = {}, 0
  return s.id
end

-- Changes the limits of the running session. Spending so far is kept.
function Caps.SetLimits(s, limits)
  if not s.id then return false, "noSession" end
  s.maxCopper = limits.maxCopper or s.maxCopper
  s.maxItems = limits.maxItems or s.maxItems
  return true
end

local function pendingTotals(s)
  local copper, items = 0, 0
  for _, p in ipairs(s.pending or {}) do
    copper, items = copper + p.copper, items + p.items
  end
  return copper, items
end

-- Would a purchase of `copper` for `items` items stay within both caps? Exactly at a cap is allowed.
function Caps.Check(s, copper, items)
  if not s.id or type(s.maxCopper) ~= "number" or type(s.maxItems) ~= "number" then
    return false, "noSession"
  end
  if type(copper) ~= "number" or copper < 0 or type(items) ~= "number" or items < 1 then
    return false, "badPrice"
  end
  local pc, pi = pendingTotals(s)
  if s.items + pi + items > s.maxItems then return false, "itemCap" end
  if s.spent + pc + copper > s.maxCopper then return false, "goldCap" end
  return true
end

function Caps.Reserve(s, copper, items, now)
  s.nextToken = (s.nextToken or 0) + 1
  s.pending[#s.pending + 1] = { token = s.nextToken, copper = copper, items = items, at = now }
  return s.nextToken
end

function Caps.Release(s, token)
  for i, p in ipairs(s.pending or {}) do
    if p.token == token then
      table.remove(s.pending, i)
      return true
    end
  end
  return false
end

-- The player's money dropped by `delta` copper: the oldest reservation is settled with the real amount.
function Caps.OnMoneyDrop(s, delta)
  local p = s.pending and s.pending[1]
  if not p or delta <= 0 then return false end
  table.remove(s.pending, 1)
  s.spent = s.spent + delta
  s.items = s.items + p.items
  return true
end

-- Reservations older than ttl seconds whose money never dropped: the purchase did not happen.
function Caps.Expire(s, now, ttl)
  local released = 0
  for i = #(s.pending or {}), 1, -1 do
    if now - s.pending[i].at >= ttl then
      table.remove(s.pending, i)
      released = released + 1
    end
  end
  return released
end

-- After a /reload or relog, a reservation's outcome is unknown: count it as spent (never under-count a cap).
function Caps.OnLoad(s)
  for _, p in ipairs(s.pending or {}) do
    s.spent = (s.spent or 0) + p.copper
    s.items = (s.items or 0) + p.items
  end
  s.pending = {}
end

function Caps.Snapshot(s)
  local pc, pi = pendingTotals(s)
  return { id = s.id, startedAt = s.startedAt, maxCopper = s.maxCopper, maxItems = s.maxItems,
    spentCopper = s.spent, items = s.items, pendingCopper = pc, pendingItems = pi }
end
