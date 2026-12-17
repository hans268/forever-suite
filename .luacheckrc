-- Lua 5.1 like the WoW client. WoW globals are declared, not ignored,
-- so a typo in an API name fails the lint.
std = "lua51"
max_line_length = 140
self = false -- methods on API tables take self by convention even when unused
exclude_files = { "addon/libs/**" }
files["addon/spec/**"] = { std = "+busted" }

read_globals = {
  -- Core
  "CreateFrame", "C_Timer", "debugprofilestop", "GetTime", "time", "date", "hooksecurefunc",
  "UIParent", "GameTooltip", "DEFAULT_CHAT_FRAME",
  "geterrorhandler", "GetMoney", "InCombatLockdown", "UnitName", "UnitFactionGroup", "C_UnitAuras",
  "GetItemInfo", "GetCoinTextureString", "C_Item", "GetItemInfoInstant", "Item",
  "UnitLevel", "UnitClass", "UnitXP", "UnitXPMax", "RequestTimePlayed", "NUM_CHAT_WINDOWS",
  -- Auction house (Retail API, Forever)
  "C_AuctionHouse", "Enum", "AuctionHouseFrame",
  -- Optional integrations
  "TSM_API",
  "C_AddOns",
  -- Belongs to the game: the core may only write its own field.
  SlashCmdList = { fields = { FOREVERSUITE = { read_only = false } }, other_fields = true },
}
-- SavedVariables / Data.lua tables the addon owns
-- Only the core may create globals; modules reach it through ForeverSuite.
globals = { "ForeverSuite", "ForeverSuite_DB", "SLASH_FOREVERSUITE1", "SLASH_FOREVERSUITE2" }


-- Modules must not add globals beyond their own SavedVariables.
files["addon/ForeverSuite_Disenchant/**"] = {
  globals = { "ForeverDE_Log" },              -- SavedVariables owned by the Disenchant module
  read_globals = { "ForeverSuite", "ForeverDE_Data", -- ForeverDE_Data comes from the generated, git-ignored ForeverSuite_Data addon
    -- Disenchant button and mailbox (Retail API on Forever)
    "C_Container", "IsShiftKeyDown", "GetNumLootItems", "GetLootSlotLink", "GetLootSlotInfo",
    "GetInboxNumItems", "GetInboxHeaderInfo", "GetInboxInvoiceInfo", "GetInboxItem", "TakeInboxItem", "MailFrame",
  },
}
