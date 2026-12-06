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
      Caps.Settle(s, Caps.Reserve(s, copper, items or 1, 0))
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

  it("counts a purchase when the game reports success, and frees it only on failure", function()
    Caps.Start(s, { maxCopper = 1000, maxItems = 10 }, 0)
    local a = Caps.Reserve(s, 500, 1, 0)
    local b = Caps.Reserve(s, 300, 1, 0)
    assert.equal(0, s.spent)
    assert.is_true(Caps.Settle(s, a))
    assert.equal(500, s.spent)
    assert.is_true(Caps.Release(s, b))
    assert.is_false(Caps.Settle(s, b))
    assert.equal(500, s.spent)
    assert.equal(1, s.items)
  end)

  it("keeps a purchase with no answer counted against the caps", function()
    Caps.Start(s, { maxCopper = 100, maxItems = 1 }, 0)
    Caps.Reserve(s, 100, 1, 0)
    assert.same({ false, "itemCap" }, { Caps.Check(s, 1, 1) })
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

  it("answers noSession instead of erroring before saved data is ready", function()
    assert.same({ false, "noSession" }, { Caps.Check(nil, 1, 1) })
    assert.is_false(Caps.Settle(nil, 1))
  end)
end)
