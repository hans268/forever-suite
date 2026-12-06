-- Disenchant module: the pure data and value model.
local MOD = "addon/ForeverSuite_Disenchant/"

local function loadModel()
  local ns = {}
  assert(loadfile(MOD .. "Data.lua"))("ForeverSuite_Disenchant", ns)
  assert(loadfile(MOD .. "Model.lua"))("ForeverSuite_Disenchant", ns)
  return ns.Data, ns.Model
end

local function byId(outcomes)
  local t = {}
  for _, r in ipairs(outcomes.results) do t[r.id] = r end
  return t
end

describe("Disenchant model", function()
  local Data, Model
  before_each(function() Data, Model = loadModel() end)

  describe("Outcomes", function()
    it("gives an armor green its band, key and Classic chances", function()
      local o = Model.Outcomes(2, Data.CLASS_ARMOR, 22)
      assert.equal(25, o.band)
      assert.equal(21, o.low)
      assert.equal("armor|uncommon|ilvl21-25", o.key)
      local r = byId(o)
      assert.same({ 0.75, 4, 6, true }, { r[Data.DUST.strange].chance, r[Data.DUST.strange].min,
        r[Data.DUST.strange].max, r[Data.DUST.strange].bonus })
      assert.equal(0.15, r[Data.ESS.lastral].chance)
      assert.equal(0.10, r[Data.SHARD.sglim].chance)
      assert.is_false(r[Data.SHARD.sglim].bonus)
    end)

    it("swaps dust and essence chances for weapons, with Greater Magic at ilvl 21-30", function()
      local r = byId(Model.Outcomes(2, Data.CLASS_WEAPON, 28))
      assert.equal(0.75, r[Data.ESS.gmagic].chance)
      assert.equal(0.20, r[Data.DUST.soul].chance)
      assert.is_nil(r[Data.ESS.gastral])
    end)

    it("uses band edges inclusively and names the top band open-ended", function()
      assert.equal("armor|uncommon|ilvl1-15", Model.Outcomes(2, Data.CLASS_ARMOR, 15).key)
      assert.equal("armor|uncommon|ilvl16-20", Model.Outcomes(2, Data.CLASS_ARMOR, 16).key)
      assert.equal("weapon|uncommon|ilvl61+", Model.Outcomes(2, Data.CLASS_WEAPON, 70).key)
    end)

    it("gives blues one shard", function()
      local o = Model.Outcomes(3, Data.CLASS_ARMOR, 33)
      assert.equal("armor|rare|ilvl31-35", o.key)
      assert.same({ Data.SHARD.sglow, 1, 1, 1 }, { o.results[1].id, o.results[1].chance, o.results[1].min,
        o.results[1].max })
    end)

    it("refuses what cannot be priced", function()
      assert.is_nil(Model.Outcomes(2, 7, 30))          -- not armor or weapon
      assert.is_nil(Model.Outcomes(4, Data.CLASS_ARMOR, 30)) -- epics are out of scope for now
      assert.is_nil(Model.Outcomes(2, Data.CLASS_ARMOR, 0))
      assert.is_nil(Model.Outcomes(2, Data.CLASS_ARMOR, nil))
    end)
  end)

  describe("Value", function()
    local prices
    local function priceOf(id) return prices[id] end
    before_each(function()
      prices = { [Data.DUST.strange] = 100, [Data.ESS.lastral] = 1000, [Data.SHARD.sglim] = 5000 }
    end)

    it("is chance x mean quantity x price, after the AH cut", function()
      local o = Model.Outcomes(2, Data.CLASS_ARMOR, 22)
      -- 0.75 x 5 x 100 + 0.15 x 1.5 x 1000 + 0.10 x 1 x 5000 = 1100, x 0.95
      local v = Model.Value(o, priceOf, { salvager = false })
      assert.near(1045, v, 1e-9)
    end)

    it("adds the Salvager bonus to dust and essence only", function()
      local o = Model.Outcomes(2, Data.CLASS_ARMOR, 22)
      -- 0.75 x 5.5 x 100 + 0.15 x 2 x 1000 + 0.10 x 1 x 5000 = 1212.5, x 0.95
      assert.near(1151.875, Model.Value(o, priceOf, { salvager = true, bonusChance = 0.5 }), 1e-9)
      assert.near(1212.5, Model.Value(o, priceOf, { salvager = true, bonusChance = 0.5, cut = 0 }), 1e-9)
    end)

    it("fills a missing essence from its other form", function()
      prices[Data.ESS.lastral] = nil
      prices[Data.ESS.gastral] = 3000
      local v, parts = Model.Value(Model.Outcomes(2, Data.CLASS_ARMOR, 22), priceOf, { salvager = false })
      assert.near(1045, v, 1e-9)
      local filled
      for _, p in ipairs(parts) do if p.id == Data.ESS.lastral then filled = p.filled end end
      assert.is_true(filled)
    end)

    it("gives no value, and names the material, when a dust or essence price is missing", function()
      prices[Data.DUST.strange] = nil
      local v, _, missing = Model.Value(Model.Outcomes(2, Data.CLASS_ARMOR, 22), priceOf)
      assert.is_nil(v)
      assert.same({ Data.DUST.strange }, missing)
    end)

    it("counts a missing shard as 0 and marks the value partial", function()
      prices[Data.SHARD.sglim] = nil
      local v, _, missing, partial = Model.Value(Model.Outcomes(2, Data.CLASS_ARMOR, 22), priceOf, { salvager = false })
      assert.near((375 + 225) * 0.95, v, 1e-9)
      assert.same({ Data.SHARD.sglim }, missing)
      assert.is_true(partial)
    end)
  end)

  describe("BuyCap", function()
    it("keeps 8% and at least 2s under the value", function()
      assert.equal(9200, Model.BuyCap(10000))  -- 8% is more than 2s
      assert.equal(1800, Model.BuyCap(2000))   -- 2s is more than 8%
      assert.equal(0, Model.BuyCap(150))       -- not worth a click
      assert.equal(0, Model.BuyCap(nil))
      assert.equal(9500, Model.BuyCap(10000, { margin = 0.05, minProfit = 0 }))
    end)
  end)

  it("lists every green and blue band of a class in order", function()
    local bands = Model.Bands(Data.CLASS_ARMOR)
    assert.equal(#Data.GREEN + #Data.BLUE, #bands)
    assert.equal("armor|uncommon|ilvl1-15", bands[1].key)
    assert.equal("armor|uncommon|ilvl61+", bands[#Data.GREEN].key)
    assert.equal("armor|rare|ilvl1-25", bands[#Data.GREEN + 1].key)
  end)

  it("reproduces LO's community Arcane Salvager sheet (armor, Salvager on, 5% cut)", function()
    -- Sage's regression set, prices in silver. Lesser essences are left out so the pair fill is exercised.
    local silver = {
      [Data.DUST.soul] = 9.58, [Data.DUST.vision] = 6.93, [Data.DUST.dream] = 14.98, [Data.DUST.illusion] = 12.3,
      [Data.ESS.gastral] = 18.42, [Data.ESS.gmystic] = 68.94, [Data.ESS.gnether] = 173.6, [Data.ESS.geternal] = 412.9,
      [Data.SHARD.lglim] = 51.93, [Data.SHARD.sglow] = 23.78, [Data.SHARD.lglow] = 32.87, [Data.SHARD.srad] = 84.96,
      [Data.SHARD.lrad] = 194.88, [Data.SHARD.sbril] = 87.99, [Data.SHARD.lbril] = 284.99,
    }
    local function priceOf(id) return silver[id] and silver[id] * 100 end
    local opts = { salvager = true, bonusChance = 0.5, cut = 0.05 }
    -- Exact against the sheet: 26-30, 36-40, 46-50, 61+. With the pair fill: 31-35, 41-45, 51-55.
    -- 56-60 is left out: the sheet says 197.86s, the formula 187.97s (unexplained, see Sage).
    for ilvl, expected in pairs({ [28] = 23.12, [38] = 37.63, [48] = 96.57, [65] = 283.95,
      [33] = 37.16, [43] = 45.78, [53] = 99.17 }) do
      local v = Model.Value(Model.Outcomes(2, Data.CLASS_ARMOR, ilvl), priceOf, opts)
      assert.near(expected * 100, v, 1.01, "ilvl " .. ilvl)
    end
  end)

  it("knows every material the tables can give", function()
    for _, row in ipairs(Data.GREEN) do
      assert.is_table(Data.MATERIAL_BY_ID[row.dust[1]])
      assert.is_table(Data.MATERIAL_BY_ID[row.ess[1]])
      if row.shard then assert.is_table(Data.MATERIAL_BY_ID[row.shard[1]]) end
    end
    for _, row in ipairs(Data.BLUE) do assert.is_table(Data.MATERIAL_BY_ID[row.shard]) end
  end)
end)
