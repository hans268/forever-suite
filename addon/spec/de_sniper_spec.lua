-- Disenchant module: deals, sessions and the Buy Top button.
local D = dofile("addon/spec/de_helper.lua")
local H = D.H

describe("Deals (pure)", function()
  local Deals
  before_each(function()
    local ns = {}
    assert(loadfile("addon/ForeverSuite_Disenchant/Deals.lua"))("ForeverSuite_Disenchant", ns)
    Deals = ns.Deals
  end)

  local infos = { [1] = { ilvl = 28, quality = 2, classID = 4 }, [2] = { ilvl = 40, quality = 2, classID = 2 } }
  local function infoOf(id) return infos[id] end
  local function capOf(_, _, ilvl) return ilvl * 100 end

  it("searches only keys whose lowest price is under the cap, and waits for unknown items", function()
    local cands, waiting = Deals.Candidates({
      { itemKey = "k1", itemID = 1, itemLevel = 28, minPrice = 2800 }, -- at the cap: yes
      { itemKey = "k2", itemID = 2, itemLevel = 0, minPrice = 4001 },  -- item level from item info: 40 -> no
      { itemKey = "k3", itemID = 3, minPrice = 1 },                    -- no item info yet
    }, infoOf, capOf)
    assert.equal(1, #cands)
    assert.same({ "k1", 2800 }, { cands[1].itemKey, cands[1].cap })
    assert.same({ 3 }, waiting)
  end)

  it("books auctions under the cap, best profit first, never own or stacked ones", function()
    local book = Deals.NewBook()
    local cand = { itemID = 1, ilvl = 28, quality = 2, classID = 4, cap = 2000 }
    book:Update(cand, {
      { auctionID = 10, unitPrice = 1500, quantity = 1 },
      { auctionID = 11, unitPrice = 1000, quantity = 1 },
      { auctionID = 12, unitPrice = 500, quantity = 1, isOwn = true },
      { auctionID = 13, unitPrice = 500, quantity = 2 },
      { auctionID = 14, unitPrice = 2001, quantity = 1 },
    }, function() return 2500 end, 100)
    local list = book:List(100)
    assert.same({ 11, 10 }, { list[1].auctionID, list[2].auctionID })
    assert.equal(1500, list[1].profit)
  end)

  it("drops deals after their life and never offers a clicked auction again", function()
    local book = Deals.NewBook()
    local cand = { itemID = 1, ilvl = 28, quality = 2, classID = 4, cap = 2000 }
    local rows = { { auctionID = 10, unitPrice = 1500, quantity = 1 } }
    book:Update(cand, rows, function() return 2500 end, 100)
    book:Remove(10)
    book:Update(cand, rows, function() return 2500 end, 100)
    assert.is_nil(book:Top(100))
    book:Update(cand, { { auctionID = 20, unitPrice = 1500, quantity = 1 } }, function() return 2500 end, 100)
    assert.equal(20, book:Top(130).auctionID)
    assert.is_nil(book:Top(131))
  end)
end)

describe("Disenchant sniper", function()
  local client, ns, answered
  local GREEN = { itemID = 20000, itemLevel = 28, itemSuffix = 0 }

  local function answerAll(seconds)
    for _ = 1, math.floor((seconds or 60) / 0.3) do
      client.tick(0.3)
      while answered < #client.ah.calls do
        answered = answered + 1
        local c = client.ah.calls[answered]
        client.now = client.now + 0.2 -- a real answer takes ~0.3 s (an instant one after a refresh is the cache)
        if c[1] == "SendBrowseQuery" then
          client.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        elseif c[1] == "RefreshCommoditySearchResults" then
          client.fire("COMMODITY_SEARCH_RESULTS_UPDATED", c[2])
        elseif c[1] == "SendSearchQuery" or c[1] == "RefreshItemSearchResults" then
          if client.ah.commodity[c[2].itemID] then
            client.fire("COMMODITY_SEARCH_RESULTS_UPDATED", c[2].itemID)
          else
            client.fire("ITEM_SEARCH_RESULTS_UPDATED", c[2])
          end
        end
      end
    end
  end

  local function bids()
    local out = {}
    for _, c in ipairs(client.ah.calls) do
      if c[1] == "PlaceBid" then out[#out + 1] = { c[2], c[3] } end
    end
    return out
  end

  before_each(function()
    local _
    _, client, ns = D.start({ ahOpen = true,
      items = { [20000] = { name = "Bandit Jerkin", quality = 2, ilvl = 28, classID = 4 } } })
    answered = 0
    client.fire("AUCTION_HOUSE_SHOW")
    SlashCmdList.FOREVERSUITE("de")
    for _, m in ipairs(ns.Data.MATERIALS) do
      client.ah.commodity[m.id] = { { unitPrice = 1000, quantity = 500, containsOwnerItem = false, auctionID = m.id } }
    end
    -- Armor ilvl 26-30 at 1000c per material, Salvager on, 5% cut: value 1852.5c, cap min(92%, -2s) = 1652c.
    client.ah.browse = { { itemKey = GREEN, minPrice = 1200, totalQuantity = 2 } }
    client.ah.items[20000] = {
      { buyoutAmount = 1200, quantity = 1, auctionID = 77, itemKey = GREEN },
      { buyoutAmount = 1700, quantity = 1, auctionID = 78, itemKey = GREEN },
      { buyoutAmount = 900, quantity = 1, auctionID = 79, itemKey = GREEN, containsOwnerItem = true },
    }
    answerAll(120) -- first round at 20 s, a second at 80 s, refreshes every 15 s in between
  end)

  after_each(D.stop)

  it("finds the green under its cap and shows it as the top deal", function()
    local top = ns.Sniper.Book():Top(GetTime())
    assert.same({ 77, 1200, 28 }, { top.auctionID, top.price, top.ilvl })
    assert.near(1852.5, top.value, 1e-9)
    assert.equal(1, #ns.Sniper.Book():List(GetTime()))
    assert.same({ ilvl = 28, quality = 2, equipLoc = "INVTYPE_CHEST", classID = 4 }, _G.ForeverDE_Log.itemInfo[20000])
  end)

  it("buys nothing without a session", function()
    client.named.ForeverDE_BuyTop:Click()
    assert.same({}, bids())
    assert.is_true(H.chatContains(client, "start a sniping session first"))
  end)

  it("buys exactly one auction per click within the session, and logs it", function()
    SlashCmdList.FOREVERSUITE("de session 1 5")
    client.named.ForeverDE_BuyTop:Click()
    assert.same({ { 77, 1200 } }, bids())
    client.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 77)
    local p = _G.ForeverDE_Log.purchases[1]
    assert.same({ 20000, 28, 1200, 1 }, { p.itemID, p.itemLevel, p.price, p.sessionId })
    assert.equal(1, ForeverSuite.AH:Session().items)
    client.named.ForeverDE_BuyTop:Click() -- 78 is over the cap: no deal left
    assert.same({ { 77, 1200 } }, bids())
    assert.is_true(H.chatContains(client, "no deal right now"))
  end)

  it("refuses a purchase over the session gold cap", function()
    SlashCmdList.FOREVERSUITE("de session 0 5")
    client.named.ForeverDE_BuyTop:Click()
    assert.same({}, bids())
    assert.is_true(H.chatContains(client, "session gold cap reached"))
  end)

  it("logs sessions for Ledger and closes the previous one", function()
    SlashCmdList.FOREVERSUITE("de session 2 10")
    SlashCmdList.FOREVERSUITE("de session")
    local s = _G.ForeverDE_Log.sessions
    assert.equal(2, #s)
    assert.same({ 20000, 10 }, { s[1].goldCap, s[1].itemCap })
    assert.is_number(s[1].stop)
    assert.same({ 3000000, 200 }, { s[2].goldCap, s[2].itemCap })
  end)

  it("keeps the top deal fresh between rounds", function()
    answerAll(200)
    assert.equal(77, ns.Sniper.Book():Top(GetTime()).auctionID)
  end)

  it("asks for a second click before Start session resets a session with purchases", function()
    SlashCmdList.FOREVERSUITE("de session 1 5")
    client.named.ForeverDE_BuyTop:Click()
    client.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 77)
    local id = ForeverSuite.AH:Session().id
    client.named.ForeverDE_StartSession:Click()
    assert.equal(id, ForeverSuite.AH:Session().id)
    assert.equal(1, ForeverSuite.AH:Session().items)
    client.now = client.now + 1
    client.named.ForeverDE_StartSession:Click()
    assert.equal(id + 1, ForeverSuite.AH:Session().id)
    assert.equal(0, ForeverSuite.AH:Session().items)
  end)

  it("drops every deal when the AH closes", function()
    client.fire("AUCTION_HOUSE_CLOSED")
    assert.is_nil(ns.Sniper.Book():Top(GetTime()))
  end)
end)

describe("liveScans retention", function()
  it("drops rows older than 14 days and keeps at most the newest rows", function()
    local ns = {}
    assert(loadfile("addon/ForeverSuite_Disenchant/Init.lua"))("ForeverSuite_Disenchant", ns)
    local log = { liveScans = {} }
    local now = 100 * 86400
    for i = 1, 10 do log.liveScans[i] = { ts = now - (20 - i) * 86400, itemID = i } end -- days 19..10 old
    assert.equal(5, ns.PruneScans(log, now, 14, 100))
    assert.same({ 6, 7, 8, 9, 10 }, { log.liveScans[1].itemID, log.liveScans[2].itemID, log.liveScans[3].itemID,
      log.liveScans[4].itemID, log.liveScans[5].itemID })
    assert.equal(3, ns.PruneScans(log, now, 14, 2))
    assert.same({ 9, 10 }, { log.liveScans[1].itemID, log.liveScans[2].itemID })
  end)
end)

describe("Disenchant sniper start", function()
  after_each(D.stop)

  it("does not start searching if the AH closed before the first round", function()
    local _, client = D.start({ ahOpen = true })
    client.fire("AUCTION_HOUSE_SHOW")
    SlashCmdList.FOREVERSUITE("de")
    client.fire("AUCTION_HOUSE_CLOSED")
    local n = #client.ah.calls
    for _ = 1, 100 do client.tick(1) end
    for i = n + 1, #client.ah.calls do assert.not_equal("SendBrowseQuery", client.ah.calls[i][1]) end
    assert.equal(n, #client.ah.calls)
  end)
end)
