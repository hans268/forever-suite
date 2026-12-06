local H = dofile("addon/spec/helper.lua")

describe("buy choke point", function()
  local ns, client, AH, events, deal, button
  local function calls(name)
    local out = {}
    for _, c in ipairs(client.ah.calls) do
      if c[1] == name then out[#out + 1] = c end
    end
    return out
  end

  before_each(function()
    ns, client = H.loadCore()
    H.login(client)
    AH = ForeverSuite.AH
    events = {}
    ForeverSuite.Bus:On("FS_AH_BUY", "spec", function(_, owner, status, info)
      events[#events + 1] = { owner = owner, status = status, info = info }
    end)
    client.fire("AUCTION_HOUSE_SHOW")
    deal = { kind = "item", auctionID = 1, buyout = 100 }
    button = AH:CreateBuyButton("FSTestBuy", nil, "Disenchant", function() return deal end)
  end)

  it("exposes no way to buy except the button", function()
    for name in pairs(AH) do
      assert.is_nil(name:lower():find("buy$"), "public buy call " .. name)
      assert.is_nil(name:lower():find("purchase"), "public purchase call " .. name)
    end
  end)

  it("refuses to buy before a session sets the caps", function()
    button:Click()
    assert.equal(0, #calls("PlaceBid"))
    assert.equal("noSession", events[1].info.reason)
  end)

  it("buys exactly one auction per click and clears the armed state", function()
    AH:StartSession({ maxCopper = 1000, maxItems = 10 })
    AH:SetBuyArmed("Disenchant", true)
    button:Click()
    assert.same({ { "PlaceBid", 1, 100 } }, calls("PlaceBid"))
    assert.is_nil(next(ns.ahQueue.armed))
  end)

  it("stops at the item cap: N allowed, N+1 refused", function()
    AH:StartSession({ maxCopper = 1e9, maxItems = 2 })
    button:Click(); client.spend(100)
    button:Click(); client.spend(100)
    button:Click()
    assert.equal(2, #calls("PlaceBid"))
    assert.equal("itemCap", events[#events].info.reason)
  end)

  it("stops at the gold cap, counting purchases still on their way", function()
    AH:StartSession({ maxCopper = 250, maxItems = 200 })
    button:Click()          -- 100 reserved
    button:Click()          -- 200 reserved
    button:Click()          -- 300 > 250: refused before any money moved
    assert.equal(2, #calls("PlaceBid"))
    assert.equal("goldCap", events[#events].info.reason)
    deal = { kind = "item", auctionID = 2, buyout = 50 }
    button:Click()          -- exactly 250: allowed
    assert.equal(3, #calls("PlaceBid"))
  end)

  it("keeps the caps across a reload", function()
    AH:StartSession({ maxCopper = 1e9, maxItems = 1 })
    button:Click(); client.spend(100)
    local saved = ForeverSuite_DB
    local _, client2 = H.loadCore({ savedDB = saved })
    H.login(client2)
    client2.fire("AUCTION_HOUSE_SHOW")
    assert.equal(1, ForeverSuite.AH:Session().items)
    assert.equal(100, ForeverSuite.AH:Session().spentCopper)
    local b2 = ForeverSuite.AH:CreateBuyButton("FSTestBuy2", nil, "Disenchant", function() return deal end)
    b2:Click()
    local placed = 0
    for _, c in ipairs(client2.ah.calls) do
      if c[1] == "PlaceBid" then placed = placed + 1 end
    end
    assert.equal(0, placed)
  end)

  it("refuses while the auction house is closed", function()
    AH:StartSession({ maxCopper = 1000, maxItems = 10 })
    client.fire("AUCTION_HOUSE_CLOSED")
    button:Click()
    assert.equal(0, #calls("PlaceBid"))
    assert.equal("ahClosed", events[1].info.reason)
  end)

  describe("commodities", function()
    before_each(function()
      AH:StartSession({ maxCopper = 10000, maxItems = 200 })
      deal = { kind = "commodity", itemID = 10940, quantity = 20, unitCeiling = 100 } -- ceiling total 2000
    end)

    it("confirms a quote within the ceiling, once", function()
      button:Click()
      assert.same({ { "StartCommoditiesPurchase", 10940, 20 } }, calls("StartCommoditiesPurchase"))
      client.now = client.now + 0.5
      client.fire("COMMODITY_PRICE_UPDATED", 95, 1900)
      client.fire("COMMODITY_PRICE_UPDATED", 95, 1900)
      assert.same({ { "ConfirmCommoditiesPurchase", 10940, 20 } }, calls("ConfirmCommoditiesPurchase"))
      client.spend(1900)
      assert.equal(20, AH:Session().items)
      assert.equal(1900, AH:Session().spentCopper)
    end)

    it("allows only one pending Start: a click meanwhile does nothing", function()
      button:Click()
      button:Click()
      assert.equal(1, #calls("StartCommoditiesPurchase"))
      assert.equal("busy", events[#events].info.reason)
    end)

    it("cancels a quote over the ceiling", function()
      button:Click()
      client.fire("COMMODITY_PRICE_UPDATED", 101, 2020)
      assert.equal(0, #calls("ConfirmCommoditiesPurchase"))
      assert.equal(1, #calls("CancelCommoditiesPurchase"))
      assert.equal("overCeiling", events[#events].info.reason)
      assert.equal(0, AH:Session().pendingItems)
    end)

    it("cancels when no quote comes within 2 s", function()
      button:Click()
      client.tick(1.9)
      assert.equal(0, #calls("CancelCommoditiesPurchase"))
      client.tick(0.2)
      assert.equal(1, #calls("CancelCommoditiesPurchase"))
      assert.equal("noQuote", events[#events].info.reason)
    end)

    it("cancels a quote that would pass the gold cap at confirm time", function()
      AH:SetSessionLimits({ maxCopper = 2100 })
      local commodity = deal
      deal = { kind = "item", auctionID = 5, buyout = 100 }
      button:Click()                  -- 100 reserved
      deal = commodity
      button:Click()                  -- 2000 reserved: 2100 in all, allowed
      client.spend(300)               -- the item cost more than reserved (spent 300)
      client.fire("COMMODITY_PRICE_UPDATED", 95, 1900) -- 300 + 1900 > 2100
      assert.equal(0, #calls("ConfirmCommoditiesPurchase"))
      assert.equal("goldCap", events[#events].info.reason)
    end)

    it("cancels a pending purchase when the AH closes", function()
      button:Click()
      client.fire("AUCTION_HOUSE_CLOSED")
      assert.equal(1, #calls("CancelCommoditiesPurchase"))
      assert.equal("ahClosed", events[#events].info.reason)
    end)
  end)
end)
