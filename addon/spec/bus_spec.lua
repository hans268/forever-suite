local H = dofile("addon/spec/helper.lua")

describe("Bus", function()
  local Bus, registered, errors, bus
  before_each(function()
    Bus = H.loadPure("Util", "Bus").Bus
    registered, errors = {}, {}
    bus = Bus.New({
      register = function(e) registered[e] = (registered[e] or 0) + 1 end,
      unregister = function(e) registered[e] = (registered[e] or 0) - 1 end,
      onError = function(err) errors[#errors + 1] = err end,
    })
  end)

  it("registers a game event once and unregisters when the last listener leaves", function()
    bus:On("BAG_UPDATE", "a", function() end)
    bus:On("BAG_UPDATE", "b", function() end)
    assert.equal(1, registered.BAG_UPDATE)
    bus:Off("a")
    assert.equal(1, registered.BAG_UPDATE)
    bus:Off("b", "BAG_UPDATE")
    assert.equal(0, registered.BAG_UPDATE)
    assert.is_false(bus:Has("BAG_UPDATE"))
  end)

  it("never registers FS_ messages with the game", function()
    bus:On("FS_THING", "a", function() end)
    assert.is_nil(registered.FS_THING)
  end)

  it("passes the event name and arguments, including nils", function()
    local got
    bus:On("E", "a", function(...) got = { n = select("#", ...), ... } end)
    bus:Dispatch("E", 1, nil, 3)
    assert.same({ n = 4, "E", 1, nil, 3 }, got)
  end)

  it("keeps calling other handlers when one errors", function()
    local called = false
    bus:On("E", "bad", function() error("oops") end)
    bus:On("E", "good", function() called = true end)
    bus:Dispatch("E")
    assert.is_true(called)
    assert.equal(1, #errors)
  end)

  it("lets a handler remove itself or a later handler during dispatch", function()
    local calls = {}
    bus:On("E", "a", function() calls[#calls + 1] = "a"; bus:Off("a"); bus:Off("b") end)
    bus:On("E", "b", function() calls[#calls + 1] = "b" end)
    bus:Dispatch("E")
    bus:Dispatch("E")
    assert.same({ "a" }, calls)
  end)

  it("replaces an owner's handler instead of adding a second one", function()
    local n = 0
    bus:On("E", "a", function() n = n + 1 end)
    bus:On("E", "a", function() n = n + 10 end)
    bus:Dispatch("E")
    assert.equal(10, n)
  end)

  it("calls handlers in the order they were added", function()
    local calls = {}
    for _, owner in ipairs({ "x", "y", "z" }) do
      bus:On("E", owner, function() calls[#calls + 1] = owner end)
    end
    bus:Dispatch("E")
    assert.same({ "x", "y", "z" }, calls)
  end)
end)

describe("Util.ParseLoadOn", function()
  local Util
  before_each(function()
    Util = H.loadPure("Util").Util
  end)

  it("parses aura, event and slash triggers", function()
    local t, bad = Util.ParseLoadOn(" aura:1283701, event:MAIL_SHOW ,slash:de")
    assert.same({
      { kind = "aura", value = 1283701 },
      { kind = "event", value = "MAIL_SHOW" },
      { kind = "slash", value = "de" },
    }, t)
    assert.same({}, bad)
  end)

  it("reports unknown kinds and bad values instead of guessing", function()
    local t, bad = Util.ParseLoadOn("aura:abc, zone:Goldshire, junk")
    assert.same({}, t)
    assert.same({ "aura:abc", "zone:Goldshire", "junk" }, bad)
  end)

  it("returns nothing for a missing field", function()
    local t, bad = Util.ParseLoadOn(nil)
    assert.same({}, t)
    assert.same({}, bad)
  end)
end)
