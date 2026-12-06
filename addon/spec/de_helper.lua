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

-- opts: savedLog, tsm, ahOpen (an AuctionHouseFrame that is shown), items = { [itemID] = {name, quality, ilvl, classID} }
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
  local items = opts.items or {}
  _G.GetItemInfo = function(id)
    local i = items[id]
    if not i then return nil end
    return i.name, nil, i.quality, i.ilvl, nil, nil, nil, nil, "INVTYPE_CHEST", nil, nil, i.classID
  end
  _G.C_Item = { RequestLoadItemDataByID = function() end }
  local coreNs, client = H.loadCore({ addons = { de }, tsm = opts.tsm })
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
    local f = permissive(base())
    if name then client.named[name] = f end
    return f
  end
  H.login(client)
  return coreNs, client, ns
end

function D.stop()
  _G.ForeverDE_Log, _G.AuctionHouseFrame, _G.GetItemInfo, _G.C_Item = nil, nil, nil, nil
end

D.H = H
return D
