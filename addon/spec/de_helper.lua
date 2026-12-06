-- Disenchant module test helpers: the core and the module loaded the way the client loads them,
-- with frames that accept any UI call (the panel's layout is not under test).
local H = dofile("addon/spec/helper.lua")

local D = {}
local MOD = "addon/ForeverSuite_Disenchant/"

local function permissive(f)
  return setmetatable(f or {}, { __index = function(_, k)
    if k == "CreateFontString" then
      return function()
        local t = { text = "" }
        function t:SetText(v) self.text = v end
        return permissive(t)
      end
    end
    return function() end
  end })
end

function D.tocFiles()
  local files = {}
  for line in io.lines(MOD .. "ForeverSuite_Disenchant.toc") do
    if line ~= "" and not line:find("^#") then files[#files + 1] = MOD .. line:gsub("\\", "/") end
  end
  return files
end

-- opts: savedLog, tsm, ahOpen (an AuctionHouseFrame that is shown),
--   mail (an inbox; MailFrame is then shown), bags, items = { [itemID] = {name, quality, ilvl, classID} }
function D.start(opts)
  opts = opts or {}
  local ns = {}
  local de = {
    name = "ForeverSuite_Disenchant", lod = true, loaded = false,
    meta = { ["X-FS-LoadOn"] = "aura:1283701, event:MAIL_SHOW, slash:de" },
    onLoad = function()
      for _, path in ipairs(D.tocFiles()) do assert(loadfile(path))("ForeverSuite_Disenchant", ns) end
    end,
  }
  _G.ForeverDE_Log = opts.savedLog
  _G.AuctionHouseFrame = opts.ahOpen and permissive({ IsShown = function() return true end }) or nil
  _G.MailFrame = opts.mail and permissive({ IsShown = function() return true end }) or nil
  local items = opts.items or {}
  _G.GetItemInfo = function(id)
    local i = items[id]
    if not i then return nil end
    return i.name, nil, i.quality, i.ilvl, nil, nil, nil, nil, "INVTYPE_CHEST", nil, nil, i.classID
  end
  _G.C_Item = { RequestLoadItemDataByID = function() end }
  -- Bags: bags[bag][slot] = { itemID, isBound }; 16 slots each; free = empty slots.
  local bags = opts.bags or {}
  for b = 0, 4 do bags[b] = bags[b] or {} end
  _G.C_Container = {
    GetContainerNumSlots = function() return 16 end,
    GetContainerItemInfo = function(b, slot) return bags[b][slot] end,
    GetContainerNumFreeSlots = function(b)
      local n = 16
      for _ in pairs(bags[b]) do n = n - 1 end
      return n
    end,
  }
  _G.IsShiftKeyDown = function() return false end
  -- Loot window: loot = { { link, qty }, ... }
  local loot = {}
  _G.GetNumLootItems = function() return #loot end
  _G.GetLootSlotLink = function(i) return loot[i] and loot[i][1] end
  _G.GetLootSlotInfo = function(i) return nil, nil, loot[i] and loot[i][2] end
  -- Inbox: mail = { { invoice = "buyer"|..., items = { [a] = true } }, ... }; TakeInboxItem removes the item and
  -- fires MAIL_INBOX_UPDATE; an item set to "stuck" stays (a take the server refuses).
  local mail = opts.mail or {}
  local clientRef
  _G.GetInboxNumItems = function() return #mail end
  _G.GetInboxInvoiceInfo = function(i) return mail[i].invoice end
  _G.GetInboxHeaderInfo = function(i) return nil, nil, nil, nil, nil, nil, nil, next(mail[i].items) ~= nil end
  _G.GetInboxItem = function(i, a) return mail[i].items[a] and "item" or nil end
  _G.TakeInboxItem = function(i, a)
    if mail[i].items[a] == "stuck" then return end
    mail[i].items[a] = nil
    local placed = false
    for b = 0, 4 do
      for slot = 1, 16 do
        if not placed and not bags[b][slot] then bags[b][slot] = { itemID = 1 }; placed = true end
      end
    end
    if clientRef then clientRef.fire("MAIL_INBOX_UPDATE") end
  end
  local coreNs, client = H.loadCore({ addons = { de }, tsm = opts.tsm })
  clientRef = client
  -- Tickers that keep their interval (the core helper runs every ticker on every tick).
  _G.C_Timer.NewTicker = function(interval, fn)
    local t = { due = client.now + interval }
    t.fn = function() t.due = client.now + interval; fn() end
    function t:Cancel() self.cancelled = true end
    client.tickers[#client.tickers + 1] = t
    return t
  end
  local base = _G.CreateFrame
  client.named = {}
  _G.CreateFrame = function(_, name)
    local f = base()
    f.attrs = {}
    function f:SetAttribute(k, v) self.attrs[k] = v end
    function f:GetAttribute(k) return self.attrs[k] end
    function f:SetText(v) self.text = v end
    function f:SetEnabled(v) self.enabled = v end
    f = permissive(f)
    if name then client.named[name] = f end
    return f
  end
  client.bags, client.loot, client.mail = bags, loot, mail
  H.login(client)
  return coreNs, client, ns
end

function D.stop()
  _G.ForeverDE_Log, _G.AuctionHouseFrame, _G.MailFrame, _G.GetItemInfo, _G.C_Item = nil, nil, nil, nil, nil
  _G.C_Container, _G.IsShiftKeyDown, _G.GetNumLootItems, _G.GetLootSlotLink, _G.GetLootSlotInfo = nil, nil, nil, nil, nil
  _G.GetInboxNumItems, _G.GetInboxInvoiceInfo, _G.GetInboxHeaderInfo, _G.GetInboxItem, _G.TakeInboxItem =
    nil, nil, nil, nil, nil
end

D.H = H
return D
