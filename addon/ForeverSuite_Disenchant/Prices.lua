-- Material unit values for the buy caps. Pure: no game API. Each step is its own function so Sage can tune it
-- from the log (Sage's rule v0, agreed 6 Dec):
--   unit value = min(live depth price, TSM DBMarket) x sell-price ratio x sales haircut
-- The AH cut is applied once, in Model.Value. Live prices always come from this session's searches; TSM is the
-- history check, never the live price.
local _, ns = ...

local Prices = {}
ns.Prices = Prices

Prices.DEFAULTS = {
  depthUnits = 100,     -- units of a material one session puts up for sale (about 200 greens' worth of one mat)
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
  local want = math.max(1, units or Prices.DEFAULTS.depthUnits)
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

--- One material's unit value for the caps.
--- @param entry table|nil { rows, at } from the live scan
--- @param tsm table { market = DBMarket or nil, soldPerDay = DBRegionSoldPerDay or nil }
--- @return number|nil value, string why ("ok" | "noLive" | "stale" | "empty")
function Prices.UnitValue(id, entry, now, tsm, opts)
  opts = opts or {}
  if not entry then return nil, "noLive" end
  if now - entry.at > (opts.maxAge or Prices.DEFAULTS.maxAge) then return nil, "stale" end
  local units = opts.depthUnits or Prices.DEFAULTS.depthUnits
  local depth = Prices.DepthPrice(entry.rows, units)
  if not depth then return nil, "empty" end
  tsm = tsm or {}
  local value = Prices.Cautious(depth, tsm.market) * Prices.SellRatio(id)
    * Prices.Haircut(units, tsm.soldPerDay, opts.haircutFloor)
  return value, "ok"
end
