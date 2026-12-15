local H = dofile("addon/spec/helper.lua")

local function newRunner()
  local env = { t = 0, combat = false, errors = {} }
  local Jobs = H.loadPure("Jobs").Jobs
  local r = Jobs.New({
    clock = function() return env.t end,
    inCombat = function() return env.combat end,
    onError = function(name, err) env.errors[#env.errors + 1] = { name, err } end,
  })
  return r, env
end

describe("Jobs", function()
  it("runs a job across frames, yielding only when the budget is spent", function()
    local r, env = newRunner()
    local steps = 0
    local done
    r:Run("count", function()
      for _ = 1, 10 do
        steps = steps + 1
        env.t = env.t + 1 -- each step costs 1 ms
        r:Yield()
      end
      return "ok"
    end, { onDone = function(ok, result) done = { ok, result } end })
    assert.equal(1, r:Step())
    assert.equal(4, steps) -- 4 ms budget
    r:Step(); r:Step()
    assert.equal(10, steps)
    assert.same({ true, "ok" }, done)
    assert.is_false(r:IsRunning("count"))
  end)

  it("shares one budget between jobs and gives each a turn", function()
    local r, env = newRunner()
    local a, b = 0, 0
    r:Run("a", function() while true do a = a + 1; env.t = env.t + 1; r:Yield() end end)
    r:Run("b", function() while true do b = b + 1; env.t = env.t + 1; r:Yield() end end)
    r:Step()
    assert.equal(4, a) -- a used the whole first frame (Yield gives up only when the budget is spent)
    assert.equal(0, b)
    r:Step()
    assert.equal(4, b) -- b got the next frame's turn
  end)

  it("pauses in combat unless the job opts out", function()
    local r, env = newRunner()
    local a, b = 0, 0
    r:Run("a", function() a = a + 1 end)
    r:Run("b", function() b = b + 1 end, { inCombat = true })
    env.combat = true
    assert.equal(1, r:Step())
    assert.same({ 0, 1 }, { a, b })
    env.combat = false
    assert.equal(0, r:Step())
    assert.equal(1, a)
  end)

  it("reports errors, cancels by name, and replaces a job of the same name", function()
    local r, env = newRunner()
    local seen = {}
    r:Run("bad", function() error("boom") end, { onDone = function(ok) seen.bad = ok end })
    r:Run("long", function() while true do env.t = env.t + 5; r:Yield() end end,
      { onDone = function(_, why) seen.long = why end })
    r:Step()
    assert.is_false(seen.bad)
    assert.matches("boom", env.errors[1][2])
    r:Cancel("long")
    assert.equal("cancelled", seen.long)
    assert.equal(0, r:Step())
    local which
    r:Run("x", function() which = 1 end)
    r:Run("x", function() which = 2 end)
    r:Step()
    assert.equal(2, which)
  end)

  it("Yield outside a job does nothing", function()
    local r = newRunner()
    assert.is_false(r:Yield())
  end)
end)

describe("FS.Jobs", function()
  it("steps from OnUpdate only while jobs run", function()
    local ms = 0
    _G.debugprofilestop = function() return ms end
    local _, client = H.loadCore({})
    H.login(client)
    local frame
    local result
    ForeverSuite.Jobs:Run("t", function()
      for _ = 1, 3 do ms = ms + 3; ForeverSuite.Jobs:Yield() end
      return 7
    end, { onDone = function(_, r) result = r end })
    for _, f in ipairs(client.frames) do
      if f.scripts.OnUpdate then frame = f end
    end
    assert.is_not_nil(frame)
    frame.scripts.OnUpdate(frame, 0)
    assert.is_nil(result)
    frame.scripts.OnUpdate(frame, 0)
    assert.equal(7, result)
    assert.is_nil(frame.scripts.OnUpdate)
  end)
end)
