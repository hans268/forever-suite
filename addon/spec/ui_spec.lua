local H = dofile("addon/spec/helper.lua")

-- A frame stand-in with the methods the UI kit uses; the core's own frames are made before it is installed.
local function uiFrames(client)
  local made = {}
  local function widget(kind, name, parent, template)
    local f = { kind = kind, name = name, parent = parent, template = template, scripts = {}, attrs = {},
      points = {}, shown = true, events = {} }
    function f:SetSize(w, h) self.w, self.h = w, h end
    function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function f:ClearAllPoints() self.points = {} end
    function f:GetPoint() local p = self.moved or self.points[1]; return p[1], UIParent, p[3], p[4], p[5] end
    function f:SetText(t) self.text = t end
    function f:GetText() return self.text end
    function f:SetTextColor(r, g, b) self.color = { r, g, b } end
    function f:SetJustifyH() end
    function f:SetScript(k, fn) self.scripts[k] = fn end
    function f:SetAttribute(k, v) self.attrs[k] = v end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    for _, m in ipairs({ "SetMovable", "EnableMouse", "SetClampedToScreen", "RegisterForDrag", "StartMoving",
      "StopMovingOrSizing", "EnableMouseWheel", "RegisterEvent", "UnregisterEvent" }) do
      f[m] = function() end
    end
    function f:CreateFontString() return widget("FontString", nil, self) end
    made[#made + 1] = f
    return f
  end
  _G.CreateFrame = function(kind, name, parent, template) return widget(kind, name, parent, template) end
  client.made = made
end

local function setup(savedDB)
  local ns, client = H.loadCore({ savedDB = savedDB })
  H.login(client)
  uiFrames(client)
  return ns, client
end

describe("FS.UI", function()
  it("formats money without textures", function()
    setup()
    local UI = ForeverSuite.UI
    assert.equal("12g 03s 04c", UI:FormatMoney(120304))
    assert.equal("5s 00c", UI:FormatMoney(500))
    assert.equal("7c", UI:FormatMoney(7))
    assert.equal("-1g 00s 00c", UI:FormatMoney(-10000))
    assert.equal("?", UI:FormatMoney(nil))
  end)

  it("saves a panel's position when dragged and restores it next time", function()
    local ns = setup()
    local p = ForeverSuite.UI:Panel("FS_Test", { title = "Test", point = { "TOP", 0, -100 } })
    assert.same({ "TOP", 0, -100 }, p.points[1])
    assert.equal("Test", p.title.text)
    p.moved = { "LEFT", nil, "LEFT", 40, 12 }
    p.scripts.OnDragStop(p)
    assert.same({ "LEFT", "LEFT", 40, 12 }, ns.db.ui.positions.FS_Test)
    local again = ForeverSuite.UI:Panel("FS_Test", {})
    assert.same({ "LEFT", UIParent, "LEFT", 40, 12 }, again.points[1])
  end)

  it("colours status lines and shows money", function()
    setup()
    local s = ForeverSuite.UI:StatusLine({ CreateFontString = function() return CreateFrame("FontString") end })
    s:Set("No Salvager", "warn")
    assert.equal("No Salvager", s.text)
    assert.same(ForeverSuite.UI.tokens.color.warn, s.color)
    local m = ForeverSuite.UI:MoneyText({ CreateFontString = function() return CreateFrame("FontString") end })
    m:SetMoney(10203)
    assert.equal("1g 02s 03c", m.text)
  end)

  it("lists items in reused rows and keeps the scroll inside the list", function()
    setup()
    local list = ForeverSuite.UI:List(CreateFrame("Frame"), { rows = 3, render = function(row, item) row.text:SetText(item) end })
    list:SetItems({ "a", "b", "c", "d", "e" })
    assert.same({ "a", "b", "c" }, { list.rows[1].text.text, list.rows[2].text.text, list.rows[3].text.text })
    list.scripts.OnMouseWheel(list, -1) -- wheel down
    assert.equal("b", list.rows[1].text.text)
    list:Scroll(10)
    assert.equal(2, list.offset)
    list:Scroll(-10)
    assert.equal(0, list.offset)
    list:SetItems({ "x" })
    assert.is_true(list.rows[1].shown)
    assert.is_false(list.rows[2].shown)
  end)

  it("runs a button's handler on click", function()
    setup()
    local clicks = 0
    local b = ForeverSuite.UI:Button(CreateFrame("Frame"), "Go", function() clicks = clicks + 1 end)
    b.scripts.OnClick(b)
    assert.equal(1, clicks)
    assert.equal("UIPanelButtonTemplate", b.template)
  end)

  it("creates secure buttons and sets their attributes only out of combat", function()
    local _, client = setup()
    client.inCombat = true
    local made
    ForeverSuite.UI:SecureButton("FS_Secure", nil, { type = "macro" }, function(b) made = b end)
    assert.is_nil(made)
    client.inCombat = false
    client.fire("PLAYER_REGEN_ENABLED")
    assert.equal("macro", made.attrs.type)
    assert.equal("SecureActionButtonTemplate,UIPanelButtonTemplate", made.template)

    client.inCombat = true
    assert.is_false(ForeverSuite.UI:SetSecureAttributes(made, { macrotext = "/cast A" }))
    ForeverSuite.UI:SetSecureAttributes(made, { macrotext = "/cast B" })
    assert.is_nil(made.attrs.macrotext)
    client.inCombat = false
    client.fire("PLAYER_REGEN_ENABLED")
    assert.equal("/cast B", made.attrs.macrotext)
  end)
end)
