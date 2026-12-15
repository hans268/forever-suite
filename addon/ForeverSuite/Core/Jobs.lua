-- Job runner: long work (the planner's optimizer, the disenchant value model) as coroutines that share
-- a per-frame time budget. Pure: the clock (ms) and the combat flag are injected; the frame glue is in JobsRun.lua.
local _, ns = ...

local Jobs = {}
Jobs.__index = Jobs
ns.Jobs = Jobs

Jobs.BUDGET_MS = 4

-- env = { clock = fn() -> ms, inCombat = fn() -> bool, onError = fn(name, err) }
function Jobs.New(env)
  return setmetatable({ env = env, list = {}, byName = {}, budget = Jobs.BUDGET_MS }, Jobs)
end

-- Starts fn() as job `name`, replacing a running job of that name.
-- opts = { inCombat = true to keep running in combat, onDone = fn(ok, resultOrErr) }
function Jobs:Run(name, fn, opts)
  assert(type(name) == "string" and type(fn) == "function", "Jobs:Run(name, fn, opts)")
  self:Cancel(name)
  local job = { name = name, co = coroutine.create(fn), opts = opts or {} }
  self.list[#self.list + 1] = job
  self.byName[name] = job
  return job
end

local function finish(self, job, ok, result)
  job.done = true
  if self.byName[job.name] == job then
    self.byName[job.name] = nil
  end
  if not ok and self.env.onError then
    self.env.onError(job.name, result)
  end
  if job.opts.onDone then
    local cbOk, err = pcall(job.opts.onDone, ok, result)
    if not cbOk and self.env.onError then
      self.env.onError(job.name, err)
    end
  end
end

function Jobs:Cancel(name)
  local job = self.byName[name]
  if job then
    job.cancelled = true
    finish(self, job, false, "cancelled")
  end
end

function Jobs:IsRunning(name)
  return self.byName[name] ~= nil
end

-- Called inside a job: gives up the frame only when this frame's budget is spent.
-- Returns false outside a job (a plain call keeps running). Lua 5.1 cannot yield across pcall/xpcall,
-- so a job must not call Yield from inside a pcall.
function Jobs:Yield()
  local co, isMain = coroutine.running()
  if not co or isMain or not self.frameStart then
    return false
  end
  if self.env.clock() - self.frameStart >= self.budget then
    coroutine.yield()
  end
  return true
end

-- One frame's work: resumes jobs in turn until the budget is spent. Returns the number still running.
function Jobs:Step()
  local start = self.env.clock()
  self.frameStart = start
  local combat = self.env.inCombat()
  local alive = {}
  for _, job in ipairs(self.list) do
    if not job.done then
      alive[#alive + 1] = job
    end
  end
  self.list = alive
  -- Round robin: each frame starts with the job after the one that ran last, so no job starves.
  local n, i, idle = #self.list, self.cursor or 1, 0
  while n > 0 and idle < n and self.env.clock() - start < self.budget do
    if i > n then
      i = 1
    end
    local job = self.list[i]
    i = i + 1
    if not job.done and (not combat or job.opts.inCombat) then
      idle = 0
      local ok, result = coroutine.resume(job.co)
      if not job.done then -- a job cancelled from inside its own run is already finished
        if not ok then
          finish(self, job, false, result)
        elseif coroutine.status(job.co) == "dead" then
          finish(self, job, true, result)
        end
      end
    else
      idle = idle + 1
    end
  end
  self.cursor = i
  self.frameStart = nil
  local running = 0
  for _, job in ipairs(self.list) do
    if not job.done then
      running = running + 1
    end
  end
  return running
end
