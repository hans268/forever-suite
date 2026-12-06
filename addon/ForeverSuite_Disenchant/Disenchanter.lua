-- The disenchant button: one big secure button that casts Disenchant on the next green in your bags.
-- Safe to spam: while a cast runs, the loot window is open, in combat, without the Arcane Salvager buff (setting),
-- with no gear left or full bags, it aims at nothing, so a click does nothing, and its text says why.
-- Each disenchant is one real click or key press: the button never casts on its own.
-- Ported in idea from Salvager's DisenchantWindow (MIT, (c) 2026 rojo): type "spell" with target-bag/target-slot.
local _, ns = ...
local Data = ns.Data

local DE = {}
ns.Disenchanter = DE

DE.DEFAULTS = {
  deRequireSalvager = true, -- grey the button out without the Arcane Salvager buff (LO's toggle)
  deBlues = false,          -- also disenchant blues
  deOnlyBought = false,     -- only items bought in the current sniping session
  deIgnore = {},            -- [itemID] = true: never disenchant
}
DE.LOOT_WINDOW = 15         -- s from the cast to the loot that is its result
DE.CLICK_WINDOW = 1         -- s from a button click to its UNIT_SPELLCAST_SENT

local FS, button
local state = { casting = false, loot = false }
local pending                -- the disenchant in progress: { t, itemID, salvager }

local function setting(key) return FS.Settings:Get("Disenchant", key) end

--- Remaining seconds of the Arcane Salvager buff, or nil when it is not on. In combat, aura data may be secret
--- (Midnight rules on Forever): then the last known answer stands.
local lastBuff
function DE.SalvagerLeft()
  local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, Data.SALVAGER_AURA)
  if not ok then return lastBuff and lastBuff.left end
  if not aura then
    lastBuff = nil
    return nil
  end
  local exp = tonumber(aura.expirationTime)
  local left = (exp and exp > 0) and math.max(0, exp - GetTime()) or math.huge
  lastBuff = { left = left }
  return left
end

local function boughtThisSession()
  local s = FS.AH:Session()
  local ids = {}
  for _, p in ipairs(ns.log and ns.log.purchases or {}) do
    if s.id and p.sessionId == s.id then ids[p.itemID] = true end
  end
  return ids
end

