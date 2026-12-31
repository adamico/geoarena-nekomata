-- The CPU Partner gets out of danger: off the line of a Dasher, back to Ground, or away from the Ghost.

local Tuning = require("src.tuning")

local Escape = {}

local ON_THE_MOVE = 0.4 -- how many seconds ahead it looks while it doesn't hold still
local HEADROOM = 0.35 -- how much earlier than it must it leaves
local SPARE = 0.2 -- how sure it wants to be to finish a Capture first
local RESPITE = 1 -- how long it wants to be left alone where it goes

-- How long it wants to stay where it is. A lure has to stay close to danger, and a Capture is only its bait.
local function time_needed(cpu)
  local me = cpu.me
  if me.capture_left and cpu.job ~= "lure" then return me.capture_left end
  if me.leaving > 0 then return (1 - me.leaving) * Tuning.leave_time end
  return ON_THE_MOVE
end

-- The nearest spot where it is left alone, or else the one where that lasts longest.
local function refuge(cpu)
  local best, longest = nil, -math.huge
  local found = cpu:find(function(spot, cells)
    local seconds = cpu.dangers:seconds(cells)
    if seconds - spot.seconds > longest then best, longest = spot, seconds - spot.seconds end
    return seconds > spot.seconds + RESPITE
  end)
  return found or best
end

-- Can it go to that `spot` without having to turn back at once?
function Escape.is_quiet(cpu, spot)
  return cpu.dangers:seconds(spot:cells()) > spot.seconds + ON_THE_MOVE + SPARE
end

function Escape.choose(cpu)
  local me = cpu.me
  local seconds, cause = cpu.dangers:seconds(me.cells, me.capturing and me.noise or 0)
  if seconds > time_needed(cpu) + SPARE or seconds < me.invulnerable then return nil end
  local spot = refuge(cpu)
  if not spot or not spot.before then return nil end -- nowhere is better
  if cause ~= "line" and seconds > spot.seconds + HEADROOM then return nil end
  return { spot = spot }
end

return Escape
