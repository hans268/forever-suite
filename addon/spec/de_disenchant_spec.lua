-- Disenchant module: the spam-safe disenchant button and the mailbox's Open AH mail.
local D = dofile("addon/spec/de_helper.lua")

local ITEMS = {
  [100] = { name = "Green Chest", quality = 2, ilvl = 28, classID = 4 },
  [101] = { name = "Green Sword", quality = 2, ilvl = 33, classID = 2 },
  [102] = { name = "Blue Ring", quality = 3, ilvl = 30, classID = 4 },
  [103] = { name = "Linen", quality = 1, ilvl = 5, classID = 7 },
}

describe("Disenchant button", function()
  local client, button

  local function start(bags)
    local _
    _, client = D.start({ items = ITEMS, bags = bags })
    SlashCmdList.FOREVERSUITE("de")
    button = client.named.ForeverDE_Disenchant
  end

  after_each(D.stop)

  local function aimed() return button.attrs["type"], button.attrs["target-bag"], button.attrs["target-slot"] end

  it("does nothing without the Arcane Salvager buff, and says why", function()
    start({ [0] = { [3] = { itemID = 100 } } })
    assert.same({}, { aimed() })
    assert.matches("No Arcane Salvager buff", button.text)
    assert.is_false(button.enabled)
  end)

  it("aims at the first green that is not bound, ignored or of the wrong kind", function()
    start({ [0] = { [1] = { itemID = 103 }, [2] = { itemID = 102 }, [3] = { itemID = 100, isBound = true },
      [4] = { itemID = 101 } } })
    client.auras[1283701] = true
    client.fire("UNIT_AURA", "player")
    assert.same({ "spell", 0, 4 }, { aimed() })
    assert.equal(13262, button.attrs.spell)
    assert.matches("Disenchant %(1 left%)", button.text)
    assert.matches("Salvager on", button.text)
  end)

  it("is safe to spam: aims at nothing while casting and while loot is open, then moves to the next item", function()
    start({ [0] = { [1] = { itemID = 100 }, [2] = { itemID = 101 } } })
    client.auras[1283701] = true
    client.fire("UNIT_AURA", "player")
    button.scripts.PreClick(button)
    client.fire("UNIT_SPELLCAST_SENT", "player", nil, "guid", 13262)
    assert.same({}, { aimed() })
    assert.matches("Disenchanting", button.text)
    client.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 13262)
    client.loot[1] = { "|Hitem:11083::|h[Soul Dust]|h", 3 }
    client.loot[2] = { "|Hitem:2589::|h[Linen Cloth]|h", 1 } -- not a disenchanting material
    client.fire("LOOT_READY")
    assert.same({}, { aimed() })
    assert.matches("Take the loot first", button.text)
    client.bags[0][1] = nil
    client.loot[1], client.loot[2] = nil, nil
    client.fire("LOOT_CLOSED")
    assert.same({ "spell", 0, 2 }, { aimed() })
    local r = _G.ForeverDE_Log.deResults
    assert.equal(1, #r)
    assert.same({ 1, 100, 28, 2, 4, 11083, 3, true },
      { r[1].deId, r[1].srcItemID, r[1].ilvl, r[1].quality, r[1].classID, r[1].matItemID, r[1].qty, r[1].salvager })
    -- Second cast: two materials (a Salvager extra) share one deId.
    button.scripts.PreClick(button)
    client.fire("UNIT_SPELLCAST_SENT", "player", nil, "guid2", 13262)
    client.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid2", 13262)
    client.loot[1] = { "|Hitem:11083::|h[Soul Dust]|h", 2 }
    client.loot[2] = { "|Hitem:11134::|h[Lesser Mystic Essence]|h", 1 }
    client.fire("LOOT_READY")
    assert.equal(3, #r)
    assert.same({ 2, 2, 101, 33, 2 }, { r[2].deId, r[3].deId, r[3].srcItemID, r[3].ilvl, r[3].classID })
  end)

  it("does not log a disenchant cast from the spellbook as the button's item", function()
    start({ [0] = { [1] = { itemID = 100 } } })
    client.auras[1283701] = true
    client.fire("UNIT_AURA", "player")
    client.fire("UNIT_SPELLCAST_SENT", "player", nil, "g", 13262) -- no PreClick: not from the button
    client.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 13262)
    client.loot[1] = { "|Hitem:11083::|h[Soul Dust]|h", 3 }
    client.fire("LOOT_READY")
    assert.equal(0, #_G.ForeverDE_Log.deResults)
  end)

  it("ignores other players' casts and other spells", function()
    start({ [0] = { [1] = { itemID = 100 } } })
    client.auras[1283701] = true
    client.fire("UNIT_AURA", "player")
    client.fire("UNIT_SPELLCAST_SENT", "party1", nil, "g", 13262)
    client.fire("UNIT_SPELLCAST_SENT", "player", nil, "g", 133)
    assert.same({ "spell", 0, 1 }, { aimed() })
  end)

  it("works without the buff when the toggle is off", function()
    start({ [0] = { [1] = { itemID = 100 } } })
    ForeverSuite.Settings:Set("Disenchant", "deRequireSalvager", false)
    client.fire("BAG_UPDATE_DELAYED")
    assert.same({ "spell", 0, 1 }, { aimed() })
    assert.matches("no Salvager", button.text)
  end)

  it("keeps its aim in combat and says so", function()
    start({ [0] = { [1] = { itemID = 100 } } })
    client.auras[1283701] = true
    client.fire("UNIT_AURA", "player")
    client.inCombat = true
    client.fire("BAG_UPDATE_DELAYED")
    assert.matches("In combat", button.text)
    assert.same({ "spell", 0, 1 }, { aimed() }) -- attributes cannot change in combat; the game blocks the cast
  end)

  it("stops when the bags are full", function()
    local full = {}
    for b = 0, 4 do
      full[b] = {}
      for slot = 1, 16 do full[b][slot] = { itemID = 100 } end
    end
    start(full)
    client.auras[1283701] = true
    client.fire("UNIT_AURA", "player")
    assert.same({}, { aimed() })
    assert.matches("Bags full", button.text)
  end)
end)

describe("Open AH mail", function()
  after_each(D.stop)

  it("takes every won auction's item, one per step, and skips other mail", function()
    local mail = {
      { invoice = "buyer", items = { [1] = true } },
      { invoice = "seller", items = {} },
      { invoice = nil, items = { [1] = true } }, -- a letter from a player
      { invoice = "buyer", items = { [2] = true } },
    }
    local _, client = D.start({ mail = mail })
    client.fire("MAIL_SHOW")
    client.named.ForeverDE_OpenMail:Click()
    assert.is_nil(mail[1].items[1])
    assert.is_true(mail[4].items[2])
    client.tick(0.5)
    assert.is_nil(mail[4].items[2])
    assert.is_true(mail[3].items[1])
    client.tick(0.5)
    assert.is_true(D.H.chatContains(client, "took 2 item(s), no won auctions left"))
  end)

  it("stops on a take that fails instead of retrying it forever", function()
    local mail = { { invoice = "buyer", items = { [1] = "stuck" } }, { invoice = "buyer", items = { [1] = true } } }
    local _, client = D.start({ mail = mail })
    client.fire("MAIL_SHOW")
    client.named.ForeverDE_OpenMail:Click()
    for _ = 1, 4 do client.tick(0.5) end
    assert.is_true(D.H.chatContains(client, "took 0 item(s), an item could not be taken"))
    assert.is_true(mail[2].items[1]) -- stopped: the player decides
  end)

  it("stops on a game error during a take", function()
    local mail = { { invoice = "buyer", items = { [1] = "stuck", [2] = true } } } -- the take of [1] is refused
    local _, client = D.start({ mail = mail })
    client.fire("MAIL_SHOW")
    client.named.ForeverDE_OpenMail:Click()
    client.fire("UI_ERROR_MESSAGE", 1, "You can't carry any more of those items.")
    client.tick(0.5)
    assert.is_true(mail[1].items[2])
    assert.is_true(D.H.chatContains(client, "can't carry any more"))
  end)

  it("stops when the bags are full", function()
    local bags = {}
    for b = 0, 4 do
      bags[b] = {}
      for slot = 1, 16 do bags[b][slot] = { itemID = 1 } end
    end
    bags[0][16] = nil
    local mail = { { invoice = "buyer", items = { [1] = true } }, { invoice = "buyer", items = { [1] = true } } }
    local _, client = D.start({ mail = mail, bags = bags })
    client.fire("MAIL_SHOW")
    client.named.ForeverDE_OpenMail:Click()
    client.tick(0.5)
    assert.is_true(mail[2].items[1])
    assert.is_true(D.H.chatContains(client, "bags are full"))
  end)
end)
