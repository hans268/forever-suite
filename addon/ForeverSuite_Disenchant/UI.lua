-- The sniper panel beside the auction house: session caps, the top deal and the Buy Top button.
-- Key binding: make a macro "/click ForeverDE_BuyTop" and bind it. Every press is one purchase at most.
local _, ns = ...

local UI = {}
ns.UI = UI
UI.CONFIRM_WINDOW = 3

local FS, frame, sessionText, dealText, priceText

local function money(c) return ns.Money(c) end

local function itemName(itemID)
  local name = GetItemInfo(itemID)
  return name or ("item " .. itemID)
end

function UI.SessionLine()
  local s = FS.AH:Session()
  if not s.id then return "No sniping session. Press Start session (caps reset only then)." end
  return ("Session %d: spent %s of %s, items %d of %d%s"):format(s.id, money(s.spentCopper or 0),
    money(s.maxCopper or 0), s.items or 0, s.maxItems or 0,
    (s.pendingItems or 0) > 0 and (", %d on the way"):format(s.pendingItems) or "")
end

function UI.DealLine()
  local d = ns.Sniper.Book():Top(GetTime())
  if not d then return "No deal under the caps right now." end
  local n = #ns.Sniper.Book():List(GetTime())
  return ("Top deal: %s (ilvl %d) for %s, worth %s, profit %s. %d deal(s)."):format(itemName(d.itemID), d.ilvl,
    money(d.price), money(d.value), money(d.profit), n)
end

function UI.PriceLine()
  local oldest, count = 0, 0
  local now = GetTime()
  for _, e in pairs(ns.Live.Entries()) do
    count = count + 1
    oldest = math.max(oldest, now - e.at)
  end
  if count == 0 then return "Waiting for live material prices..." end
  local salvager = FS.Settings:Get("Disenchant", "salvager") and "with Arcane Salvager" or "no Salvager"
  return ("Live prices for %d materials, oldest %ds. Caps %s."):format(count, math.floor(oldest), salvager)
end

function UI.Refresh()
  if not frame then return end
  sessionText:SetText(UI.SessionLine())
  dealText:SetText(UI.DealLine())
  priceText:SetText(UI.PriceLine())
end

local function text(parent, y)
  local t = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  t:SetPoint("TOPLEFT", 10, y)
  t:SetWidth(260)
  t:SetJustifyH("LEFT")
  return t
end

function UI.Create()
  if frame then return frame end
  local parent = AuctionHouseFrame or UIParent
  frame = CreateFrame("Frame", "ForeverDE_SniperPanel", parent, "BackdropTemplate")
  frame:SetSize(280, 170)
  frame:SetPoint("TOPLEFT", parent, "TOPRIGHT", 4, 0)
  local title = text(frame, -8)
  title:SetText("Forever Suite: Disenchant sniper")
  sessionText, dealText, priceText = text(frame, -28), text(frame, -58), text(frame, -98)

  local start = CreateFrame("Button", "ForeverDE_StartSession", frame, "UIPanelButtonTemplate")
  start:SetSize(120, 24)
  start:SetPoint("BOTTOMLEFT", 10, 10)
  start:SetText("Start session")
  -- Start resets the caps, and it sits next to Buy: with spending in the running session, a second click within
  -- CONFIRM_WINDOW seconds is needed (Warden, #14).
  local armedAt
  start:SetScript("OnClick", function(self)
    local s = FS.AH:Session()
    local busy = s.id and ((s.spentCopper or 0) > 0 or (s.items or 0) > 0 or (s.pendingItems or 0) > 0)
    if busy and not (armedAt and GetTime() - armedAt <= UI.CONFIRM_WINDOW) then
      armedAt = GetTime()
      self:SetText("Click again: reset")
      FS.Log:Print("A session is running with purchases. Click Start session again within 3 s to reset the caps.")
      return
    end
    armedAt = nil
    self:SetText("Start session")
    ns.Sniper.StartSession()
  end)

  local buy = ns.Sniper.CreateBuyButton(frame)
  buy:SetSize(130, 24)
  buy:SetPoint("BOTTOMRIGHT", -10, 10)
  buy:SetText("Buy top deal")

  ns.Sniper.OnChange(UI.Refresh)
  FS.Bus:On("FS_DE_PRICES", "Disenchant:ui", UI.Refresh)
  UI.Refresh()
  return frame
end

function UI.Init(fs)
  FS = fs
end
