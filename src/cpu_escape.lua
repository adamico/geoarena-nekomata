-- The CPU Partner gets out of danger: off the line of a Dasher, back to Ground, or away from the Ghost.

local Evade = require("src.cpu_evade")
local Tuning = require("src.tuning")

local Escape = {}

local ON_THE_MOVE = 0.4 -- how many seconds ahead it looks while it doesn't hold still...
local FROM_GHOST = 0.8 -- ...and for the Ghost, which follows it
local HEADROOM = 0.35 -- how much earlier than it must it leaves
local SPARE = 0.2 -- how sure it wants to be to finish a Capture first
local AHEAD = 0.35 -- how much sooner than a Monster it wants to be where it only passes
local RESPITE = 1 -- how long it wants to be left alone where it goes

-- How long it wants to stay where it is, if that is what comes. A lure has to stay close to danger, and a Capture
-- is only its bait.
local function time_needed(cpu, cause)
  local me = cpu.me
  if me.capture_left and cpu.job ~= "lure" then return me.capture_left end
  if me.leaving > 0 then return (1 - me.leaving) * Tuning.leave_time end
  return cause == "ghost" and FROM_GHOST or ON_THE_MOVE
end

-- The nearest spot where it is left alone, or else the one where that lasts longest.
local function refuge(cpu)
  local best, longest = nil, -math.huge
  local found = cpu:find(function(spot)
    local seconds = cpu.dangers:seconds_to(spot, 0, spot.seconds + RESPITE)
    if seconds - spot.seconds > longest then best, longest = spot, seconds - spot.seconds end
    return seconds > spot.seconds + RESPITE
  end)
  return found or best
end

-- Can it go to that `spot` without having to turn back at once?
function Escape.is_quiet(cpu, spot)
  local needed = spot.seconds + ON_THE_MOVE + SPARE
  return cpu.dangers:seconds_to(spot, 0, needed) > needed
end

-- Can it pass everything on its way to that `spot`, before the Monsters get there? `care` is how sure it wants to
-- be, from 0 to 1.
function Escape.can_pass(cpu, spot, care)
  local place = spot.before
  while place and place.before do
    local seconds = cpu.dangers:seconds_beside_ghost(place:cells())
    if seconds < (place.seconds + AHEAD) * care then return false end
    place = place.before
  end
  return true
end

-- Has it started for the Door, and is it faster than what comes? Then it doesn't turn back.
local function is_past(cpu)
  if not cpu.dashes_to then return false end
  local spot = cpu:find(function(other) return other:is_same(cpu.dashes_to) end)
  return spot ~= nil and spot.before ~= nil and Escape.can_pass(cpu, spot, 1)
end

function Escape.choose(cpu)
  local me = cpu.me
  local seconds, cause = cpu.dangers:seconds(me.cells, me.capturing and me.noise or 0)
  if seconds > time_needed(cpu, cause) + SPARE or seconds < me.invulnerable then return nil end
  if cause ~= "ghost" and is_past(cpu) then return nil end
  local spot = cause == "ghost" and Evade.way(cpu) or refuge(cpu)
  if not spot or not spot.before then return nil end -- nowhere is better
  if cause ~= "line" and cause ~= "ghost" and seconds > spot.seconds + HEADROOM then return nil end
  return { spot = spot }
end

return Escape
