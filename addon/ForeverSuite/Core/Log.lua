-- Chat output plus a 200-line diagnostics ring in ForeverSuite_DB.diag (read by /fs selftest and Ledger's app).
local _, ns = ...
local FS = ns.FS

local Log = {}
ns.Log = Log
FS.Log = {}

local PREFIX = "|cff33ccffForever Suite|r: "
local RING = 200
local early = {} -- lines logged before the saved data is ready

local function record(level, msg)
  local line = ("%s %s %s"):format(date("%Y-%m-%d %H:%M:%S"), level, msg)
  local db = ns.db
  if not db then
    early[#early + 1] = line
    return
  end
  local diag = db.diag
  diag.lines[diag.next] = line
  diag.next = diag.next % RING + 1
end

function Log.FlushEarly()
  local lines = early
  early = {}
  for _, line in ipairs(lines) do
    local diag = ns.db.diag
    diag.lines[diag.next] = line
    diag.next = diag.next % RING + 1
  end
end

local function chat(msg)
  DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

function Log.Print(msg)
  record("INFO", msg)
  chat(msg)
end

function Log.Warn(msg)
  record("WARN", msg)
  chat("|cffff6060" .. msg .. "|r")
end

function Log.Debug(msg)
  record("DEBUG", msg)
  if ns.db and ns.db.debug then
    chat("|cff999999" .. msg .. "|r")
  end
end

-- Newest last.
function Log.Lines()
  local out, diag = {}, ns.db and ns.db.diag
  if not diag then
    return out
  end
  for i = 0, RING - 1 do
    local line = diag.lines[(diag.next - 1 + i) % RING + 1]
    if line then
      out[#out + 1] = line
    end
  end
  return out
end

function FS.Log:Print(msg) Log.Print(msg) end
function FS.Log:Warn(msg) Log.Warn(msg) end
function FS.Log:Debug(msg) Log.Debug(msg) end
