-- The CPU Partner draws a Monster away from you. A Monster goes for the nearest player it notices and
-- keeps to them, so the CPU gets closer to it than you are, where it is seen, and Captures there to be
-- heard as well. From a Hunter that has taken the bait it keeps just far enough away, and leads it off.

local Cells = require("src.cells")
local Dangers = require("src.cpu_dangers")
local Escape = require("src.cpu_escape")
local Shards = require("src.cpu_shards")
local Tuning = require("src.tuning")

local Lure = {}

local REACH_TIME = 3 -- seconds, with more for danger. What is farther than that isn't worth the way
local EARSHOT = 2 -- how much farther than your Noise a Monster can be and still count
local COMING = 8 -- cells. So far away a Hunter that is on its way to you counts too
local LEAD = 4 -- how much farther than your Noise it leads a Hunter
local CLOSER = 0.6 -- how much closer than you it has to be
local SURELY = 0.5 -- how far within the reach of its senses
local CLOSEST = { hunter = 2.3, dasher = 1.2 } -- how far to keep from it
local FARTHEST = 3.5 -- ...from a Hunter that follows
local BEST = 2.8 -- and where it keeps if it can
local GAP = 0.35 -- seconds it wants to have left wherever it goes
local CARE = 0.5 -- how sure it wants to be of each step there: a lure can't keep clear of everything
local FROM_GHOST = 1.5 -- ...and before the Ghost is there
local HEAD_START = 0.2 -- how much sooner than the Monster it wants to be on Ground, when it is careful
local FAR = 10 -- cells. Farther from you isn't any better
local HURRY, STROLL = 6, 1.5 -- what a second of the way costs, in cells: before it has the bait, and after
local AWAY = 0.3 -- what a cell farther from you is worth before that
local ALIGNED = 3 -- what it costs to be in line with you when a Dasher comes
local CARRIER = 100 -- for a Monster with a Shard: more than all else together, so it always goes first
local LOYALTY = 1 -- for the spot and the Monster it has chosen already

local function distance(a, b) return Cells.distance(a.x, a.y, b.x, b.y) end

-- The Monsters to draw away from you: { monster, follows = is it a Hunter that has taken the bait? }
local function targets_of(cpu)
  local targets, partner, dangers = {}, cpu.view.partner, cpu.dangers
  local you = { x = partner.centre_x, y = partner.centre_y }
  for _, monster in ipairs(dangers.monsters) do
    local away = distance(monster, you)
    local follows = Dangers.CHASING[monster.mood] and not monster.is_after_partner
    local is_hunter = monster.kind == "hunter"
    local reach = partner.noise + EARSHOT
    if is_hunter and follows then reach = partner.noise + LEAD end
    if is_hunter and monster.mood == "curious" and dangers:is_after_partner(monster) then reach = COMING end
    if (is_hunter or monster.kind == "dasher") and not monster.is_after_partner and away <= reach then
      table.insert(targets, { monster = monster, follows = follows and is_hunter })
    end
  end
  return targets
end

-- Where the Monster will be once the CPU is at that spot. One that comes for you goes on.
local function by_then(monster, spot)
  local seconds = monster.mood == "curious" and spot.seconds or 0
  return { kind = monster.kind, x = monster.x + monster.vx * seconds, y = monster.y + monster.vy * seconds }
end

-- How soon that Monster could be on the spot (x, y).
local function arrival(cpu, monster, x, y)
  local dx, dy = math.abs(x - monster.x), math.abs(y - monster.y)
  local way = math.max(0, math.sqrt(dx * dx + dy * dy) - Dangers.TOUCH)
  if monster.kind == "hunter" then return way / cpu.view.hunter_speed end
  return math.min(dx, dy) / Tuning.dasher_speed + Tuning.dasher_warning + way / Tuning.dasher_dash_speed
end

-- Could it be back on Ground from that spot before the Monster gets there, or gets to it?
local function has_way_back(cpu, spot, middle, target, shelters)
  local monster, head_start = by_then(target.monster, spot), HEAD_START
  if target.follows then head_start = head_start + spot.seconds end -- it comes closer all the while
  local time = arrival(cpu, monster, middle.x, middle.y)
  for _, shelter in ipairs(shelters) do
    local steps = math.abs(shelter.x - spot.x) + math.abs(shelter.y - spot.y)
    local soonest = math.min(time, arrival(cpu, monster, shelter.x - 0.5, shelter.y - 0.5))
    if steps / cpu.me.speed + head_start < soonest then return true end
  end
  return false
