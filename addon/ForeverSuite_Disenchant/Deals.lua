-- Deals: greens listed under their band's buy cap. Pure: no game API (item info and caps are passed in).
--
-- A browse reply lists each item key with its lowest price; keys whose lowest price is under the cap get an item
-- search, and each auction under the cap becomes a deal. The book keeps deals by auction ID, drops them when they
-- are older than DEAL_LIFE or were bought, and hands out the most profitable fresh one for the Buy Top button.
local _, ns = ...

local Deals = {}
ns.Deals = Deals

Deals.DEAL_LIFE = 30 -- s a deal stays buyable without a fresh item search

--- Item keys worth an item search.
--- @param rows table browse rows { itemKey, minPrice, itemID, itemLevel }
--- @param infoOf function(itemID) -> { ilvl, quality, classID } or nil (not cached yet)
--- @param capOf function(classID, quality, ilvl) -> cap (copper) or nil
--- @return table { {itemKey, itemID, ilvl, quality, classID, cap}, ... }, table itemIDs without item info yet
function Deals.Candidates(rows, infoOf, capOf)
  local out, waiting = {}, {}
  for _, r in ipairs(rows or {}) do
    local info = r.itemID and infoOf(r.itemID)
    if not info then
      if r.itemID then waiting[#waiting + 1] = r.itemID end
    else
      local ilvl = (r.itemLevel and r.itemLevel > 0) and r.itemLevel or info.ilvl
      local cap = capOf(info.classID, info.quality, ilvl)
      if cap and cap > 0 and type(r.minPrice) == "number" and r.minPrice <= cap then
        out[#out + 1] = { itemKey = r.itemKey, itemID = r.itemID, ilvl = ilvl, quality = info.quality,
          classID = info.classID, cap = cap, minPrice = r.minPrice }
      end
    end
  end
  return out, waiting
end

local Book = {}
Book.__index = Book

function Deals.NewBook()
  return setmetatable({ byAuction = {}, gone = {} }, Book)
end

--- Replaces the deals of one item key with the auctions of a fresh item search.
--- @param cand table a candidate from Deals.Candidates
--- @param rows table item search rows { auctionID, unitPrice, quantity, isOwn, itemLevel }
--- @param valueOf function(classID, quality, ilvl) -> value (copper) or nil
function Book:Update(cand, rows, valueOf, now)
  for id, d in pairs(self.byAuction) do
    if d.itemID == cand.itemID and d.ilvl == cand.ilvl then self.byAuction[id] = nil end
  end
  for _, r in ipairs(rows or {}) do
    local ilvl = (r.itemLevel and r.itemLevel > 0) and r.itemLevel or cand.ilvl
    local value = valueOf(cand.classID, cand.quality, ilvl)
    if not r.isOwn and r.auctionID and not self.gone[r.auctionID] and (r.quantity or 1) == 1
      and type(r.unitPrice) == "number" and value and r.unitPrice <= cand.cap then
      self.byAuction[r.auctionID] = { auctionID = r.auctionID, itemID = cand.itemID, ilvl = ilvl,
        quality = cand.quality, classID = cand.classID, price = r.unitPrice, cap = cand.cap, value = value,
        profit = value - r.unitPrice, at = now }
    end
  end
end

--- Fresh deals, most profitable first.
function Book:List(now)
  local out = {}
  for id, d in pairs(self.byAuction) do
    if now - d.at <= Deals.DEAL_LIFE then
      out[#out + 1] = d
    else
      self.byAuction[id] = nil
    end
  end
  table.sort(out, function(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    return a.auctionID < b.auctionID
  end)
  return out
end

function Book:Top(now)
  return self:List(now)[1]
end

--- A deal was clicked (bought or failed): never offer that auction again.
function Book:Remove(auctionID)
  self.byAuction[auctionID] = nil
  self.gone[auctionID] = true
end

function Book:Clear()
  self.byAuction = {}
end
