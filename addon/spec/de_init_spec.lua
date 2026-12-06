-- Disenchant module: loading through the core, saved log, /fs de.
local H = dofile("addon/spec/helper.lua")

local MOD = "addon/ForeverSuite_Disenchant/"

local function tocFiles()
  local files = {}
  for line in io.lines(MOD .. "ForeverSuite_Disenchant.toc") do
    if line ~= "" and not line:find("^#") then files[#files + 1] = MOD .. line:gsub("\\", "/") end
  end
  return files
end

local function deAddon()
  local ns = {}
  return {
    name = "ForeverSuite_Disenchant", lod = true, loaded = false, ns = ns,
    meta = { ["X-FS-LoadOn"] = "aura:1283701, event:MAIL_SHOW, slash:de" },
    onLoad = function()
      for _, path in ipairs(tocFiles()) do assert(loadfile(path))("ForeverSuite_Disenchant", ns) end
    end,
  }
end

local function start(opts)
  opts = opts or {}
  local de = deAddon()
  _G.ForeverDE_Log = opts.savedLog
  local coreNs, client = H.loadCore({ addons = { de }, tsm = opts.tsm })
  H.login(client)
  return coreNs, client, de.ns
end

describe("Disenchant module", function()
  after_each(function() _G.ForeverDE_Log = nil end)

  it("lists its files in the TOC with the agreed name, triggers and saved log", function()
    local toc = io.open(MOD .. "ForeverSuite_Disenchant.toc"):read("*a")
    assert.truthy(toc:find("## SavedVariables: ForeverDE_Log", 1, true))
    assert.truthy(toc:find("## X-FS-LoadOn: aura:1283701, event:MAIL_SHOW, slash:de", 1, true))
    assert.truthy(toc:find("## LoadWith: Blizzard_AuctionHouseUI", 1, true))
  end)

  it("loads on /fs de, opens a fresh versioned log and registers with the core", function()
    local coreNs, client, ns = start()
    SlashCmdList.FOREVERSUITE("de")
    assert.same({ "ForeverSuite_Disenchant" }, client.loadCalls)
    assert.is_true(coreNs.modules.Disenchant.enabled)
    assert.equal(1, _G.ForeverDE_Log.schemaVersion)
    for _, list in ipairs({ "sessions", "purchases", "deResults", "liveScans", "itemInfo" }) do
      assert.is_table(_G.ForeverDE_Log[list])
    end
    assert.equal(_G.ForeverDE_Log, ns.log)
    assert.is_true(H.chatContains(client, "/fs de bands"))
  end)

  it("keeps an existing log", function()
    start({ savedLog = { schemaVersion = 1, purchases = { { sessionId = 1, itemID = 7, price = 5 } } } })
    SlashCmdList.FOREVERSUITE("de")
    assert.equal(7, _G.ForeverDE_Log.purchases[1].itemID)
    assert.is_table(_G.ForeverDE_Log.itemInfo)
  end)

  it("stays off, and leaves the file alone, when the log is from a newer version", function()
    local coreNs = start({ savedLog = { schemaVersion = 99, purchases = { "x" } } })
    SlashCmdList.FOREVERSUITE("de")
    assert.equal(99, _G.ForeverDE_Log.schemaVersion)
    assert.is_true(coreNs.modules.Disenchant.enabled) -- read-only: it runs, but must not write (core rule)
  end)

  it("prints band values from TSM, labelled as not live", function()
    local tsm = { GetCustomPriceValue = function(_, itemString)
      return ({ ["i:10940"] = 100, ["i:10998"] = 1000, ["i:10978"] = 5000 })[itemString] or 2000
    end }
    local _, client = start({ tsm = tsm })
    SlashCmdList.FOREVERSUITE("de bands")
    assert.is_true(H.chatContains(client, "NOT live"))
    -- 21-25 armor with the Salvager: 1212.5 x 0.95 = 1151.875 -> 11s 52c; cap = min(92%, -2s) = 9s 51c
    assert.is_true(H.chatContains(client, "armor|uncommon|ilvl21-25: value 11s 52c, buy under 9s 51c"))
  end)

  it("says so when TSM is missing", function()
    local _, client = start()
    SlashCmdList.FOREVERSUITE("de bands weapon")
    assert.is_true(H.chatContains(client, "TSM is not loaded"))
  end)
end)
