-- Cross-character store: ForeverSuite_DB.chars[charKey][module], key = name + faction (see ns.CharKey).
-- The core keeps a snapshot of each character under the reserved module name "core".
local _, ns = ...
local FS = ns.FS
local Util = ns.Util

FS.Chars = {}
local SNAPSHOT = "core"
local PLAYED_WAIT = 10 -- s to wait for TIME_PLAYED_MSG before giving the chat line back

local function chars()
  return ns.db and ns.db.chars
end

function FS.Chars:Key()
  return ns.CharKey()
end

-- A module's table for a character (default: this one). The current character's table is created
-- on first use, so a module can write into it; another character's is nil if it has none.
function FS.Chars:Get(module, key)
  assert(type(module) == "string" and module ~= SNAPSHOT, "Chars:Get(module, key?)")
  local all, own = chars(), ns.CharKey()
  key = key or own
  if not (all and key) then
    return nil
  end
  local entry = all[key]
  if not entry then
    if key ~= own then
      return nil
    end
    entry = {}
    all[key] = entry
  end
  if entry[module] == nil and key == own then
    entry[module] = {}
  end
  return entry[module]
end

-- Replaces a module's table for the current character only: alts are read-only from here.
function FS.Chars:Set(module, tbl)
  assert(type(module) == "string" and module ~= SNAPSHOT and type(tbl) == "table", "Chars:Set(module, table)")
  local all, own = chars(), ns.CharKey()
  if not (all and own) then
    return false
  end
  all[own] = all[own] or {}
  all[own][module] = tbl
  return true
end

-- Character keys that have a snapshot, sorted.
function FS.Chars:List()
  local keys = {}
  for key, entry in pairs(chars() or {}) do
    if type(entry) == "table" and entry[SNAPSHOT] then
      keys[#keys + 1] = key
    end
  end
  table.sort(keys)
  return keys
end

-- A copy of a character's snapshot: level, class, xp, xpMax, money, played, playedAt, lastSeen.
function FS.Chars:Snapshot(key)
  local all = chars()
  local entry = all and all[key or ns.CharKey()]
  return entry and entry[SNAPSHOT] and Util.DeepCopy(entry[SNAPSHOT]) or nil
end

local function snapshot()
  local all, own = chars(), ns.CharKey()
  if not (all and own) then
    return nil
  end
  all[own] = all[own] or {}
  all[own][SNAPSHOT] = all[own][SNAPSHOT] or {}
  return all[own][SNAPSHOT]
end

local function refresh()
  local s = snapshot()
  if not s then
    return
  end
  local _, classFile = UnitClass("player")
  s.level = UnitLevel("player")
  s.class = classFile
  s.xp, s.xpMax = UnitXP("player"), UnitXPMax("player")
  s.money = GetMoney()
  s.lastSeen = time()
end
ns.Chars = { Refresh = refresh }

-- Played time: RequestTimePlayed prints two chat lines. The chat frames' TIME_PLAYED_MSG is switched
-- off only for our own request and switched back on when the answer arrives or after PLAYED_WAIT.
-- [Unknown] whether 1.60.1 chat frames handle TIME_PLAYED_MSG this way: on the in-game probe list.
local muted
local function unmute()
  for _, frame in ipairs(muted or {}) do
    frame:RegisterEvent("TIME_PLAYED_MSG")
  end
  muted = nil
end

local function requestPlayed()
  if muted or type(RequestTimePlayed) ~= "function" then
    return
  end
  muted = {}
  for i = 1, (NUM_CHAT_WINDOWS or 0) do
    local frame = _G["ChatFrame" .. i]
    if frame and frame.IsEventRegistered and frame:IsEventRegistered("TIME_PLAYED_MSG") then
      frame:UnregisterEvent("TIME_PLAYED_MSG")
      muted[#muted + 1] = frame
    end
  end
  RequestTimePlayed()
  C_Timer.After(PLAYED_WAIT, unmute)
end

FS.Bus:On("TIME_PLAYED_MSG", "core:chars", function(_, total)
  local s = snapshot()
  if s and type(total) == "number" then
    s.played, s.playedAt = total, time()
  end
  -- Give the line back one frame later, after every chat frame has skipped this answer.
  if muted then
    C_Timer.After(0, unmute)
  end
end)

FS.Bus:On("PLAYER_LOGIN", "core:chars", function()
  refresh()
  requestPlayed()
end)
FS.Bus:On("PLAYER_LEVEL_UP", "core:chars", function() refresh() end)
FS.Bus:On("PLAYER_LOGOUT", "core:chars", function() refresh() end)

ns.AddSelftest(function()
  return { ("characters with a snapshot: %d"):format(#FS.Chars:List()) }
end)
