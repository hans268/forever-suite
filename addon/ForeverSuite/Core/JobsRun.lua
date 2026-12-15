-- Frame glue for the job runner: FS.Jobs:Run/Yield/Cancel/IsRunning, stepped from OnUpdate only while jobs exist.
local _, ns = ...
local FS = ns.FS

local runner = ns.Jobs.New({
  clock = function() return debugprofilestop() end,
  inCombat = function() return InCombatLockdown() end,
  onError = function(name, err)
    if err ~= "cancelled" then
      ns.Log.Warn(("job %s stopped with an error: %s"):format(name, tostring(err)))
    end
  end,
})
ns.jobRunner = runner

local frame = CreateFrame("Frame")
local function onUpdate()
  if runner:Step() == 0 then
    frame:SetScript("OnUpdate", nil)
  end
end

FS.Jobs = {}

-- fn runs as a coroutine and should call FS.Jobs:Yield() inside its loops.
-- opts = { inCombat = true to keep running in combat, onDone = fn(ok, resultOrErr) }
function FS.Jobs:Run(name, fn, opts)
  runner:Run(name, fn, opts)
  frame:SetScript("OnUpdate", onUpdate)
end

function FS.Jobs:Yield()
  return runner:Yield()
end

function FS.Jobs:Cancel(name)
  runner:Cancel(name)
end

function FS.Jobs:IsRunning(name)
  return runner:IsRunning(name)
end

-- Budget in ms per frame, shared by all jobs (default 4).
function FS.Jobs:SetBudget(ms)
  assert(type(ms) == "number" and ms > 0, "Jobs:SetBudget(ms)")
  runner.budget = ms
end

ns.AddSelftest(function()
  local names = {}
  for name in pairs(runner.byName) do
    names[#names + 1] = name
  end
  table.sort(names)
  return { ("jobs running: %d%s, budget %g ms"):format(#names, #names > 0 and (" (" .. table.concat(names, ", ") .. ")") or "",
    runner.budget) }
end)
