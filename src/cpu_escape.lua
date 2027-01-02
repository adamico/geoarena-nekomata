-- The CPU Partner gets out of danger: from under a Stomp and off its red paths, off the line of a Dasher, back to
-- Ground, or away from the Ghost.

local Evade = require("src.cpu_evade")
local Tuning = require("src.tuning")

local Escape = {}

local ON_THE_MOVE = 0.6 -- how many seconds ahead it looks while it doesn't hold still...
local WITH_A_HUNTER = 0.3 -- ...and for a Hunter while it lures, which is to stay close
local FROM_GHOST = 0.8 -- ...and for the Ghost, which follows it
local SPARE = 0.2 -- how sure it wants to be to finish a Capture first
local DONE = 0.25 -- seconds it wants to have left once it has Captured where it goes
local QUIET = 0.7 -- how long it wants to be left alone where it goes
local AHEAD = 0.35 -- how much sooner than a Monster it wants to be where it only passes
local RESPITE = 1 -- the same where it flees to

-- How long it wants to stay where it is, if that is what comes. A lure has to stay close to danger, and a Capture
-- is only its bait.
local function time_needed(cpu, cause)
  local me = cpu.me
  if me.capture_left and cpu.job ~= "lure" then return me.capture_left end
  if me.leaving > 0 then return (1 - me.leaving) * Tuning.leave_time end
  if cpu.job == "lure" and cause == "hunter" then return WITH_A_HUNTER end
  return cause == "ghost" and FROM_GHOST or ON_THE_MOVE
end

-- The nearest spot where it is left alone, or else the one where that lasts longest. With `from_stomp` only those out
-- of the way of a Stomp count.
local function refuge(cpu, from_stomp)
  local best, longest = nil, -math.huge
  local found = cpu:find(function(spot)
    if from_stomp and cpu.dangers:seconds_to_stomp(spot) < math.huge then return false end
    local seconds = cpu.dangers:seconds_to(spot, 0, spot.seconds + RESPITE)
    if seconds - spot.seconds > longest then best, longest = spot, seconds - spot.seconds end
    return seconds > spot.seconds + RESPITE
  end)
  return found or best
end

-- Can it go to that `spot` without having to turn back at once? `care` is how sure it wants to be, from 0 to 1, and 1
-- if it isn't given.
function Escape.is_quiet(cpu, spot, care)
  local needed = (spot.seconds + QUIET) * (care or 1)
  return cpu.dangers:seconds_to(spot, 0, needed) > needed
end

-- When it leaves Ground for the last time on its way to that `place`.
local function time_out(place)
  while place.before do
    place = place.before
    if place:free_count() == 0 then return place.seconds end
  end
  return 0
end

-- Is that step taken before a Monster gets to where it starts or ends? A Hunter only comes once it sees you, and
-- that isn't on Ground.
local function can_step(cpu, place, care)
  for _, side in ipairs({ place, place.before }) do
    local seconds, cause = cpu.dangers:seconds_halfway(side:cells())
    local taken = cause == "hunter" and place.seconds - time_out(place) or place.seconds
    if seconds < (taken + AHEAD) * care then return false end
  end
  return true
end

-- Can it take every step on its way to that `spot` before the Monsters get there? `care` is as above. Only
-- steps from Ground to Ground are Safe all the way.
function Escape.can_pass(cpu, spot, care)
  local place = spot
  while place.before do
    local is_exposed = place:free_count() > 0 or place.before:free_count() > 0
    if is_exposed and not can_step(cpu, place, care) then return false end
    place = place.before
  end
  return true
end

-- Is there time to go to that `spot` and Capture there for so many seconds of `time`? `care` is as above.
function Escape.has_time(cpu, spot, time, care)
  local needed = spot.seconds + time + DONE
  if cpu.dangers:seconds_to_stomp(spot) < needed then return false end
  local quiet = cpu.dangers:seconds_beside_ghost(spot:cells(), cpu.me.noise)
  if quiet < needed * care or not Escape.can_pass(cpu, spot, care) then return false end
  -- It knows better what the Ghost does, so it never dares more. Looking takes long, so this comes last.
  local ghost = cpu.dangers.ghost:seconds_to(spot, needed)
  return ghost >= needed or ghost > quiet
end

-- Has it started for the Door, and is it faster than what comes? Then it doesn't turn back.
local function is_past(cpu)
  if not cpu.dashes_to then return false end
  local spot = cpu:find(function(other) return other:is_same(cpu.dashes_to) end)
  return spot ~= nil and spot.before ~= nil and Escape.can_pass(cpu, spot, 1)
end

-- Where to go from under a Stomp, or from a red path, if it is time. A Capture that leaves it enough of that goes on,
-- and so does one that helps to fill the shadow, for as long as it can still get away.
local function from_stomp(cpu)
  local stomp, me = cpu.dangers.stomp, cpu.me
  local seconds = stomp and stomp:seconds(me.cells) or math.huge
  if seconds == math.huge then return nil end
  if stomp.is_filled and me.capture_left and me.capture_left < seconds then return nil end -- it is Safe by then
  local is_clear = function(spot) return cpu.dangers:seconds_to_stomp(spot) == math.huge end
  local spare = seconds - (not cpu.fill and me.capture_left or 0) - Tuning.cpu_stomp_headroom
  local best, nearest = refuge(cpu, true), cpu:find(is_clear)
  if not nearest or spare > best.seconds then return nil end
  return { spot = spare + Tuning.cpu_stomp_headroom / 2 > best.seconds and best or nearest }
end

function Escape.choose(cpu)
  local plan = from_stomp(cpu)
  if plan then return plan end
  local me = cpu.me
  local seconds, cause = cpu.dangers:seconds(me.cells, me.capturing and me.noise or 0)
  if seconds > time_needed(cpu, cause) + SPARE or seconds < me.invulnerable then return nil end
  if cause ~= "ghost" and is_past(cpu) then return nil end
  local spot = cause == "ghost" and Evade.way(cpu) or refuge(cpu)
  if not spot or not spot.before then return nil end -- nowhere is better
  if cause ~= "line" and cause ~= "ghost" and seconds > spot.seconds + Tuning.cpu_headroom then return nil end
  cpu.fled_at = cpu.now
  return { spot = spot }
end

return Escape
