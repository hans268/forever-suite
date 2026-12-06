-- Material unit values for the buy caps. Pure: no game API. Each step is its own function so Sage can tune it
-- from the log (Sage's rule v0, agreed 6 Dec):
--   unit value = min(live depth price, TSM DBMarket) x sell-price ratio x sales haircut
-- The AH cut is applied once, in Model.Value. Live prices always come from this session's searches; TSM is the
-- history check, never the live price.
local _, ns = ...

local Prices = {}
ns.Prices = Prices

Prices.DEFAULTS = {
  -- Units of one material a ~200-item session puts up for sale, per kind (Sage: about 1.5 dust, 0.4 essence and
  -- 0.05 shard per armor green). Used for the depth price and the sales haircut. Later: derived from the session's
  -- item cap and the bands that drop the material.
  depthUnits = { dust = 300, essence = 80, shard = 10, crystal = 2 },
  thinFactor = 0.9,     -- a thin market (under half the wanted units listed) with no TSM value to cap it
  maxAge = 60,          -- s: a live price older than this is stale and is not used for a cap
  haircutFloor = 0.85,  -- the sales haircut never cuts deeper than this
}

--- The average unit price of the cheapest `units` units on sale, not counting your own auctions. This is what
--- selling that many units competes with: a thin cheap layer (21 dust at 2s56 under 721 at 5s65) barely moves it.
--- @param rows table { {unitPrice, quantity, isOwn}, ... } in any order
--- @return number|nil price (nil when nothing is listed), number units seen (less than `units` on a thin market)
function Prices.DepthPrice(rows, units)
  local list = {}
  for _, r in ipairs(rows or {}) do
    if not r.isOwn and type(r.unitPrice) == "number" and (r.quantity or 0) > 0 then list[#list + 1] = r end
  end
  if #list == 0 then return nil, 0 end
  table.sort(list, function(a, b) return a.unitPrice < b.unitPrice end)
  local want = math.max(1, units or 1)
  local got, cost = 0, 0
  for _, r in ipairs(list) do
    local take = math.min(r.quantity, want - got)
    got, cost = got + take, cost + take * r.unitPrice
    if got >= want then break end
  end
  return cost / got, got
end

--- The lowest listed unit price (not counting your own), for display.
function Prices.MinPrice(rows)
  local best
  for _, r in ipairs(rows or {}) do
    if not r.isOwn and type(r.unitPrice) == "number" and (r.quantity or 0) > 0 then
      best = best and math.min(best, r.unitPrice) or r.unitPrice
    end
  end
  return best
end

--- The cautious price: the lower of the live depth price and TSM's market value (when TSM has one).
function Prices.Cautious(live, market)
  if not live then return nil end
  if type(market) == "number" and market > 0 then return math.min(live, market) end
  return live
end

--- What you actually get compared with the listed price. 1.0 until your own sales exist (later PR, from the log).
function Prices.SellRatio(_)
  return 1.0
end

--- Selling more than about a day of sales moves the price: scale by soldPerDay / output, never below the floor.
--- @param soldPerDay number|nil TSM DBRegionSoldPerDay (region-wide); nil = no cut
function Prices.Haircut(outputUnits, soldPerDay, floor)
  if type(soldPerDay) ~= "number" or soldPerDay <= 0 or not outputUnits or outputUnits <= soldPerDay then return 1 end
  return math.max(floor or Prices.DEFAULTS.haircutFloor, soldPerDay / outputUnits)
end

--- The session output in units for a material kind ("dust", "essence", "shard", "crystal").
function Prices.OutputUnits(kind, depthUnits)
  local t = type(depthUnits) == "table" and depthUnits or Prices.DEFAULTS.depthUnits
  return t[kind] or Prices.DEFAULTS.depthUnits[kind] or 10
end

--- One material's unit value for the caps.
--- @param entry table|nil { rows, at } from the live scan
--- @param tsm table { market = DBMarket or nil, soldPerDay = DBRegionSoldPerDay or nil }
--- @param opts table { units (session output of this material), maxAge, haircutFloor, thinFactor }
--- @return number|nil value, string why ("ok" | "noLive" | "stale" | "empty"), boolean thin
function Prices.UnitValue(id, entry, now, tsm, opts)
  opts = opts or {}
  if not entry then return nil, "noLive", false end
  if now - entry.at > (opts.maxAge or Prices.DEFAULTS.maxAge) then return nil, "stale", false end
  local units = opts.units or 1
  local depth, got = Prices.DepthPrice(entry.rows, units)
  if not depth then return nil, "empty", false end
  tsm = tsm or {}
  local thin = got < units / 2
  local price = Prices.Cautious(depth, tsm.market)
  if thin and not tsm.market then price = price * (opts.thinFactor or Prices.DEFAULTS.thinFactor) end
  local value = price * Prices.SellRatio(id) * Prices.Haircut(units, tsm.soldPerDay, opts.haircutFloor)
  return value, "ok", thin
end
