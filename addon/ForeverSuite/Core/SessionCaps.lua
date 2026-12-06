-- Per-session gold and item caps for auction purchases (Warden R2). Pure: no game API.
-- The session table lives in ForeverSuite_DB.ahSession, so caps survive /reload and relog.
-- Caps reset only in Caps.Start (an explicit new session): never on a timer.
--
-- A purchase is first reserved, then settled when the game reports it succeeded, or released only when the game
-- reports it failed. A purchase with no answer stays reserved, which counts against the caps like spending.
-- Checks always include reservations, so two quick clicks can never pass a cap between them.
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
  if not s or not s.id then return false, "noSession" end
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
  if not s or not s.id or type(s.maxCopper) ~= "number" or type(s.maxItems) ~= "number" then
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

-- The game said the purchase succeeded: it is counted with its reserved amount (the exact buyout, or the
-- commodity's quoted total). Settling never depends on money changes, which other spending also causes.
function Caps.Settle(s, token)
  for i, p in ipairs(s and s.pending or {}) do
    if p.token == token then
      table.remove(s.pending, i)
      s.spent = s.spent + p.copper
      s.items = s.items + p.items
      return true
    end
  end
  return false
end

-- Tokens of pending item purchases (for releasing on an unambiguous failure).
function Caps.PendingTokens(s)
  local out = {}
  for _, p in ipairs(s and s.pending or {}) do out[#out + 1] = p.token end
  return out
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
  if not s then return {} end
  local pc, pi = pendingTotals(s)
  return { id = s.id, startedAt = s.startedAt, maxCopper = s.maxCopper, maxItems = s.maxItems,
    spentCopper = s.spent, items = s.items, pendingCopper = pc, pendingItems = pi }
end
