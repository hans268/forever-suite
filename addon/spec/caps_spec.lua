local H = dofile("addon/spec/helper.lua")

describe("SessionCaps", function()
  local Caps, s
  before_each(function()
    Caps = H.loadPure("SessionCaps").SessionCaps
    s = {}
  end)

  local function buyAndSettle(copper, items)
    local ok, why = Caps.Check(s, copper, items or 1)
    if ok then
      Caps.Reserve(s, copper, items or 1, 0)
      Caps.OnMoneyDrop(s, copper)
    end
    return ok, why
  end

  it("refuses everything before a session is started", function()
    assert.same({ false, "noSession" }, { Caps.Check(s, 1, 1) })
  end)

  it("items: N-1 allowed, N allowed, N+1 refused", function()
    Caps.Start(s, { maxCopper = 1e9, maxItems = 3 }, 0)
    assert.is_true(buyAndSettle(1)) -- 1
    assert.is_true(buyAndSettle(1)) -- 2 = N-1
    assert.is_true(buyAndSettle(1)) -- 3 = N
    assert.same({ false, "itemCap" }, { buyAndSettle(1) })
    assert.equal(3, s.items)
  end)

  it("gold: N-1 allowed, N allowed, N+1 refused", function()
    Caps.Start(s, { maxCopper = 300, maxItems = 200 }, 0)
    assert.is_true(buyAndSettle(199))
    assert.is_true(buyAndSettle(100)) -- 299 = N-1
    assert.is_true(buyAndSettle(1))   -- 300 = N
    assert.same({ false, "goldCap" }, { buyAndSettle(1) })
    Caps.Start(s, { maxCopper = 300, maxItems = 200 }, 0)
    assert.is_true(buyAndSettle(300))
    Caps.Start(s, { maxCopper = 300, maxItems = 200 }, 0)
    assert.same({ false, "goldCap" }, { buyAndSettle(301) })
  end)

  it("counts purchases still on their way, so quick clicks can't pass a cap", function()
    Caps.Start(s, { maxCopper = 100, maxItems = 2 }, 0)
    assert.is_true(Caps.Check(s, 60, 1)); Caps.Reserve(s, 60, 1, 0)
    assert.same({ false, "goldCap" }, { Caps.Check(s, 60, 1) })
    assert.is_true(Caps.Check(s, 40, 1)); Caps.Reserve(s, 40, 1, 0)
    assert.same({ false, "itemCap" }, { Caps.Check(s, 0, 1) })
  end)

  it("counts spend only when money drops, with the real amount", function()
    Caps.Start(s, { maxCopper = 1000, maxItems = 10 }, 0)
    Caps.Reserve(s, 500, 1, 0)
    assert.equal(0, s.spent)
    Caps.OnMoneyDrop(s, 450)
    assert.equal(450, s.spent)
    assert.equal(1, s.items)
    assert.is_false(Caps.OnMoneyDrop(s, 10)) -- no purchase pending: not ours
    assert.equal(450, s.spent)
  end)

  it("releases a reservation whose money never dropped", function()
    Caps.Start(s, { maxCopper = 100, maxItems = 1 }, 0)
    Caps.Reserve(s, 100, 1, 0)
    assert.equal(0, Caps.Expire(s, 14, 15))
    assert.equal(1, Caps.Expire(s, 15, 15))
    assert.is_true(Caps.Check(s, 100, 1))
  end)

  it("never resets on its own: only Start resets, SetLimits keeps the spending", function()
    Caps.Start(s, { maxCopper = 100, maxItems = 5 }, 0)
    buyAndSettle(80)
    Caps.SetLimits(s, { maxCopper = 200 })
    assert.equal(80, s.spent)
    assert.equal(5, s.maxItems)
    local id = s.id
    Caps.Start(s, { maxCopper = 100, maxItems = 5 }, 0)
    assert.equal(id + 1, s.id)
    assert.equal(0, s.spent)
  end)

  it("counts reservations from before a reload as spent", function()
    Caps.Start(s, { maxCopper = 100, maxItems = 5 }, 0)
    Caps.Reserve(s, 70, 2, 0)
    Caps.OnLoad(s)
    assert.equal(70, s.spent)
    assert.equal(2, s.items)
    assert.equal(0, #s.pending)
  end)

  it("refuses bad prices and quantities", function()
    Caps.Start(s, { maxCopper = 100, maxItems = 5 }, 0)
    assert.same({ false, "badPrice" }, { Caps.Check(s, -1, 1) })
    assert.same({ false, "badPrice" }, { Caps.Check(s, 1, 0) })
  end)
end)
