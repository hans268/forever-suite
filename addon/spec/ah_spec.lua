local H = dofile("addon/spec/helper.lua")

describe("FS.AH wired to the client", function()
  local client, AH
  before_each(function()
    local _
    _, client = H.loadCore()
    H.login(client)
    AH = ForeverSuite.AH
    client.fire("AUCTION_HOUSE_SHOW")
  end)

  local function names()
    local out = {}
    for i, c in ipairs(client.ah.calls) do out[i] = c[1] end
    return out
  end

  it("searches a commodity, normalises the reply, then refreshes it next time", function()
    client.ah.commodity[2772] = { { unitPrice = 500, quantity = 20, containsOwnerItem = false, auctionID = 1 } }
    local got
    AH:Request({ owner = "T", kind = "commodity", itemID = 2772, onResult = function(r) got = r end })
    client.now = client.now + 0.3
    client.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2772)
    assert.is_true(got.isCommodity)
    assert.same({ unitPrice = 500, quantity = 20, isOwn = false, auctionID = 1, itemID = 2772 }, got.rows[1])
    AH:Request({ owner = "T", kind = "commodity", itemID = 2772, onResult = function() end })
    assert.same({ "SendSearchQuery", "RefreshCommoditySearchResults" }, names())
  end)

  it("uses a sell search with level and suffix cleared for greens", function()
    client.ah.items[15000] = {
      { buyoutAmount = 900, quantity = 1, auctionID = 7, itemKey = { itemID = 15000, itemLevel = 22, itemSuffix = 5 } },
    }
    local got
    AH:Request({ owner = "T", kind = "sell", itemID = 15000, onResult = function(r) got = r end })
    assert.equal("SendSellSearchQuery", client.ah.calls[1][1])
    assert.same({ itemID = 15000, itemLevel = 0, itemSuffix = 0 }, client.ah.calls[1][2])
    client.now = client.now + 0.3
    client.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 15000, itemLevel = 22, itemSuffix = 5 })
    assert.same({ unitPrice = 900, quantity = 1, isOwn = false, auctionID = 7, itemID = 15000, itemLevel = 22, suffix = 5 },
      got.rows[1])
  end)

  it("counts another addon's search and does not double-count our own", function()
    C_AuctionHouse.SendBrowseQuery({})
    assert.equal(1, AH:Stats().used60s)
    AH:Request({ owner = "T", kind = "commodity", itemID = 1, onResult = function() end })
    client.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    assert.equal(2, AH:Stats().used60s)
  end)

  it("pumps on its ticker while the AH is open and stops when it closes", function()
    client.ah.ready = false
    AH:Request({ owner = "T", kind = "commodity", itemID = 1, onResult = function() end })
    for _ = 1, 11 do client.tick(0.1) end
    assert.equal(0, #client.ah.calls)
    client.tick(0.1) -- 1.2 s shut: one goes anyway
    assert.equal(1, #client.ah.calls)
    local failed
    AH:Request({ owner = "T", kind = "commodity", itemID = 2, onResult = function() end, onFail = function(r) failed = r end })
    client.fire("AUCTION_HOUSE_CLOSED")
    assert.equal("ahClosed", failed)
  end)

  it("warns the player once when requests are stuck", function()
    client.ah.ready = false
    for _ = 1, 310 do client.tick(0.1) end
    assert.equal("stuck", AH:Stats().state)
    assert.is_true(H.chatContains(client, "Auction house requests are stuck"))
  end)

  it("reports queue state in the selftest", function()
    SlashCmdList.FOREVERSUITE("selftest")
    assert.matches("AH queue: open, ok", table.concat(ForeverSuite_DB.selftest.lines, "\n"))
  end)
end)
