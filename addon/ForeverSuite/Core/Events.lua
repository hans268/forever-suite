-- Wires the bus to one hidden frame. FS.Bus is the public face.
local _, ns = ...
local FS = ns.FS

local frame = CreateFrame("Frame")
ns.eventFrame = frame

local bus = ns.Bus.New({
  register = function(event) frame:RegisterEvent(event) end,
  unregister = function(event) frame:UnregisterEvent(event) end,
  onError = function(err)
    local handler = geterrorhandler and geterrorhandler()
    if handler then
      handler(err)
    end
  end,
})
ns.bus = bus

frame:SetScript("OnEvent", function(_, event, ...)
  bus:Dispatch(event, ...)
end)

FS.Bus = {}

function FS.Bus:On(event, owner, fn)
  bus:On(event, owner, fn)
end

function FS.Bus:Off(owner, event)
  bus:Off(owner, event)
end

-- Internal messages only: names must start with "FS_".
function FS.Bus:Fire(message, ...)
  assert(type(message) == "string" and message:sub(1, 3) == "FS_", "Bus:Fire needs an FS_ message name")
  bus:Dispatch(message, ...)
end
