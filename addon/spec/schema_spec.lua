local H = dofile("addon/spec/helper.lua")

describe("Schema.Open", function()
  local Schema
  before_each(function()
    Schema = H.loadPure("Util", "Schema").Schema
  end)

  local spec = {
    schema = 3,
    defaults = { a = 1, nested = { x = true } },
    migrations = {
      [1] = function(t) t.v1 = true end,
      [2] = function(t) t.renamed = t.old; t.old = nil end,
      [3] = function(t) t.v3 = true end,
    },
  }

  it("creates a fresh table from defaults when nothing is saved", function()
    local t, state = Schema.Open(nil, spec)
    assert.equal("new", state)
    assert.equal(3, t.schemaVersion)
    assert.equal(1, t.a)
    t.nested.x = false
    assert.is_true(spec.defaults.nested.x) -- defaults were copied, not shared
  end)

  it("fills missing defaults on a current table without overwriting values", function()
    local saved = { schemaVersion = 3, a = 5, nested = { x = false } }
    local t, state = Schema.Open(saved, spec)
    assert.equal("current", state)
    assert.equal(saved, t)
    assert.equal(5, t.a)
    assert.is_false(t.nested.x)
  end)

  it("runs each migration in order on a copy and leaves the original untouched", function()
    local saved = { schemaVersion = 1, old = "o" }
    local t, state = Schema.Open(saved, spec)
    assert.equal("migrated", state)
    assert.are_not.equal(saved, t)
    assert.same({ schemaVersion = 1, old = "o" }, saved)
    assert.equal("o", t.renamed)
    assert.is_nil(t.old)
    assert.is_true(t.v3)
    assert.is_nil(t.v1) -- step 1 is skipped for a version-1 table
    assert.equal(3, t.schemaVersion)
  end)

  it("treats a table without schemaVersion as version 0", function()
    local t, state = Schema.Open({ old = 1 }, spec)
    assert.equal("migrated", state)
    assert.is_true(t.v1)
  end)

  it("fails without touching the original when a migration errors", function()
    local saved = { schemaVersion = 2, keep = "me" }
    local broken = { schema = 3, migrations = { [3] = function() error("boom") end } }
    local t, state, err = Schema.Open(saved, broken)
    assert.is_nil(t)
    assert.equal("failed", state)
    assert.matches("version 3", err)
    assert.same({ schemaVersion = 2, keep = "me" }, saved)
  end)

  it("fails when a migration step is missing", function()
    local _, state, err = Schema.Open({ schemaVersion = 1 }, { schema = 3, migrations = { [3] = function() end } })
    assert.equal("failed", state)
    assert.matches("no migration to version 2", err)
  end)

  it("fails on saved data that is not a table", function()
    local t, state = Schema.Open("garbage", spec)
    assert.is_nil(t)
    assert.equal("failed", state)
  end)

  it("opens data from a newer version read-only and untouched", function()
    local saved = { schemaVersion = 9, z = 1 }
    local t, state = Schema.Open(saved, spec)
    assert.equal("readonly", state)
    assert.equal(saved, t)
    assert.same({ schemaVersion = 9, z = 1 }, saved)
  end)
end)

describe("Schema.PruneUpTo", function()
  local Schema
  before_each(function()
    Schema = H.loadPure("Util", "Schema").Schema
  end)

  local function sessions(...)
    local list = {}
    for _, id in ipairs({ ... }) do
      list[#list + 1] = { id = id }
    end
    return list
  end

  local function ids(list)
    local out = {}
    for i, s in ipairs(list) do out[i] = s.id end
    return out
  end

  it("removes imported sessions but keeps the newest N", function()
    local list = sessions(1, 2, 3, 4, 5, 6)
    assert.equal(3, Schema.PruneUpTo(list, "id", 5, 3))
    assert.same({ 4, 5, 6 }, ids(list))
  end)

  it("keeps sessions newer than the last import", function()
    local list = sessions(1, 2, 3, 4, 5, 6)
    assert.equal(2, Schema.PruneUpTo(list, "id", 2, 1))
    assert.same({ 3, 4, 5, 6 }, ids(list))
  end)

  it("removes exactly up to and including lastId", function()
    local list = sessions(10, 11, 12)
    assert.equal(2, Schema.PruneUpTo(list, "id", 11, 0))
    assert.same({ 12 }, ids(list))
  end)

  it("does nothing when the app has not imported anything", function()
    local list = sessions(1, 2)
    assert.equal(0, Schema.PruneUpTo(list, "id", nil, 0))
    assert.same({ 1, 2 }, ids(list))
  end)

  it("keeps everything when there are fewer sessions than keepLatest", function()
    local list = sessions(1, 2)
    assert.equal(0, Schema.PruneUpTo(list, "id", 99, 3))
    assert.same({ 1, 2 }, ids(list))
  end)

  it("preserves the order of unsorted lists", function()
    local list = sessions(5, 1, 7, 3)
    Schema.PruneUpTo(list, "id", 4, 1)
    assert.same({ 5, 7 }, ids(list))
  end)
end)
