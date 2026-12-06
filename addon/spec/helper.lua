-- Test helpers: load core files the way the client does (each file gets addonName, ns),
-- with a small WoW client stand-in for the game-glue files.
local H = {}

local CORE = "addon/ForeverSuite/"

function H.tocFiles()
  local files = {}
  for line in io.lines(CORE .. "ForeverSuite.toc") do
    if line ~= "" and not line:find("^#") then
      files[#files + 1] = CORE .. line:gsub("\\", "/")
    end
  end
  return files
end

-- Load only the pure files (no game API) into a fresh namespace.
function H.loadPure(...)
  local ns = {}
  for _, name in ipairs({ ... }) do
    assert(loadfile(CORE .. "Core/" .. name .. ".lua"))("ForeverSuite", ns)
  end
  return ns
end

-- A minimal client: one frame type, chat, add-on list, combat flag, auras.
function H.installClient(opts)
  opts = opts or {}
  local client = {
    chat = {},
    frames = {},
    inCombat = false,
    auras = {},
    addons = opts.addons or {}, -- list of { name, lod = bool, loaded = bool, meta = {}, onLoad = fn }
    loadCalls = {},
    now = 1000,
  }
  local function newFrame()
    local f = { events = {}, scripts = {} }
    function f:RegisterEvent(e) self.events[e] = true end
    function f:UnregisterEvent(e) self.events[e] = nil end
    function f:SetScript(k, fn) self.scripts[k] = fn end
    client.frames[#client.frames + 1] = f
    return f
  end
  function client.fire(event, ...)
    for _, f in ipairs(client.frames) do
      if f.events[event] and f.scripts.OnEvent then
        f.scripts.OnEvent(f, event, ...)
      end
    end
  end
  local function find(name)
    for i, a in ipairs(client.addons) do
      if a.name == name then
        return a, i
      end
    end
  end
  _G.CreateFrame = function() return newFrame() end
  _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) client.chat[#client.chat + 1] = msg end }
  _G.SlashCmdList = {}
  _G.geterrorhandler = function() return function(err) error(err, 0) end end
  _G.date = os.date
  _G.time = function() return client.now end
  _G.GetTime = function() return client.now end
  _G.TSM_API = opts.tsm
  _G.InCombatLockdown = function() return client.inCombat end
  _G.UnitName = function() return opts.name or "Tester", opts.surname end
  _G.UnitFactionGroup = function() return opts.faction or "Alliance" end
  _G.C_UnitAuras = {
    GetPlayerAuraBySpellID = function(id) return client.auras[id] and { spellId = id } or nil end,
  }
  _G.C_AddOns = {
    GetNumAddOns = function() return #client.addons end,
    GetAddOnInfo = function(i) return client.addons[i].name end,
    IsAddOnLoadOnDemand = function(name) local a = find(name); return a and a.lod or false end,
    IsAddOnLoaded = function(name) local a = find(name); return a and a.loaded or false end,
    GetAddOnMetadata = function(name, field) local a = find(name); return a and a.meta and a.meta[field] end,
    LoadAddOn = function(name)
      client.loadCalls[#client.loadCalls + 1] = name
      local a = find(name)
      if not a then return false, "MISSING" end
      if a.disabled then return false, "DISABLED" end
      a.loaded = true
      if a.onLoad then a.onLoad() end
      client.fire("ADDON_LOADED", name)
      return true
    end,
  }
  _G.ForeverSuite_DB = opts.savedDB
  _G.ForeverSuite = nil
  _G.SLASH_FOREVERSUITE1, _G.SLASH_FOREVERSUITE2 = nil, nil
  return client
end

-- Load the whole core as listed in its TOC; returns ns and the client.
function H.loadCore(opts)
  local client = H.installClient(opts)
  local ns = {}
  for _, path in ipairs(H.tocFiles()) do
    assert(loadfile(path))("ForeverSuite", ns)
  end
  return ns, client
end

-- Run the login sequence the client runs: ADDON_LOADED for the core, then PLAYER_LOGIN.
function H.login(client)
  client.fire("ADDON_LOADED", "ForeverSuite")
  client.fire("PLAYER_LOGIN")
end

function H.chatContains(client, text)
  for _, line in ipairs(client.chat) do
    if line:find(text, 1, true) then
      return true
    end
  end
  return false
end

return H
