-- The disenchant value model. Pure: no game API, so busted tests all of it.
-- Outcomes is ported from Salvager's Model.lua (MIT, (c) 2026 rojo; see LICENSE-THIRD-PARTY.md).
--
-- Value of one disenchant = sum over results of chance x expected quantity x material price, times (1 - AH cut).
-- With the Arcane Salvager buff, dust and essence results get one more with chance `bonusChance` (community rule:
-- 50%; the disenchant log will learn the real figure). Shards never get the bonus.
-- Buy cap (Sage's default until LO says otherwise): value - 8%, and at least 2s profit per item.
local _, ns = ...
local Data = ns.Data

local Model = {}
ns.Model = Model

Model.DEFAULTS = {
  cut = 0.05,         -- auction house cut when selling the materials (faction AH); a per-house setting
  salvager = true,    -- price with the Arcane Salvager bonus
  bonusChance = 0.5,  -- chance of one more dust/essence with the Salvager
  margin = 0.08,      -- buy at least this much under the value
  minProfit = 200,    -- copper: and at least this much profit per item
}

local function bandOf(rows, ilvl)
  for i, row in ipairs(rows) do
    if ilvl <= row.up then
      return row, (i == 1) and 1 or (rows[i - 1].up + 1)
    end
  end
end

--- What an item disenchants into.
--- @param quality number  2 uncommon, 3 rare
--- @param classID number  2 weapon, 4 armor
--- @param ilvl number     item level
--- @return table|nil { band = upper ilvl, low = lower ilvl, key, results = { {id, chance (0-1), min, max, bonus} } }
function Model.Outcomes(quality, classID, ilvl)
  if classID ~= Data.CLASS_WEAPON and classID ~= Data.CLASS_ARMOR then return nil end
  ilvl = tonumber(ilvl) or 0
  if ilvl < 1 then return nil end
  local weapon = classID == Data.CLASS_WEAPON
  if quality == 2 then
    local row, low = bandOf(Data.GREEN, ilvl)
    local dustP, essP, shardP = row.pct[1], row.pct[2], row.pct[3]
    if weapon then dustP, essP = essP, dustP end
    local ess = (weapon and Data.WEAPON_ESSENCE[row.up]) or row.ess
    local results = {
      { id = row.dust[1], chance = dustP / 100, min = row.dust[2], max = row.dust[3], bonus = true },
      { id = ess[1], chance = essP / 100, min = ess[2], max = ess[3], bonus = true },
    }
    if row.shard and shardP > 0 then
      results[3] = { id = row.shard[1], chance = shardP / 100, min = row.shard[2], max = row.shard[3], bonus = false }
    end
    return { band = row.up, low = low, key = Model.BandKey(classID, quality, low, row.up), results = results }
  elseif quality == 3 then
    local row, low = bandOf(Data.BLUE, ilvl)
    return { band = row.up, low = low, key = Model.BandKey(classID, quality, low, row.up),
      results = { { id = row.shard, chance = 1, min = 1, max = 1, bonus = false } } }
  end
  return nil
end

--- The band key agreed with Ledger: "armor|uncommon|ilvl21-25" (the top band is "ilvl61+").
function Model.BandKey(classID, quality, low, up)
  local class = classID == Data.CLASS_WEAPON and "weapon" or "armor"
  local range = up >= 999 and ("ilvl%d+"):format(low) or ("ilvl%d-%d"):format(low, up)
  return ("%s|%s|%s"):format(class, Data.QUALITY[quality] or tostring(quality), range)
end

--- A material's price, filled in from the other essence form when missing.
--- @param priceOf function(id) -> copper each, or nil
--- @return number|nil price, boolean filled (true when it came from the other essence form)
function Model.PairPrice(id, priceOf)
  local p = priceOf(id)
  if p then return p, false end
  local pair = Data.ESSENCE_PAIR[id]
  local other = pair and priceOf(pair.other)
  if not other then return nil, false end
  return math.floor(other * pair.factor + 0.5), true
end

--- Average quantity of one result: the middle of min..max, plus the Salvager's bonus chance where it applies.
function Model.MeanQty(r, salvager, bonusChance)
  local mean = (r.min + r.max) / 2
  if salvager and r.bonus then mean = mean + (bonusChance or 0) end
  return mean
end

local function opt(opts, key)
  if opts and opts[key] ~= nil then return opts[key] end
  return Model.DEFAULTS[key]
end

--- Value in copper of disenchanting one item with these outcomes, after the AH cut.
--- @param priceOf function(id) -> copper each, or nil when unknown
--- @param opts table|nil { cut, salvager, bonusChance } (Model.DEFAULTS fill the rest)
--- A missing SHARD price counts as 0 and marks the value `partial` (it can only lower the cap; the 5-10% shard is
--- the result most often unlisted). A missing dust or essence price gives no value at all (Sage, review of #11).
--- @return number|nil value, table parts, table missing material ids, boolean partial
function Model.Value(outcomes, priceOf, opts)
  local salvager, bonus, cut = opt(opts, "salvager"), opt(opts, "bonusChance"), opt(opts, "cut")
  local gross, parts, missing, partial = 0, {}, {}, false
  for _, r in ipairs(outcomes.results) do
    local price, filled = Model.PairPrice(r.id, priceOf)
    local qty = Model.MeanQty(r, salvager, bonus)
    if price then
      local each = r.chance * qty * price
      gross = gross + each
      parts[#parts + 1] = { id = r.id, chance = r.chance, qty = qty, price = price, filled = filled, value = each }
    else
      missing[#missing + 1] = r.id
      local m = Data.MATERIAL_BY_ID[r.id]
      if m and m.kind == "shard" then
        partial = true
      else
        return nil, parts, missing, partial
      end
    end
  end
  return gross * (1 - cut), parts, missing, partial
end

--- The most to pay for one item of this value: value - margin, and at least minProfit under it. 0 when not worth it.
--- @param opts table|nil { margin, minProfit }
function Model.BuyCap(value, opts)
  if type(value) ~= "number" or value <= 0 then return 0 end
  local cap = math.min(value * (1 - opt(opts, "margin")), value - opt(opts, "minProfit"))
  return math.max(0, math.floor(cap))
end

--- Every green and blue band of one item class, for tables: { {key, low, band, quality, outcomes}, ... }.
function Model.Bands(classID)
  local out = {}
  for quality, rows in pairs({ [2] = Data.GREEN, [3] = Data.BLUE }) do
    for i, row in ipairs(rows) do
      local low = (i == 1) and 1 or (rows[i - 1].up + 1)
      local outcomes = Model.Outcomes(quality, classID, low)
      out[#out + 1] = { key = outcomes.key, low = low, band = row.up, quality = quality, outcomes = outcomes }
    end
  end
  table.sort(out, function(a, b)
    if a.quality ~= b.quality then return a.quality < b.quality end
    return a.low < b.low
  end)
  return out
end
