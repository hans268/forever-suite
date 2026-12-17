-- /fs (alias /fsuite) with subcommands registered by the core and by modules.
local _, ns = ...
local FS = ns.FS

local Slash = {}
ns.Slash = Slash
FS.Slash = {}

local commands = {} -- sub -> { fn = fn(rest), help = string, owner = string? }

-- owner: nil for core commands, the addon name for a module, "loader:<Addon>:..." for the loader's placeholders.
-- A placeholder can be taken over only by the addon it loads (<Addon>); any other owner's command is never
-- replaced. Returns true if registered.
function Slash.Register(sub, fn, help, owner)
  assert(type(sub) == "string" and sub:match("^%w+$") and type(fn) == "function", "Slash:Register(sub, fn, help)")
  sub = sub:lower()
  local cur = commands[sub]
  if cur and cur.owner ~= owner then
    local placeholderFor = cur.owner and cur.owner:match("^loader:([^:]+):")
    if not (placeholderFor and placeholderFor == owner) then
      ns.Log.Warn(("/fs %s is already used by %s; not replaced."):format(sub, tostring(cur.owner or "core")))
      return false
    end
  end
  commands[sub] = { fn = fn, help = help, owner = owner }
  return true
end

function Slash.Unregister(sub, owner)
  local cmd = commands[sub:lower()]
  if cmd and (owner == nil or cmd.owner == owner) then
    commands[sub:lower()] = nil
  end
end

function Slash.Owner(sub)
  local cmd = commands[sub:lower()]
  return cmd and cmd.owner
end

function Slash.Run(sub, rest)
  local cmd = commands[sub:lower()]
  if not cmd then
    ns.Log.Print(("Unknown command '%s'. Type /fs for a list."):format(sub))
    return
  end
  xpcall(function() cmd.fn(rest or "") end, geterrorhandler())
end

local function listCommands()
  local names = {}
  for name in pairs(commands) do
    names[#names + 1] = name
  end
  table.sort(names)
  ns.Log.Print(("version %s. Commands:"):format(FS.VERSION))
  for _, name in ipairs(names) do
    DEFAULT_CHAT_FRAME:AddMessage(("  /fs %s - %s"):format(name, commands[name].help or ""))
  end
end

function Slash.Dispatch(msg)
  local sub, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  sub = (sub or ""):lower()
  if sub == "" or sub == "help" then
    listCommands()
  else
    Slash.Run(sub, rest)
  end
end

-- owner: the module's addon name. Inside a module's onEnable it can be left out: the core fills in
-- the addon given to RegisterModule. Elsewhere it is required, so two modules never share an owner.
function FS.Slash:Register(sub, fn, helpText, owner)
  owner = owner or ns.enablingAddon
  if type(owner) ~= "string" or owner == "" or owner:find("^loader:") then
    ns.Log.Warn(("/fs %s not registered: pass your addon name as the owner (Slash:Register(sub, fn, help, addonName))")
      :format(tostring(sub)))
    return false
  end
  return Slash.Register(sub, fn, helpText, owner)
end

SLASH_FOREVERSUITE1 = "/fs"
SLASH_FOREVERSUITE2 = "/fsuite"
SlashCmdList.FOREVERSUITE = Slash.Dispatch

-- Built-in commands -------------------------------------------------------

Slash.Register("version", function()
  ns.Log.Print(("core %s, API %d"):format(FS.VERSION, FS.API_MAJOR))
end, "show the suite version")

Slash.Register("debug", function(rest)
  local on = rest:lower()
  if on == "on" or on == "off" then
    ns.db.debug = (on == "on")
  else
    ns.db.debug = not ns.db.debug
  end
  ns.Log.Print("debug output " .. (ns.db.debug and "on" or "off"))
end, "debug on|off: show debug messages in chat")

-- Other files add report lines with ns.AddSelftest(fn), where fn returns a list of strings.
local selftests = {}
function ns.AddSelftest(fn)
  selftests[#selftests + 1] = fn
end

Slash.Register("selftest", function()
  local lines = {}
  for _, fn in ipairs(selftests) do
    local ok, result = pcall(fn)
    if ok and type(result) == "table" then
      for _, line in ipairs(result) do
        lines[#lines + 1] = line
      end
    elseif not ok then
      lines[#lines + 1] = "selftest error: " .. tostring(result)
    end
  end
  ns.db.selftest = { at = time(), lines = lines }
  ns.Log.Print("selftest report (also saved for the in-game checklist):")
  for _, line in ipairs(lines) do
    DEFAULT_CHAT_FRAME:AddMessage("  " .. line)
  end
end, "write a diagnostics report")
