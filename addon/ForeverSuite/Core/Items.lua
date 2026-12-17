-- Item cache. Info answers at once from memory or the client's cache and returns nil until the
-- full data is loaded; Load fetches it and calls back. Commodity status is saved once seen at the AH.
local _, ns = ...
local FS = ns.FS

FS.Items = {}
local cache = {} -- itemID -> info table (full data only)

local function instant(id)
  if C_Item and C_Item.GetItemInfoInstant then
    return C_Item.GetItemInfoInstant(id)
  end
  return GetItemInfoInstant(id)
end

local function full(id)
  if C_Item and C_Item.GetItemInfo then
    return C_Item.GetItemInfo(id)
  end
  return GetItemInfo(id)
end

local function toID(item)
  if type(item) == "number" then
    return item
  end
  if type(item) == "string" then
    return tonumber(item:match("item:(%d+)") or item)
  end
end

-- { itemID, name, link, quality, itemLevel, minLevel, equipLoc, icon, sellPrice, classID, subclassID,
--   bindType, isCommodity } or nil while the client has not loaded the item.
function FS.Items:Info(item)
  local id = toID(item)
  if not id then
    return nil
  end
  if cache[id] then
    return cache[id]
  end
  local name, link, quality, itemLevel, minLevel, _, _, _, equipLoc, icon, sellPrice, classID, subclassID, bindType = full(id)
  if not name then
    return nil
  end
  local info = {
    itemID = id, name = name, link = link, quality = quality, itemLevel = itemLevel, minLevel = minLevel,
    equipLoc = equipLoc, icon = icon, sellPrice = sellPrice, classID = classID, subclassID = subclassID,
    bindType = bindType,
  }
  cache[id] = info
  return info
end

-- Calls cb(info) once the item is loaded: at once if it already is. cb(nil, "unknown") for an item
-- the client does not know, so a caller never waits forever.
function FS.Items:Load(item, cb)
  assert(type(cb) == "function", "Items:Load(item, cb)")
  local id = toID(item)
  local info = FS.Items:Info(id)
  if info then
    cb(info)
    return
  end
  if not id or not instant(id) then
    cb(nil, "unknown")
    return
  end
  Item:CreateFromItemID(id):ContinueOnItemLoad(function()
    local loaded = FS.Items:Info(id)
    xpcall(function() cb(loaded, loaded == nil and "unknown" or nil) end, geterrorhandler())
  end)
end

-- true, false, or nil when not yet seen at the AH and the client cannot tell.
function FS.Items:IsCommodity(item)
  local id = toID(item)
  if not id then
    return nil
  end
  local saved = ns.db and ns.db.cache.commodity[id]
  if saved ~= nil then
    return saved
  end
  local status = C_AuctionHouse and C_AuctionHouse.GetItemCommodityStatus and C_AuctionHouse.GetItemCommodityStatus(id)
  if Enum.ItemCommodityStatus and status and status ~= Enum.ItemCommodityStatus.Unknown then
    local isCommodity = status == Enum.ItemCommodityStatus.Commodity
    ns.Items.NoteCommodity(id, isCommodity)
    return isCommodity
  end
  return nil
end

ns.Items = {}
-- Called by AH.lua when a search answer shows how the item is sold.
function ns.Items.NoteCommodity(id, isCommodity)
  if ns.db and type(id) == "number" then
    ns.db.cache.commodity[id] = isCommodity and true or false
  end
end

function ns.Items.Forget() -- tests and /reload-free resets
  cache = {}
end

-- A search answer tells how an item is sold: commodity answers come as COMMODITY_SEARCH_RESULTS_UPDATED.
FS.Bus:On("COMMODITY_SEARCH_RESULTS_UPDATED", "core:items", function(_, itemID)
  ns.Items.NoteCommodity(itemID, true)
end)
FS.Bus:On("ITEM_SEARCH_RESULTS_UPDATED", "core:items", function(_, itemKey)
  if type(itemKey) == "table" then
    ns.Items.NoteCommodity(itemKey.itemID, false)
  end
end)
