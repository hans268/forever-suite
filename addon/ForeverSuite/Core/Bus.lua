-- Event bus core. Pure: game event registration is injected, so this runs under busted.
--
-- Bus.New{ register = fn(event), unregister = fn(event), onError = fn(err) }
-- bus:On(event, owner, fn)   fn(event, ...) is called for each dispatch. One handler per (event, owner).
-- bus:Off(owner, event?)     remove owner's handler for one event, or for every event.
-- bus:Dispatch(event, ...)   call handlers; an error in one never stops the others.
-- Events whose name starts with "FS_" are internal messages and are never registered with the game.
local _, ns = ...

local Bus = {}
Bus.__index = Bus
ns.Bus = Bus

local function isInternal(event)
  return event:sub(1, 3) == "FS_"
end

function Bus.New(hooks)
  return setmetatable({ hooks = hooks or {}, handlers = {}, order = {} }, Bus)
end

function Bus:On(event, owner, fn)
  assert(type(event) == "string" and owner ~= nil and type(fn) == "function", "Bus:On(event, owner, fn)")
  local byOwner = self.handlers[event]
  if not byOwner then
    byOwner = {}
    self.handlers[event] = byOwner
    self.order[event] = {}
    if not isInternal(event) and self.hooks.register then
      self.hooks.register(event)
    end
  end
  if byOwner[owner] == nil then
    table.insert(self.order[event], owner)
  end
  byOwner[owner] = fn
end

local function removeOne(self, event, owner)
  local byOwner = self.handlers[event]
  if not byOwner or byOwner[owner] == nil then
    return
  end
  byOwner[owner] = nil
  local order = self.order[event]
  for i = #order, 1, -1 do
    if order[i] == owner then
      table.remove(order, i)
    end
  end
  if #order == 0 then
    self.handlers[event] = nil
    self.order[event] = nil
    if not isInternal(event) and self.hooks.unregister then
      self.hooks.unregister(event)
    end
  end
end

function Bus:Off(owner, event)
  if event then
    removeOne(self, event, owner)
    return
  end
  local events = {}
  for name in pairs(self.handlers) do
    events[#events + 1] = name
  end
  for _, name in ipairs(events) do
    removeOne(self, name, owner)
  end
end

function Bus:Has(event)
  return self.handlers[event] ~= nil
end

function Bus:Dispatch(event, ...)
  local order = self.order[event]
  if not order then
    return
  end
  local snapshot = {}
  for i = 1, #order do
    snapshot[i] = order[i]
  end
  local args = { n = select("#", ...), ... }
  local onError = self.hooks.onError or function() end
  for _, owner in ipairs(snapshot) do
    local byOwner = self.handlers[event]
    local fn = byOwner and byOwner[owner]
    if fn then -- an earlier handler may have removed this one
      xpcall(function() fn(event, unpack(args, 1, args.n)) end, onError)
    end
  end
end
