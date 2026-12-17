local H = dofile("addon/spec/helper.lua")

describe("FS.Chars", function()
  it("snapshots the character at login, level-up and logout", function()
    local ns, client = H.loadCore({ name = "Ann" })
    H.login(client)
    local s = ForeverSuite.Chars:Snapshot()
    assert.same({ level = 12, class = "MAGE", xp = 300, xpMax = 1000, money = 1000000, lastSeen = 1000 }, s)
    client.player.level, client.now = 13, 2000
    client.fire("PLAYER_LEVEL_UP", 13)
    assert.equal(13, ForeverSuite.Chars:Snapshot("Ann-Alliance").level)
    client.money = 5
    client.fire("PLAYER_LOGOUT")
    assert.equal(5, ns.db.chars["Ann-Alliance"].core.money)
  end)

  it("returns a copy, so a module cannot change the snapshot", function()
    local _, client = H.loadCore({})
    H.login(client)
    ForeverSuite.Chars:Snapshot().level = 99
    assert.equal(12, ForeverSuite.Chars:Snapshot().level)
  end)

  it("keeps module data per character; alts are read-only and missing ones are nil", function()
    local ns, client = H.loadCore({ name = "Ann", savedDB = {
      schemaVersion = 1, chars = { ["Bob-Horde"] = { core = { level = 30 }, Planner = { target = 35 } } },
    } })
    H.login(client)
    local mine = ForeverSuite.Chars:Get("Planner")
    mine.target = 20
    assert.equal(20, ns.db.chars["Ann-Alliance"].Planner.target)
    assert.equal(35, ForeverSuite.Chars:Get("Planner", "Bob-Horde").target)
    assert.is_nil(ForeverSuite.Chars:Get("Planner", "Cid-Alliance"))
    assert.is_nil(ns.db.chars["Cid-Alliance"])
    assert.is_true(ForeverSuite.Chars:Set("Planner", { target = 40 }))
    assert.equal(40, ForeverSuite.Chars:Get("Planner").target)
    assert.same({ "Ann-Alliance", "Bob-Horde" }, ForeverSuite.Chars:List())
    assert.has_error(function() ForeverSuite.Chars:Get("core") end)
  end)

  it("asks for played time with the chat line muted, and gives the line back", function()
    local ns, client = H.loadCore({ name = "Ann" })
    H.login(client)
    assert.equal(1, client.playedRequests)
    assert.is_nil(_G.ChatFrame1.events.TIME_PLAYED_MSG)
    client.fire("TIME_PLAYED_MSG", 7200, 600)
    assert.equal(7200, ns.db.chars["Ann-Alliance"].core.played)
    client.tick(0)
    assert.is_true(_G.ChatFrame1.events.TIME_PLAYED_MSG)
  end)

  it("gives the played-time chat line back even if no answer comes", function()
    local _, client = H.loadCore({})
    H.login(client)
    client.tick(11)
    assert.is_true(_G.ChatFrame1.events.TIME_PLAYED_MSG)
  end)
end)
