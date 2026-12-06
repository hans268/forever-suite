-- /fs de: text reports until the deal window arrives (next PR).
local _, ns = ...
local Data, Model, Prices = ns.Data, ns.Model, ns.Prices

local Commands = {}
ns.Commands = Commands

function ns.Money(copper)
  copper = math.floor((copper or 0) + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  if g > 0 then return ("%dg %02ds %02dc"):format(g, s, c) end
  if s > 0 then return ("%ds %02dc"):format(s, c) end
  return ("%dc"):format(c)
end
local money = ns.Money

local function modelOpts(FS)
  local function get(key) return FS.Settings:Get("Disenchant", key) end
  return { cut = get("cut"), salvager = get("salvager"), bonusChance = get("bonusChance"),
    margin = get("margin"), minProfit = get("minProfit") }
end

-- Every cap says how it was priced, so a number is never read without its assumptions (Sage).
function Commands.Label(opts, source)
  return ("%s, %s, AH cut %d%%"):format(source, opts.salvager and "with Arcane Salvager" or "no Salvager",
    math.floor(opts.cut * 100 + 0.5))
end

-- Live unit values when the AH has been searched; otherwise TSM market value, labelled as not live.
local function priceSource(FS)
  local live = next(ns.Live.Entries()) ~= nil
  if live then
    return function(id) return (ns.Live.UnitValue(id)) end, "live AH prices"
  end
  if FS.TSM:Available() then
    return function(id)
      local v, status = FS.TSM:Value("DBMarket", id)
      if status == "ok" then return v end
    end, "TSM market value, NOT live"
  end
end

local function printBands(FS, which)
  local classID = (which == "weapon") and Data.CLASS_WEAPON or Data.CLASS_ARMOR
  local priceOf, source = priceSource(FS)
  if not priceOf then
    FS.Log:Print("No prices yet: open the auction house (live prices) or install TSM.")
    return
  end
  local opts = modelOpts(FS)
  FS.Log:Print(("Disenchant value per %s band (%s):"):format(which == "weapon" and "weapon" or "armor",
    Commands.Label(opts, source)))
  for _, b in ipairs(Model.Bands(classID)) do
    local value, _, missing, partial = Model.Value(b.outcomes, priceOf, opts)
    if value then
      FS.Log:Print(("  %s: value %s, buy under %s%s"):format(b.key, money(value), money(Model.BuyCap(value, opts)),
        partial and " (partial: a shard has no price, counted as 0)" or ""))
    else
      FS.Log:Print(("  %s: no price for %d material(s)"):format(b.key, #missing))
    end
  end
end

local WHY = { noLive = "not searched yet", stale = "stale", empty = "none listed" }

local function printPrices(FS)
  local now = GetTime()
  FS.Log:Print("Material prices (live, this session):")
  for _, m in ipairs(Data.MATERIALS) do
    local e = ns.Live.Entry(m.id)
    local value, why, thin = ns.Live.UnitValue(m.id)
    if e then
      FS.Log:Print(("  %s: lowest %s, value %s%s, %ds old"):format(m.name, money(Prices.MinPrice(e.rows)),
        value and money(value) or WHY[why] or why, thin and " (thin market)" or "", math.floor(now - e.at)))
    else
      FS.Log:Print(("  %s: %s"):format(m.name, WHY.noLive))
    end
  end
end

function Commands.Run(FS, rest)
  local cmd, arg = rest:match("^(%S*)%s*(.*)$")
  cmd = (cmd or ""):lower()
  if cmd == "bands" then
    printBands(FS, (arg or ""):lower())
  elseif cmd == "prices" then
    printPrices(FS)
  elseif cmd == "session" then
    -- /fs de session [gold] [items]: starts a sniping session (the only way the caps reset).
    local gold, items = arg:match("^(%d*)%s*(%d*)")
    local id = ns.Sniper.StartSession(tonumber(gold) and tonumber(gold) * 10000 or nil, tonumber(items))
    FS.Log:Print(("Sniping session %d started. %s"):format(id, ns.UI.SessionLine()))
  elseif cmd == "deals" then
    FS.Log:Print(ns.UI.SessionLine())
    FS.Log:Print(ns.UI.DealLine())
  else
    FS.Log:Print("Disenchant: /fs de bands [armor|weapon] - value and buy cap per item level band;"
      .. " /fs de prices - live material prices; /fs de session [gold] [items] - start a sniping session;"
      .. " /fs de deals - top deal. Bind a macro \"/click ForeverDE_BuyTop\" to buy the top deal, one per press.")
  end
end
