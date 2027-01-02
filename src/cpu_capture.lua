-- The CPU Partner Captures free Cells: first in its own part of the Board, next to Ground, and where it
-- will be left alone for long enough. After the Goal it looks for the Door instead.

local Cells = require("src.cells")
local Escape = require("src.cpu_escape")
local Search = require("src.cpu_search")
local Shards = require("src.cpu_shards")
local Walker = require("src.walker")

local Capture = {}

local MINE, YOURS = 1, 0.35 -- what a Cell is worth in its part of the Board, and in its Partner's
local NO_DOOR = 0.03 -- while it looks for the Door: a Cell that can't hide it. One that may is worth MINE anywhere
local SHARD = 3 -- what a Shard is worth, in Cells, unless it looks for the Door
local BESIDE_YOU, YOUR_REACH = 0.4, 3 -- times this within so many cells of its Partner
local PER_SIDE, MOST_SIDES = 0.15, 3 -- how much more a spot is worth for each side that touches Ground
local LOYALTY = 2 -- times this for the spot it is going to already
local SETTLE = 0.3 -- seconds that each Capture costs besides
local SPARE = 0.25 -- seconds it wants to have left once it is done
local PATIENCE, HASTE = 8, 0.6 -- after so many seconds without a Cell it is content with this part of that time...
local DESPAIR, LEAST = 20, 0.25 -- ...and after so many with this
local CALM = 1.5 -- for how long it keeps quiet after it has fled
local SIDES = Walker.SIDES

-- What the cell (x, y) is worth, from 0 to 1.
local function worth(cpu, x, y)
  local me, partner = cpu.me, cpu.view.partner
  local value
  if Search.is_on(cpu.view) then
    value = cpu.search:may_hide(cpu.view, x, y) and MINE or NO_DOOR
  else
    local from_me = Cells.distance(x, y, me.start_x, me.start_y)
    local is_mine = from_me <= Cells.distance(x, y, partner.start_x, partner.start_y)
    value = is_mine and MINE or YOURS
  end
  local is_near = Cells.distance(x - 0.5, y - 0.5, partner.centre_x, partner.centre_y) <= YOUR_REACH
  return not partner.is_out and is_near and value * BESIDE_YOU or value
end

-- What each cell brings, by index, worked out once and only where it is asked for: its `worth` if it
-- can be Captured and isn't about to be lost to a Stomp, or 0, and how many of its `sides` touch Ground.
local function price_list(cpu)
  local view, stomp = cpu.view, cpu.dangers.stomp
  return setmetatable({}, { __index = function(prices, i)
    local x, y = Cells.at(i, view.cols)
    local is_lost = stomp and stomp:takes(x, y)
    local price = { worth = not is_lost and view:is_free(x, y) and worth(cpu, x, y) or 0, sides = 0 }
    for _, side in ipairs(SIDES) do
      if view:is_ground(x + side[1], y + side[2]) then price.sides = price.sides + 1 end
    end
    prices[i] = price
    return price
  end })
end

-- What a Shard is worth to it now.
local function shard_worth(cpu) return Search.is_on(cpu.view) and 0 or SHARD end

-- How sure it wants to be that nothing comes, from 0 to 1. The longer it hasn't got a Cell, the more it dares: to
-- raise the Share is what it is there for. But right after it has fled it is sure: what it fled from is still
-- near, and loses interest if it doesn't show up again at once.
local function care_now(cpu)
  if cpu.now - (cpu.fled_at or -math.huge) < CALM then return 1 end
  local idle = cpu.now - (cpu.captured_at or 0)
  return idle > DESPAIR and LEAST or math.max(HASTE, 1 - (1 - HASTE) * idle / PATIENCE)
end

-- What it gets there for each second it takes, or 0 if it had better not go. `highest` is the best so far:
-- what can't beat that isn't looked at any closer.
local function rate(cpu, prices, spot, highest, care)
  local shards = not spot:is_in_lane() and Shards.count(cpu, spot:indices())
  if not shards then return 0 end
  local value, sides, least = 0, 0, 1
  for _, i in ipairs(spot:indices()) do
    local price = prices[i]
    value, sides = value + price.worth, sides + price.sides
    if price.worth > 0 then least = math.min(least, cpu.view.progress[i] or 0) end
  end
  value = value + shards * shard_worth(cpu)
  local time = (1 - least) * cpu.me.capture_time
  value = value * (1 + PER_SIDE * math.min(sides, MOST_SIDES)) / (spot.effort + time + SETTLE)
  if spot:is_same(cpu.target) then value = value * LOYALTY end
  if value <= highest then return 0 end
  local needed = spot.seconds + time + SPARE
  if cpu.dangers:seconds_to_stomp(spot) < needed then return 0 end
  local quiet = cpu.dangers:seconds_beside_ghost(spot:cells(), cpu.me.noise)
  if quiet < needed * care then return 0 end
  if not Escape.can_pass(cpu, spot, care) then return 0 end
  -- It knows better what the Ghost does, so it never dares more. Looking takes long, so this comes last.
  local ghost = cpu.dangers.ghost:seconds_to(spot, needed)
  return (ghost >= needed or ghost > quiet) and value or 0
end

function Capture.choose(cpu)
  local view, me = cpu.view, cpu.me
  if me.captured ~= cpu.last_captured then cpu.last_captured, cpu.captured_at = me.captured, cpu.now end
  if me.capture_left and Shards.count(cpu, me.indices) then
    return { hold = true, says = "capture" }
  end
  local most = (1 + PER_SIDE * MOST_SIDES) * LOYALTY -- that a Cell can be worth
  local prices, best, highest, care = price_list(cpu), nil, 0, care_now(cpu)
  local bonus = cpu.finds > 0 and shard_worth(cpu) or 0 -- how much more each of them can be worth
  local least_time = bonus > 0 and cpu.finds_drop and 0 or me.capture_time -- one on the floor takes no Capture
  cpu:spread(function(spot)
    -- With all of a Capture to go, if there are no Shards: one that was begun far away isn't worth a search.
    local highest_here = most / (spot.effort + least_time + SETTLE)
    if (#me.cells + bonus * math.min(#me.cells, cpu.finds)) * highest_here < highest then return true end
    local shards = bonus > 0 and Shards.count(cpu, spot:indices()) or 0
    if (spot:free_count() + bonus * shards) * highest_here <= highest then return false end
    local value = rate(cpu, prices, spot, highest, care)
    if value > highest then best, highest = spot, value end
    return false
  end)
  if not best then return nil end
  if me.is_safe and best.before and not Escape.is_quiet(cpu, best:first(), care) then return {} end -- in a moment
  return { spot = best, hold = true, says = "capture" }
end

return Capture
