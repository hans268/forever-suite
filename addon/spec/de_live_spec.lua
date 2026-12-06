-- Disenchant module: live material prices through the core AH queue.
local H = dofile("addon/spec/helper.lua")

local MOD = "addon/ForeverSuite_Disenchant/"

local function deAddon()
  local ns = {}
  return {
    name = "ForeverSuite_Disenchant", lod = true, loaded = false, ns = ns,
    meta = { ["X-FS-LoadOn"] = "aura:1283701, event:MAIL_SHOW, slash:de" },
    onLoad = function()
      for line in io.lines(MOD .. "ForeverSuite_Disenchant.toc") do
        if line ~= "" and not line:find("^#") then assert(loadfile(MOD .. line))("ForeverSuite_Disenchant", ns) end
      end
    end,
  }
end

describe("Disenchant live prices", function()
  local client, ns, answered

  -- Answer every search the queue sends, one at a time, the way the client does.
  local function answerAll()
    for _ = 1, 200 do
      client.tick(0.3)
      while answered < #client.ah.calls do
        answered = answered + 1
        local call = client.ah.calls[answered]
        local id = (call[1] == "SendSearchQuery" and call[2].itemID) or (call[1] == "RefreshCommoditySearchResults" and call[2])
        if id then client.fire("COMMODITY_SEARCH_RESULTS_UPDATED", id) end
      end
    end
  end

  local function searched()
    local ids = {}
    for _, c in ipairs(client.ah.calls) do
      if c[1] == "SendSearchQuery" then ids[c[2].itemID] = (ids[c[2].itemID] or 0) + 1 end
    end
    return ids
  end

  before_each(function()
    local de = deAddon()
    _G.ForeverDE_Log = nil
    _G.AuctionHouseFrame = { IsShown = function() return true end }
    local _
    _, client = H.loadCore({ addons = { de } })
    ns = de.ns
    answered = 0
    H.login(client)
    client.fire("AUCTION_HOUSE_SHOW")
    SlashCmdList.FOREVERSUITE("de") -- loads the module with the AH already open
    local Data = ns.Data
    for _, m in ipairs(Data.MATERIALS) do
      client.ah.commodity[m.id] = { { unitPrice = 1000, quantity = 500, containsOwnerItem = false, auctionID = m.id } }
    end
    -- A thin cheap layer under the wall, and one of our own auctions that must not count.
    client.ah.commodity[Data.DUST.strange] = {
      { unitPrice = 100, quantity = 50, containsOwnerItem = true, auctionID = 1 },
      { unitPrice = 256, quantity = 21, containsOwnerItem = false, auctionID = 2 },
      { unitPrice = 565, quantity = 721, containsOwnerItem = false, auctionID = 3 },
    }
  end)

  after_each(function()
    _G.AuctionHouseFrame = nil
    _G.ForeverDE_Log = nil
  end)

  it("searches every material once, then refreshes instead of searching again", function()
    answerAll()
    local ids = searched()
    for _, m in ipairs(ns.Data.MATERIALS) do assert.equal(1, ids[m.id], m.name) end
    assert.is_table(ns.Live.Entry(ns.Data.DUST.strange))
  end)

  it("values a material at its depth price, not the thin cheap layer or our own auctions", function()
    answerAll()
    local v, why = ns.Live.UnitValue(ns.Data.DUST.strange)
    assert.equal("ok", why)
    assert.near((21 * 256 + 279 * 565) / 300, v, 1e-9) -- dust: 300 units of session output
  end)

  it("treats a price older than a minute as stale", function()
    answerAll()
    client.now = client.now + 61
    assert.same({ nil, "stale", false }, { ns.Live.UnitValue(ns.Data.DUST.strange) })
  end)

  it("logs one liveScans row per material per 5 minutes", function()
    answerAll()
    local n = #_G.ForeverDE_Log.liveScans
    assert.equal(#ns.Data.MATERIALS, n)
    local row
    for _, r in ipairs(_G.ForeverDE_Log.liveScans) do if r.itemID == ns.Data.DUST.strange then row = r end end
    assert.same({ 256, 742 }, { row.minBuyout, row.qty })
    client.now = client.now + 50
    answerAll()
    assert.equal(n, #_G.ForeverDE_Log.liveScans)
  end)

  it("prices the bands from live prices, labelled with the Salvager assumption", function()
    answerAll()
    SlashCmdList.FOREVERSUITE("de bands")
    assert.is_true(H.chatContains(client, "live AH prices, with Arcane Salvager, AH cut 5%"))
    SlashCmdList.FOREVERSUITE("de prices")
    assert.is_true(H.chatContains(client, "Strange Dust: lowest 2s 56c"))
  end)

  it("stops searching when the AH closes", function()
    answerAll()
    client.fire("AUCTION_HOUSE_CLOSED")
    local n = #client.ah.calls
    for _ = 1, 20 do client.tick(1) end
    assert.equal(n, #client.ah.calls)
  end)
end)
