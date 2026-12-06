-- Mailbox: "Open AH mail" takes the items of every won auction, one take at a time, and stops when the bags are
-- full or nothing is left. Like Postal's Open All: taking mail is not a protected action, and nothing is bought.
local _, ns = ...

local Mail = {}
ns.Mail = Mail

Mail.TAKE_EVERY = 0.4   -- s between takes: the server answers each with MAIL_INBOX_UPDATE
Mail.MAX_ATTACH = 16    -- ATTACHMENTS_MAX_RECEIVE on Retail
Mail.MAX_STUCK = 3      -- steps that find the last take's item still there before giving up

local FS, button, ticker
local taken, stuck = 0, 0
local last -- { i, a } of the last take, until MAIL_INBOX_UPDATE shows it gone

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
  ticker, last = nil, nil
  if why then FS.Log:Print(("Open AH mail: took %d item(s), %s."):format(taken, why)) end
  if button then button:SetText("Open AH mail") end
end

local function step()
  if freeSlots() == 0 then return Mail.Stop("bags are full") end
  local i, a = Mail.NextWon()
  if not i then return Mail.Stop("no won auctions left") end
  -- A take that fails (unique item, server error) leaves the same attachment first in line: do not loop on it.
  if last and last.i == i and last.a == a then
    stuck = stuck + 1
    if stuck >= Mail.MAX_STUCK then return Mail.Stop("an item could not be taken, take it by hand") end
    return
  end
  stuck = 0
  last = { i = i, a = a }
  TakeInboxItem(i, a)
  if button then button:SetText(("Taking... %d"):format(taken)) end
end

function Mail.Start()
  if ticker then return Mail.Stop("stopped") end
  taken, stuck, last = 0, 0, nil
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
  -- Count a take only when the inbox shows its item gone.
  FS.Bus:On("MAIL_INBOX_UPDATE", "Disenchant:mail", function()
    if ticker and last and not GetInboxItem(last.i, last.a) then
      taken, last = taken + 1, nil
    end
  end)
  FS.Bus:On("UI_ERROR_MESSAGE", "Disenchant:mail", function(_, _, message)
    if ticker and last then Mail.Stop(("the game said \"%s\""):format(tostring(message))) end
  end)
  if MailFrame and MailFrame:IsShown() then create() end -- the module may load on MAIL_SHOW itself
end
