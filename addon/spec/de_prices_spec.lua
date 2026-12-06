-- Disenchant module: material unit values (pure).
describe("Disenchant prices", function()
  local Prices
  before_each(function()
    local ns = {}
    assert(loadfile("addon/ForeverSuite_Disenchant/Prices.lua"))("ForeverSuite_Disenchant", ns)
    Prices = ns.Prices
  end)

  local function row(price, qty, own) return { unitPrice = price, quantity = qty, isOwn = own or false } end

  it("averages the cheapest units up to the depth, ignoring own auctions and row order", function()
    local rows = { row(565, 721), row(100, 50, true), row(256, 21) }
    assert.same({ (21 * 256 + 79 * 565) / 100, 100 }, { Prices.DepthPrice(rows, 100) })
    assert.same({ 256, 1 }, { Prices.DepthPrice(rows, 1) })
  end)

  it("uses what is listed on a thin market and says how much that was", function()
    assert.same({ 500, 10 }, { Prices.DepthPrice({ row(500, 10) }, 100) })
    assert.same({ nil, 0 }, { Prices.DepthPrice({ row(100, 5, true) }, 100) })
    assert.same({ nil, 0 }, { Prices.DepthPrice({}, 100) })
  end)

  it("takes the lower of live and TSM market value", function()
    assert.equal(400, Prices.Cautious(500, 400))
    assert.equal(500, Prices.Cautious(500, 900))
    assert.equal(500, Prices.Cautious(500, nil))
    assert.is_nil(Prices.Cautious(nil, 400))
  end)

  it("cuts the price when one session sells more than a day of sales, down to a floor", function()
    assert.equal(1, Prices.Haircut(100, 150))
    assert.equal(1, Prices.Haircut(100, nil))
    assert.equal(0.9, Prices.Haircut(100, 90))
    assert.equal(0.85, Prices.Haircut(100, 10))
    assert.equal(0.5, Prices.Haircut(100, 10, 0.5))
  end)

  it("gives a unit value only for a fresh live price", function()
    local entry = { rows = { row(1000, 500) }, at = 100 }
    local o = { units = 100 }
    assert.same({ 1000, "ok", false }, { Prices.UnitValue(1, entry, 130, {}, o) })
    assert.same({ 800, "ok", false }, { Prices.UnitValue(1, entry, 130, { market = 800 }, o) })
    assert.same({ 900, "ok", false }, { Prices.UnitValue(1, entry, 130, { soldPerDay = 90 }, o) })
    assert.same({ nil, "stale", false }, { Prices.UnitValue(1, entry, 161, {}, o) })
    assert.same({ nil, "noLive", false }, { Prices.UnitValue(1, nil, 130, {}, o) })
    assert.same({ nil, "empty", false }, { Prices.UnitValue(1, { rows = {}, at = 100 }, 130, {}, o) })
  end)

  it("flags a thin market and cuts it 10% when no TSM value caps it", function()
    local entry = { rows = { row(1000, 40) }, at = 100 } -- 40 listed, 100 wanted
    assert.same({ 900, "ok", true }, { Prices.UnitValue(1, entry, 130, {}, { units = 100 }) })
    assert.same({ 800, "ok", true }, { Prices.UnitValue(1, entry, 130, { market = 800 }, { units = 100 }) })
    assert.same({ 1000, "ok", false }, { Prices.UnitValue(1, entry, 130, {}, { units = 80 }) })
  end)

  it("uses session output per material kind, with defaults", function()
    assert.equal(300, Prices.OutputUnits("dust"))
    assert.equal(80, Prices.OutputUnits("essence"))
    assert.equal(10, Prices.OutputUnits("shard"))
    assert.equal(2, Prices.OutputUnits("crystal"))
    assert.equal(50, Prices.OutputUnits("dust", { dust = 50 }))
    assert.equal(80, Prices.OutputUnits("essence", { dust = 50 }))
  end)
end)