end

local function is_in_line_with(cells, others)
  for _, cell in ipairs(cells) do
    for _, other in ipairs(others) do
      if cell.x == other.x or cell.y == other.y then return true end
    end
  end
  return false
end

-- How good it is to be there for that target, in cells, or nil if it wouldn't work.
local function value_of(cpu, target, spot, middle)
  local monster, partner = target.monster, cpu.view.partner
  local you = { x = partner.centre_x, y = partner.centre_y }
  local from_you = math.min(FAR, distance(middle, you))
  if target.follows then
    local gap = distance(middle, monster)
    if gap < CLOSEST[monster.kind] or gap > FARTHEST then return nil end
    return from_you - math.abs(gap - BEST) - STROLL * spot.effort
  end
  local reach = monster.kind == "hunter" and math.max(Tuning.hunter_sight, cpu.me.noise) or cpu.me.noise
  local meeting = by_then(monster, spot)
  local gap, yours = distance(middle, meeting), distance(meeting, you) - CLOSER
  if monster.kind == "hunter" and yours > Tuning.hunter_sight then yours = reach end -- it only hears you
  if gap < CLOSEST[monster.kind] or gap > math.min(reach - SURELY, yours) then return nil end
  local value = AWAY * from_you - HURRY * spot.seconds
  return monster.kind == "dasher" and is_in_line_with(spot:cells(), partner.cells) and value - ALIGNED or value
end

-- A test: can it get to that spot with nothing too close on the way? A Hunter comes closer from where it can
-- notice the CPU on.
local function safety_test(cpu)
  local noticed = {} -- spot -> for how long a Hunter has been coming by then, or false if it can't go there
  local function time_noticed(spot)
    if not spot.before then return 0 end
    if noticed[spot] == nil then
      local time = time_noticed(spot.before)
      if time then
        local seconds, cause = cpu.dangers:seconds(spot:cells())
        local coming = cause == "hunter" and time + spot.seconds - spot.before.seconds or time
        local is_fine = cause ~= "line" and seconds > GAP + (cause == "hunter" and coming or 0)
        time = is_fine and coming
      end
      noticed[spot] = time
    end
    return noticed[spot]
  end
  return function(spot)
    local respite = spot.seconds + FROM_GHOST
    return time_noticed(spot) ~= false and cpu.dangers.ghost:seconds_to(spot, respite) >= respite
  end
end

-- Where to go to draw a Monster away from you, as a plan, or nil if there is nothing to do or no way to do it.
function Lure.find(cpu)
  local targets = targets_of(cpu)
  if #targets == 0 then return nil end
  local open, shelters = {}, {} -- spots where it is seen, without a Turn, and where it is Safe
  cpu:spread(function(spot)
    if spot:free_count() == 0 then
      table.insert(shelters, spot)
    elseif spot.rotation == cpu.me.rotation and not spot:is_in_lane() and Shards.count(cpu, spot:indices()) then
      table.insert(open, spot)
    end
    return spot.effort > REACH_TIME
  end)
  local is_careful, is_safe_way = cpu.view.lives <= Tuning.cpu_careful_lives, safety_test(cpu)
  local best, highest, leads = nil, -math.huge, nil
  for _, spot in ipairs(open) do
    local middle = spot:middle()
    for _, target in ipairs(targets) do
      local value = value_of(cpu, target, spot, middle)
      if value and target.monster.is_carrier then value = value + CARRIER end
      if value and cpu.leads == target.monster.id then value = value + LOYALTY end
      if value and spot:is_same(cpu.target) then value = value + LOYALTY end
      if value and value > highest and is_safe_way(spot) and Escape.can_pass(cpu, spot, CARE)
        and (not is_careful or has_way_back(cpu, spot, middle, target, shelters)) then
        best, highest, leads = spot, value, target.monster.id
      end
    end
  end
  return best and { spot = best, hold = true, says = "lure", leads = leads }
end

function Lure.choose(cpu)
  local me = cpu.me
  if cpu.job ~= "lure" then
    cpu.leads = nil
    return nil
  end
  if me.capture_left and me.capture_left < Tuning.cpu_nearly_done then return { hold = true } end
  cpu.leads = cpu.lure and cpu.lure.leads
  return cpu.lure
end

return Lure
