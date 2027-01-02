-- The Build of the CPU Partner: what it buys, in which order. It goes for what you lack, or for one of its
-- own if you Capture for a while without buying. `cpu.build` is one of BUILDS, or nil until it knows.

local Forms = require("src.forms")
local Tuning = require("src.tuning")

local Build = {}

-- `order` is what it buys: one of each, then the second of each, and so on. `main` is its main Power, and
-- `says` is in cpu_words.lua.
local BUILDS = {
  fast = { order = { "speed", "laser" }, main = "speed", says = "fast" },
  big = { order = { "capture", "piece" }, main = "capture", says = "big" },
}
-- Those of its own.
local DECOY = {
  order = { "speed", "laser", "shield" }, main = "speed", says = "fast", is_own = true,
}
local BUILDER = {
  order = { "capture", "piece", "speed" }, main = "capture", says = "big", is_own = true,
}

local SHIELDS = 1 -- how many it wants
local ROOM = 1 -- seconds it wants to have where a new Piece makes it stick out
local PAUSE = 1 -- until it tries to buy the same again

-- The Build that complements what you have bought. If that is as much of both, it is the one it `had`, or
-- else goes by your latest purchase.
local function answer(cpu, had)
  local you = cpu.view.partner
  local for_ground = you.ranks.capture + you.size - Forms.DOT
  local for_fights = you.ranks.speed + you.ranks.laser
  if for_ground == for_fights then return had or cpu.last_answer end
  return for_ground > for_fights and BUILDS.fast or BUILDS.big
end

-- Remember what your latest purchase asks for.
local function hear(cpu)
  for _, event in ipairs(cpu.news) do
    if event.player == cpu.view.partner.number then
      if event.name == "grew" or event.name == "rank_up" and event.detail == "capture" then
        cpu.last_answer = BUILDS.fast
      elseif event.name == "rank_up" then
        cpu.last_answer = BUILDS.big
      end
    end
  end
end

local function count(me, slot)
  if slot == "piece" then return me.size - Forms.DOT end
  if slot == "shield" then return me.shields end
  return me.ranks[slot]
end

local function most(slot)
  if slot == "piece" then return Forms.SQUARE - Forms.DOT end
  return slot == "shield" and SHIELDS or Tuning.max_rank
end

-- Can it take too few Hits before one costs a Life?
local function is_bare(me) return me.size - Forms.DOT + me.shields < Tuning.cpu_spare_hits end

-- The Slot it wants next: of what there is still to buy in its Build, the one it has least of. But a Piece comes first
-- while a Life is in danger, whatever the Build, unless the bar is past it already.
local function next_slot(cpu)
  if not cpu.build then return nil end
  local lit = cpu.me.slot
  if is_bare(cpu.me) and (not lit or lit == "piece") then return "piece" end
  local best, least = nil, math.huge
  for _, slot in ipairs(cpu.build.order) do
    local has = count(cpu.me, slot)
    if has < most(slot) and has < least then best, least = slot, has end
  end
  return best
end

-- Decide on the Build, and on the Slot to buy next: `cpu.wants`, or nil for none.
function Build.update(cpu)
  hear(cpu)
  local you, build = cpu.view.partner, cpu.build
  local keeps = build and build.is_own and you.ranks[build.main] <= cpu.me.ranks[build.main]
  if not keeps then cpu.build = answer(cpu, build and not build.is_own and build or nil) end
  if not cpu.build and you.captured >= Tuning.cpu_own_build * cpu.view.cols * cpu.view.rows then
    cpu.build = math.random(2) == 1 and DECOY or BUILDER
  end
  cpu.wants = next_slot(cpu)
end

-- Is there room for one more Piece, and nothing that would get it there?
local function can_grow(cpu)
  local view, me = cpu.view, cpu.me
  if me.capture_left then return false end -- it would have to start again
  local x, y, rotation = Forms.fit(view, me.size + 1, me.rotation, me.x, me.y, function(cell_x, cell_y)
    return view:is_partner_on(cell_x, cell_y)
  end)
  if not x then return false end
  local cells, stomp = Forms.cells(me.size + 1, rotation, x, y), cpu.dangers.stomp
  return cpu.dangers:seconds(cells) > ROOM and (not stomp or stomp:has_room(cells))
end

-- Should it buy now?
function Build.is_time_to_buy(cpu)
  local slot = cpu.me.slot
  if not slot or slot ~= cpu.wants or cpu.now - (cpu.bought_at or -math.huge) < PAUSE then return false end
  if slot == "piece" and not can_grow(cpu) then return false end
  cpu.bought_at = cpu.now
  for _, name in ipairs(cpu.build.order) do cpu.has_begun_build = cpu.has_begun_build or name == slot end
  return true
end

-- Once it has bought something of its Build, it says what it builds, as soon as it may speak again.
function Build.tell(cpu)
  if cpu.has_begun_build and not cpu.has_told_build then cpu.has_told_build = cpu:say(cpu.build.says) end
end

return Build