--- Gear in the bags that may be disenchanted, in bag order: { {bag, slot, itemID}, ... }.
function DE.Pieces()
  local out = {}
  local only = setting("deOnlyBought") and boughtThisSession() or nil
  local ignore = setting("deIgnore") or {}
  for bag = 0, 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      local id = info and info.itemID
      if id and not info.isBound and not ignore[id] and (not only or only[id]) then
        local i = ns.Sniper.InfoOf(id)
        local okQuality = i and (i.quality == 2 or (i.quality == 3 and setting("deBlues")))
        if okQuality and (i.classID == Data.CLASS_ARMOR or i.classID == Data.CLASS_WEAPON) then
          out[#out + 1] = { bag = bag, slot = slot, itemID = id }
        end
      end
    end
  end
  return out
end

local function freeSlots()
  local free = 0
  for bag = 0, 4 do free = free + (C_Container.GetContainerNumFreeSlots(bag) or 0) end
  return free
end

--- Why the button does nothing now, or nil when it will disenchant `pieces[1]`.
function DE.Reason(pieces)
  if InCombatLockdown() then return "In combat" end
  if state.casting then return "Disenchanting..." end
  if state.loot then return "Take the loot first" end
  if #pieces == 0 then return "No gear left to disenchant" end
  if freeSlots() == 0 then return "Bags full" end
  if setting("deRequireSalvager") and not DE.SalvagerLeft() then return "No Arcane Salvager buff" end
  return nil
end

local function aim(piece)
  if not button or InCombatLockdown() then return end
  button:SetAttribute("type", piece and "spell" or nil)
  button:SetAttribute("spell", piece and Data.DISENCHANT_SPELL or nil)
  button:SetAttribute("target-bag", piece and piece.bag or nil)
  button:SetAttribute("target-slot", piece and piece.slot or nil)
  button.piece = piece
end

function DE.Update()
  if not button then return end
  local pieces = DE.Pieces()
  local reason = DE.Reason(pieces)
  if not InCombatLockdown() then
    aim(not reason and pieces[1] or nil)
    button:SetEnabled(reason == nil)
  end
  local left = DE.SalvagerLeft()
  local buff = left and (left == math.huge and "Salvager on" or ("Salvager %d:%02d"):format(left / 60, left % 60))
    or "no Salvager"
  button:SetText(reason and ("%s\n%s"):format(reason, buff) or ("Disenchant (%d left)\n%s"):format(#pieces, buff))
  return pieces, reason
end

function DE.Button() return button end

local function create()
  button = CreateFrame("Button", "ForeverDE_Disenchant", UIParent, "SecureActionButtonTemplate,UIPanelButtonTemplate")
  button:SetSize(220, 64)
  button:SetPoint("CENTER", 0, -180)
  button:SetMovable(true)
  button:RegisterForDrag("LeftButton")
  button:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self:StartMoving() end end)
  button:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  button:RegisterForClicks("AnyUp", "AnyDown")
  button:SetAttribute("useOnKeyDown", false)
  -- The slot must still hold the piece it aims at: bags can change between two updates.
  button:SetScript("PreClick", function(self)
    self.clickedAt = GetTime()
    local p = self.piece
    if p and not InCombatLockdown() then
      local info = C_Container.GetContainerItemInfo(p.bag, p.slot)
      if not info or info.itemID ~= p.itemID then DE.Update() end
    end
  end)
end

------------------------------------------------------------------ results for the log (Sage learns the bonus)

-- UNIT_SPELLCAST_SENT is (unit, target, castGUID, spellID); the others are (unit, castGUID, spellID).
local function onSpell(event, unit, ...)
  if unit ~= "player" then return end
  local id = select(event == "UNIT_SPELLCAST_SENT" and 3 or 2, ...)
  if id ~= Data.DISENCHANT_SPELL then return end
  if event == "UNIT_SPELLCAST_SENT" then
    state.casting = true
    -- Only a cast from this button has a known source: a spellbook or macro cast does not go through PreClick.
    local p = button and button.clickedAt and GetTime() - button.clickedAt < DE.CLICK_WINDOW and button.piece
    if button then button.clickedAt = nil end
    local info = p and ns.Sniper.InfoOf(p.itemID) or {}
    pending = p and { t = GetTime(), itemID = p.itemID, salvager = DE.SalvagerLeft() ~= nil,
      ilvl = info.ilvl, quality = info.quality, classID = info.classID } or nil
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    state.casting = false
  else -- failed or interrupted
    state.casting = false
    pending = nil
  end
  DE.Update()
end

local function onLoot()
  state.loot = true
  local p = pending
  pending = nil
  local log = ns.log
  if p and GetTime() - p.t < DE.LOOT_WINDOW and log and not FS.Store:IsReadOnly("ForeverDE_Log") then
    -- One deId per cast: rows of one disenchant group together, even two mats from one cast in the same second.
    local last = log.deResults[#log.deResults]
    local deId = (last and last.deId or 0) + 1
    for i = 1, GetNumLootItems() do
      local link = GetLootSlotLink(i)
      local id = link and tonumber(link:match("item:(%d+)"))
      local _, _, qty = GetLootSlotInfo(i)
      if id and Data.MATERIAL_BY_ID[id] and (qty or 0) > 0 then
        log.deResults[#log.deResults + 1] = { deId = deId, sessionId = FS.AH:Session().id, ts = time(),
          srcItemID = p.itemID, ilvl = p.ilvl, quality = p.quality, classID = p.classID,
          matItemID = id, qty = qty, salvager = p.salvager }
      end
    end
  end
  DE.Update()
end

function DE.Init(fs)
  FS = fs
  create()
  local owner = "Disenchant:de"
  for _, e in ipairs({ "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED",
    "UNIT_SPELLCAST_INTERRUPTED" }) do
    FS.Bus:On(e, owner, onSpell)
  end
  FS.Bus:On("LOOT_READY", owner, onLoot)
  FS.Bus:On("LOOT_CLOSED", owner, function() state.loot = false; DE.Update() end)
  FS.Bus:On("BAG_UPDATE_DELAYED", owner, DE.Update)
  FS.Bus:On("PLAYER_REGEN_ENABLED", owner, DE.Update)
  FS.Bus:On("UNIT_AURA", owner, function(_, unit) if unit == "player" then DE.Update() end end)
  C_Timer.NewTicker(1, function() if not state.casting then DE.Update() end end) -- the buff countdown
  DE.Update()
end
