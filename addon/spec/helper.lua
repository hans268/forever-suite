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
    function f:Click() if self.scripts.OnClick then self.scripts.OnClick(self, "LeftButton") end end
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
  client.money = opts.money or 1000000
  _G.GetMoney = function() return client.money end
  function client.spend(copper)
    client.money = client.money - copper
    client.fire("PLAYER_MONEY")
  end
  _G.UIParent = {}
  _G.InCombatLockdown = function() return client.inCombat end
  _G.UnitName = function() return opts.name or "Tester", opts.surname end
  _G.UnitFactionGroup = function() return opts.faction or "Alliance" end
  client.player = { level = 12, class = "MAGE", xp = 300, xpMax = 1000 }
  _G.UnitLevel = function() return client.player.level end
  _G.UnitClass = function() return "Mage", client.player.class end
  _G.UnitXP = function() return client.player.xp end
  _G.UnitXPMax = function() return client.player.xpMax end
  client.playedRequests = 0
  _G.RequestTimePlayed = function() client.playedRequests = client.playedRequests + 1 end
  _G.NUM_CHAT_WINDOWS = 2
  _G.ChatFrame1 = newFrame()
  _G.ChatFrame1:RegisterEvent("TIME_PLAYED_MSG")
  function _G.ChatFrame1:IsEventRegistered(e) return self.events[e] == true end
  _G.ChatFrame2 = nil
  -- Item data: client.items[id] = { name, quality, ... } once "loaded"; client.knownItems[id] = true if it exists.
  client.items, client.knownItems, client.itemWaits = {}, {}, {}
  _G.C_Item = {
    GetItemInfoInstant = function(id) if client.knownItems[id] or client.items[id] then return id end end,
    GetItemInfo = function(id)
      local i = client.items[id]
      if i then
        return i.name, "|Hitem:" .. id .. "|h", i.quality, i.itemLevel, i.minLevel, nil, nil, nil, i.equipLoc, 1, i.sellPrice,
          i.classID, i.subclassID, i.bindType
      end
    end,
  }
  _G.Item = {
    CreateFromItemID = function(_, id)
      return { ContinueOnItemLoad = function(_, cb) client.itemWaits[#client.itemWaits + 1] = { id = id, cb = cb } end }
    end,
  }
  function client.loadItem(id, info)
    client.items[id] = info
    for _, w in ipairs(client.itemWaits) do
      if w.id == id and not w.done then w.done = true; w.cb() end
    end
  end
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
  -- Auction house stand-in: records calls, holds results, and a lock flag.
  local ah = { calls = {}, ready = true, commodity = {}, items = {}, browse = {} }
  client.ah = ah
  local function rec(name) return function(...) ah.calls[#ah.calls + 1] = { name, ... } end end
  _G.C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return ah.ready end,
    MakeItemKey = function(itemID, itemLevel, suffix) return { itemID = itemID, itemLevel = itemLevel or 0, itemSuffix = suffix or 0 } end,
    SendSearchQuery = rec("SendSearchQuery"), SendSellSearchQuery = rec("SendSellSearchQuery"),
    SendBrowseQuery = rec("SendBrowseQuery"),
    RefreshCommoditySearchResults = rec("RefreshCommoditySearchResults"),
    RefreshItemSearchResults = rec("RefreshItemSearchResults"),
    GetNumCommoditySearchResults = function(id) return #(ah.commodity[id] or {}) end,
    GetCommoditySearchResultInfo = function(id, i) return (ah.commodity[id] or {})[i] end,
    GetNumItemSearchResults = function(key) return #(ah.items[key.itemID] or {}) end,
    GetItemSearchResultInfo = function(key, i) return (ah.items[key.itemID] or {})[i] end,
    GetBrowseResults = function() return ah.browse end,
    PlaceBid = rec("PlaceBid"), StartCommoditiesPurchase = rec("StartCommoditiesPurchase"),
    ConfirmCommoditiesPurchase = rec("ConfirmCommoditiesPurchase"),
    CancelCommoditiesPurchase = rec("CancelCommoditiesPurchase"),
  }
  _G.Enum = {
    AuctionHouseSortOrder = { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4 },
    AuctionHouseError = { NotEnoughMoney = 0, HigherBid = 1, BidIncrement = 2, BidOwn = 3, ItemNotFound = 4, IsBusy = 8 },
  }
  client.tickers = {}
  _G.C_Timer = {
    NewTicker = function(_, fn)
      local t = { fn = fn }
      function t:Cancel() self.cancelled = true end
      client.tickers[#client.tickers + 1] = t
      return t
    end,
    After = function(delay, fn) client.tickers[#client.tickers + 1] = { fn = fn, once = true, due = client.now + delay } end,
  }
  function client.tick(seconds)
    client.now = client.now + (seconds or 0.1)
    for _, t in ipairs(client.tickers) do
      if not t.cancelled and (not t.due or client.now >= t.due) then
        t.fn()
        if t.once then t.cancelled = true end
      end
    end
  end
  _G.hooksecurefunc = function(tbl, name, hook)
    local orig = tbl[name]
    tbl[name] = function(...) local r = { orig(...) }; hook(...); return unpack(r) end
  end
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
