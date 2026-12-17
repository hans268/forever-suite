local H = dofile("addon/spec/helper.lua")

local function deAddon(extra)
  local a = {
    name = "ForeverSuite_Disenchant", lod = true, loaded = false,
    meta = { ["X-FS-LoadOn"] = "aura:1283701, event:MAIL_SHOW, slash:de" },
  }
  for k, v in pairs(extra or {}) do a[k] = v end
  return a
end

describe("Loader", function()
  it("loads a module when its TOC event fires, once", function()
    local _, client = H.loadCore({ addons = { deAddon() } })
    H.login(client)
    client.fire("MAIL_SHOW")
    client.fire("MAIL_SHOW")
    assert.same({ "ForeverSuite_Disenchant" }, client.loadCalls)
  end)

  it("loads on the Salvager buff, including a buff already up at login", function()
    local _, client = H.loadCore({ addons = { deAddon() } })
    client.auras[1283701] = true
    H.login(client)
    assert.same({ "ForeverSuite_Disenchant" }, client.loadCalls)
  end)

  it("ignores other units' auras and other spells", function()
    local _, client = H.loadCore({ addons = { deAddon() } })
    H.login(client)
    client.auras[1283701] = true
    client.fire("UNIT_AURA", "target")
    assert.same({}, client.loadCalls)
    client.fire("UNIT_AURA", "player")
    assert.same({ "ForeverSuite_Disenchant" }, client.loadCalls)
  end)

  it("waits for combat to end before loading", function()
    local _, client = H.loadCore({ addons = { deAddon() } })
    H.login(client)
    client.inCombat = true
    client.fire("MAIL_SHOW")
    assert.same({}, client.loadCalls)
    client.inCombat = false
    client.fire("PLAYER_REGEN_ENABLED")
    assert.same({ "ForeverSuite_Disenchant" }, client.loadCalls)
  end)

  it("queues one load per module however often the buff event fires in combat", function()
    local ns, client = H.loadCore({ addons = { deAddon() } })
    H.login(client)
    client.inCombat = true
    client.auras[1283701] = true
    for _ = 1, 20 do
      client.fire("UNIT_AURA", "player")
    end
    local queued = 0
    for _, line in pairs(ns.db.diag.lines) do
      if line:find("will load after combat", 1, true) then queued = queued + 1 end
    end
    assert.equal(1, queued)
    client.inCombat = false
    client.fire("PLAYER_REGEN_ENABLED")
    assert.same({ "ForeverSuite_Disenchant" }, client.loadCalls)
  end)

  it("hands /fs de to the module's own handler after loading it", function()
    local got
    local addon = deAddon({
      onLoad = function()
        ForeverSuite:RegisterModule({
          name = "Disenchant", addon = "ForeverSuite_Disenchant",
          onEnable = function(FS)
            FS.Slash:Register("de", function(rest) got = rest end, "disenchant panel") -- owner filled in by the core
          end,
        })
      end,
    })
    local _, client = H.loadCore({ addons = { addon } })
    H.login(client)
    SlashCmdList.FOREVERSUITE("de show")
    assert.equal("show", got)
    SlashCmdList.FOREVERSUITE("de again")
    assert.equal("again", got)
    assert.equal(1, #client.loadCalls)
  end)

  it("skips addons that are not ForeverSuite_ load-on-demand modules", function()
    local other = { name = "OtherAddon", lod = true, meta = { ["X-FS-LoadOn"] = "event:MAIL_SHOW" } }
    local always = deAddon({ lod = false })
    local _, client = H.loadCore({ addons = { other, always } })
    H.login(client)
    client.fire("MAIL_SHOW")
    assert.same({}, client.loadCalls)
  end)

  it("reports a failed load but stays quiet about a disabled addon", function()
    local _, client = H.loadCore({ addons = { deAddon({ disabled = true }) } })
    H.login(client)
    client.fire("MAIL_SHOW")
    assert.is_false(H.chatContains(client, "Could not load"))
  end)

  it("keeps a subcommand from being taken over by another owner", function()
    local ns, client = H.loadCore({ addons = {} })
    H.login(client)
    assert.is_false(ForeverSuite.Slash:Register("version", function() end, "mine", "ForeverSuite_Other"))
    assert.is_true(H.chatContains(client, "already used by core"))
    assert.is_true(ForeverSuite.Slash:Register("x", function() end, "x", "ForeverSuite_A"))
    assert.is_false(ForeverSuite.Slash:Register("x", function() end, "x", "ForeverSuite_B"))
    assert.equal("ForeverSuite_A", ns.Slash.Owner("x"))
  end)

  it("lets only the module it loads take over a loader placeholder", function()
    local ns, client = H.loadCore({ addons = { deAddon() } })
    H.login(client)
    assert.is_false(ForeverSuite.Slash:Register("de", function() end, "theirs", "ForeverSuite_Other"))
    assert.matches("^loader:ForeverSuite_Disenchant:", ns.Slash.Owner("de"))
    assert.is_true(ForeverSuite.Slash:Register("de", function() end, "ours", "ForeverSuite_Disenchant"))
    assert.equal("ForeverSuite_Disenchant", ns.Slash.Owner("de"))
  end)

  it("refuses a module command without an owner outside onEnable", function()
    local ns, client = H.loadCore({ addons = {} })
    H.login(client)
    assert.is_false(ForeverSuite.Slash:Register("y", function() end, "y"))
    assert.is_nil(ns.Slash.Owner("y"))
    assert.is_true(H.chatContains(client, "pass your addon name"))
    assert.is_false(ForeverSuite.Slash:Register("y", function() end, "y", "loader:ForeverSuite_X:slash:y"))
  end)
end)
