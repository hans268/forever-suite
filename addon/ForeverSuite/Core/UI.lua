-- UI kit: style tokens and a few widgets. No layout engine: callers place widgets with SetPoint.
-- Secure frames are never created or changed in combat: those calls wait for PLAYER_REGEN_ENABLED.
local _, ns = ...
local FS = ns.FS

FS.UI = {}
local UI = FS.UI

UI.tokens = {
  font = { title = "GameFontNormal", text = "GameFontHighlightSmall", muted = "GameFontDisableSmall" },
  color = { good = { 0.3, 0.9, 0.3 }, warn = { 1, 0.8, 0.2 }, bad = { 1, 0.3, 0.3 }, muted = { 0.6, 0.6, 0.6 },
    text = { 1, 1, 1 } },
  pad = 8, gap = 4, rowHeight = 16, buttonHeight = 24,
}
local T = UI.tokens

-- "12g 03s 04c", leading zero units left out; "-" in front of a loss. Plain text, no textures.
function UI:FormatMoney(copper)
  if type(copper) ~= "number" then
    return "?"
  end
  local sign = copper < 0 and "-" or ""
  copper = math.floor(math.abs(copper) + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  if g > 0 then
    return ("%s%dg %02ds %02dc"):format(sign, g, s, c)
  elseif s > 0 then
    return ("%s%ds %02dc"):format(sign, s, c)
  end
  return ("%s%dc"):format(sign, c)
end

local function positions()
  return ns.db and ns.db.ui.positions
end

-- A movable panel whose position is saved per name in ForeverSuite_DB.ui.positions.
-- opts = { parent, width, height, title, point = { "CENTER", 0, 0 }, movable = true }
function UI:Panel(name, opts)
  assert(type(name) == "string", "UI:Panel(name, opts)")
  opts = opts or {}
  local f = CreateFrame("Frame", name, opts.parent or UIParent, "BackdropTemplate")
  f:SetSize(opts.width or 280, opts.height or 160)
  local saved = positions() and positions()[name]
  f:ClearAllPoints()
  if saved then
    f:SetPoint(saved[1], UIParent, saved[2], saved[3], saved[4])
  else
    local p = opts.point or { "CENTER", 0, 0 }
    f:SetPoint(p[1], p[2] or 0, p[3] or 0)
  end
  if opts.movable ~= false then
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(panel) panel:StartMoving() end)
    f:SetScript("OnDragStop", function(panel)
      panel:StopMovingOrSizing()
      local point, _, relPoint, x, y = panel:GetPoint(1)
      if positions() and point then
        positions()[name] = { point, relPoint, x, y }
      end
    end)
  end
  if opts.title then
    f.title = UI:Text(f, opts.title, "title")
    f.title:SetPoint("TOPLEFT", T.pad, -T.pad)
  end
  return f
end

-- A font string in one of the token fonts: "title", "text" or "muted".
function UI:Text(parent, text, font)
  local fs = parent:CreateFontString(nil, "OVERLAY", T.font[font or "text"] or T.font.text)
  fs:SetJustifyH("LEFT")
  if text then
    fs:SetText(text)
  end
  return fs
end

-- A plain button. onClick(button) runs in xpcall, so an error is reported and the next click still works.
-- Buying never goes through here: purchases use FS.AH:CreateBuyButton only.
function UI:Button(parent, text, onClick, opts)
  opts = opts or {}
  local b = CreateFrame("Button", opts.name, parent, "UIPanelButtonTemplate")
  b:SetSize(opts.width or 120, T.buttonHeight)
  b:SetText(text or "")
  b:SetScript("OnClick", function(button)
    xpcall(function() onClick(button) end, geterrorhandler())
  end)
  return b
end

-- A text line with a colour per level: "good", "warn", "bad", "muted" or "text".
function UI:StatusLine(parent)
  local fs = UI:Text(parent, nil, "text")
  function fs:Set(text, level)
    local c = T.color[level or "text"] or T.color.text
    self:SetTextColor(c[1], c[2], c[3])
    self:SetText(text or "")
  end
  return fs
end

function UI:MoneyText(parent)
  local fs = UI:Text(parent, nil, "text")
  function fs:SetMoney(copper)
    self:SetText(UI:FormatMoney(copper))
  end
  return fs
end

-- A scroll list with a fixed number of reused rows. render(row, item, index) fills a row (a Button);
-- opts = { rows = 8, width = 260, rowHeight = T.rowHeight, render = fn }.
function UI:List(parent, opts)
  assert(type(opts) == "table" and type(opts.render) == "function", "UI:List(parent, {render = fn})")
  local f = CreateFrame("Frame", nil, parent)
  local n, h = opts.rows or 8, opts.rowHeight or T.rowHeight
  f:SetSize(opts.width or 260, n * h)
  f.items, f.offset, f.rows = {}, 0, {}
  for i = 1, n do
    local row = CreateFrame("Button", nil, f)
    row:SetSize(opts.width or 260, h)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * h)
    row.text = UI:Text(row, nil, "text")
    row.text:SetPoint("LEFT", 2, 0)
    f.rows[i] = row
  end
  function f:Refresh()
    for i, row in ipairs(self.rows) do
      local index = self.offset + i
      local item = self.items[index]
      if item ~= nil then
        row:Show()
        opts.render(row, item, index)
      else
        row:Hide()
      end
    end
  end
  function f:SetItems(items)
    self.items = items or {}
    self:Scroll(0)
  end
  -- delta > 0 scrolls down. The offset stays within the list.
  function f:Scroll(delta)
    local maxOffset = math.max(0, #self.items - n)
    self.offset = math.min(maxOffset, math.max(0, self.offset + (delta or 0)))
    self:Refresh()
  end
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(list, delta) list:Scroll(-delta) end)
  return f
end

-- A secure button. In combat nothing is created: onReady(button) runs once combat ends.
-- template defaults to "SecureActionButtonTemplate,UIPanelButtonTemplate".
function UI:SecureButton(name, parent, attributes, onReady, template)
  FS.Combat:Defer(function()
    local b = CreateFrame("Button", name, parent or UIParent, template or "SecureActionButtonTemplate,UIPanelButtonTemplate")
    for k, v in pairs(attributes or {}) do
      b:SetAttribute(k, v)
    end
    if onReady then
      onReady(b)
    end
  end)
end

-- Sets a secure button's attributes now, or after combat. Only the latest set per button is applied.
local pendingAttrs = {}
function UI:SetSecureAttributes(button, attributes)
  if not InCombatLockdown() then
    pendingAttrs[button] = nil
    for k, v in pairs(attributes) do
      button:SetAttribute(k, v)
    end
    return true
  end
  local first = pendingAttrs[button] == nil
  pendingAttrs[button] = attributes
  if first then
    FS.Combat:Defer(function()
      local latest = pendingAttrs[button]
      if latest then
        UI:SetSecureAttributes(button, latest)
      end
    end)
  end
  return false
end
