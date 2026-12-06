-- Mailbox: "Open AH mail" takes the items of every won auction, one take at a time, and stops when the bags are
-- full or nothing is left. Like Postal's Open All: taking mail is not a protected action, and nothing is bought.
local _, ns = ...

local Mail = {}
ns.Mail = Mail

Mail.TAKE_EVERY = 0.4   -- s between takes: the server answers each with MAIL_INBOX_UPDATE
Mail.MAX_ATTACH = 16    -- ATTACHMENTS_MAX_RECEIVE on Retail

local FS, button, ticker
local taken = 0

--- The next won-auction mail with an item still attached: index, attachment slot. nil when none.
function Mail.NextWon()
  for i = 1, GetInboxNumItems() do
    local invoiceType = GetInboxInvoiceInfo(i)
    local hasItem = select(8, GetInboxHeaderInfo(i))
    if invoiceType == "buyer" and hasItem then
      for a = 1, Mail.MAX_ATTACH do
        if GetInboxItem(i, a) then return i, a end
      end
    end
  end
end

local function freeSlots()
  local free = 0
  for bag = 0, 4 do free = free + (C_Container.GetContainerNumFreeSlots(bag) or 0) end
  return free
end

function Mail.Stop(why)
  if ticker then ticker:Cancel() end
  ticker = nil
  if why then FS.Log:Print(("Open AH mail: took %d item(s), %s."):format(taken, why)) end
  if button then button:SetText("Open AH mail") end
end

local function step()
  if freeSlots() == 0 then return Mail.Stop("bags are full") end
  local i, a = Mail.NextWon()
  if not i then return Mail.Stop("no won auctions left") end
  TakeInboxItem(i, a)
  taken = taken + 1
  if button then button:SetText(("Taking... %d"):format(taken)) end
end

function Mail.Start()
  if ticker then return Mail.Stop("stopped") end
  taken = 0
  ticker = C_Timer.NewTicker(Mail.TAKE_EVERY, step)
  step()
end

local function create()
  if button then return end
  button = CreateFrame("Button", "ForeverDE_OpenMail", MailFrame or UIParent, "UIPanelButtonTemplate")
  button:SetSize(130, 24)
  button:SetPoint("TOPRIGHT", MailFrame or UIParent, "BOTTOMRIGHT", 0, -2)
  button:SetText("Open AH mail")
  button:SetScript("OnClick", Mail.Start)
end

function Mail.Init(fs)
  FS = fs
  FS.Bus:On("MAIL_SHOW", "Disenchant:mail", create)
  FS.Bus:On("MAIL_CLOSED", "Disenchant:mail", function() Mail.Stop() end)
  if MailFrame and MailFrame:IsShown() then create() end -- the module may load on MAIL_SHOW itself
end
