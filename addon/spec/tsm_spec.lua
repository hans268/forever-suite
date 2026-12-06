local H = dofile("addon/spec/helper.lua")

local function fakeTSM(values)
  local api = { calls = 0 }
  function api.GetCustomPriceValue(source, itemString)
    api.calls = api.calls + 1
    local v = values[source .. "|" .. itemString]
    if v == "throw" then error("TSM exploded") end
    return v
  end
  function api.ToItemString(link)
    return "i:" .. link:match("item:(%d+)")
  end
  function api.GetPriceSourceKeys(t)
    t[#t + 1] = "DBMarket"
    t[#t + 1] = "DBRegionSoldPerDay"
  end
  return api
end

describe("FS.TSM", function()
  it("says absent, not no-value, when TSM is not installed", function()
    local _, client = H.loadCore()
    H.login(client)
    assert.is_false(ForeverSuite.TSM:Available())
    assert.same({ nil, "absent" }, { ForeverSuite.TSM:Value("DBMarket", 2772) })
  end)

  it("returns ok values for ids, links and item strings", function()
    local tsm = fakeTSM({ ["DBMarket|i:2772"] = 1234 })
    local _, client = H.loadCore({ tsm = tsm })
    H.login(client)
    assert.same({ 1234, "ok" }, { ForeverSuite.TSM:Value("DBMarket", 2772) })
    assert.same({ 1234, "ok" }, { ForeverSuite.TSM:Value("DBMarket", "|cff1eff00|Hitem:2772::::::::|h[Iron Ore]|h|r") })
    assert.same({ 1234, "ok" }, { ForeverSuite.TSM:Value("DBMarket", "i:2772") })
  end)

  it("tells no value apart from an error, and never raises", function()
    local tsm = fakeTSM({ ["DBMarket|i:2"] = "throw" })
    local _, client = H.loadCore({ tsm = tsm })
    H.login(client)
    assert.same({ nil, "novalue" }, { ForeverSuite.TSM:Value("DBMarket", 1) })
    assert.same({ nil, "error" }, { ForeverSuite.TSM:Value("DBMarket", 2) })
    assert.same({ nil, "error" }, { ForeverSuite.TSM:Value("DBMarket", { "not an item" }) })
  end)

  it("caches hits for 5 minutes and misses for 30 seconds, keyed by source", function()
    local tsm = fakeTSM({ ["DBMarket|i:1"] = 100, ["DBHistorical|i:1"] = 90 })
    local _, client = H.loadCore({ tsm = tsm })
    H.login(client)
    ForeverSuite.TSM:Value("DBMarket", 1)
    ForeverSuite.TSM:Value("DBMarket", 1)
    assert.equal(1, tsm.calls)
    assert.same({ 90, "ok" }, { ForeverSuite.TSM:Value("DBHistorical", 1) })
    assert.equal(2, tsm.calls)
    ForeverSuite.TSM:Value("DBMarket", 7) -- miss
    client.now = client.now + 31
    ForeverSuite.TSM:Value("DBMarket", 7)
    ForeverSuite.TSM:Value("DBMarket", 1) -- hit still fresh
    assert.equal(4, tsm.calls)
    client.now = client.now + 300
    ForeverSuite.TSM:Value("DBMarket", 1)
    assert.equal(5, tsm.calls)
  end)

  it("asks for rates times 1000 and divides", function()
    local tsm = fakeTSM({ ["DBRegionSoldPerDay * 1000|i:1"] = 4 })
    local _, client = H.loadCore({ tsm = tsm })
    H.login(client)
    assert.same({ 0.004, "ok" }, { ForeverSuite.TSM:Rate("DBRegionSoldPerDay", 1) })
  end)

  it("lists TSM's price sources in the selftest report", function()
    local ns, client = H.loadCore({ tsm = fakeTSM({}) })
    H.login(client)
    SlashCmdList.FOREVERSUITE("selftest")
    assert.matches("TSM price sources %(2%): DBMarket, DBRegionSoldPerDay", table.concat(ns.db.selftest.lines, "\n"))
  end)
end)
