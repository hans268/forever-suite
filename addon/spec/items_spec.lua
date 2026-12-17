local H = dofile("addon/spec/helper.lua")

local SWORD = { name = "Sword", quality = 2, itemLevel = 25, minLevel = 20, equipLoc = "INVTYPE_WEAPON",
  sellPrice = 500, classID = 2, subclassID = 7, bindType = 2 }

describe("FS.Items", function()
  it("answers at once for a loaded item, from ids and links", function()
    local _, client = H.loadCore({})
    H.login(client)
    client.items[100] = SWORD
    local info = ForeverSuite.Items:Info(100)
    assert.equal("Sword", info.name)
    assert.equal(25, info.itemLevel)
    assert.equal(info, ForeverSuite.Items:Info("|cff1eff00|Hitem:100::::::::20:::::|h[Sword]|h|r"))
  end)

  it("returns nil until loaded, then calls back once with the info", function()
    local _, client = H.loadCore({})
    H.login(client)
    client.knownItems[200] = true
    assert.is_nil(ForeverSuite.Items:Info(200))
    local got = {}
    ForeverSuite.Items:Load(200, function(info) got[#got + 1] = info end)
    assert.same({}, got)
    client.loadItem(200, SWORD)
    assert.equal(1, #got)
    assert.equal(200, got[1].itemID)
  end)

  it("calls back at once for a loaded item and with 'unknown' for one the client does not know", function()
    local _, client = H.loadCore({})
    H.login(client)
    client.items[100] = SWORD
    local a, b, why
    ForeverSuite.Items:Load(100, function(info) a = info end)
    assert.equal("Sword", a.name)
    ForeverSuite.Items:Load(999, function(info, reason) b, why = info, reason end)
    assert.is_nil(b)
    assert.equal("unknown", why)
  end)

  it("learns commodity status from AH answers and keeps it in saved data", function()
    local ns, client = H.loadCore({})
    H.login(client)
    assert.is_nil(ForeverSuite.Items:IsCommodity(10940))
    client.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 10940)
    client.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 100, itemLevel = 25, itemSuffix = 0 })
    assert.is_true(ForeverSuite.Items:IsCommodity(10940))
    assert.is_false(ForeverSuite.Items:IsCommodity(100))
    assert.same({ [10940] = true, [100] = false }, ns.db.cache.commodity)
  end)

  it("asks the client for commodity status when it knows it", function()
    local ns, client = H.loadCore({})
    H.login(client)
    _G.Enum.ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 }
    _G.C_AuctionHouse.GetItemCommodityStatus = function(id) return id == 5 and 2 or 0 end
    assert.is_true(ForeverSuite.Items:IsCommodity(5))
    assert.is_nil(ForeverSuite.Items:IsCommodity(6))
    assert.is_true(ns.db.cache.commodity[5])
    _G.Enum.ItemCommodityStatus = nil
  end)
end)
