-- The CPU Partner keeps the Ghost away while it has nothing better to do. The Ghost gets faster with each slide,
-- so it is best to make it come a long way each time.

local Evade = {}

local RESPITE = 2.5 -- how many seconds it wants to have until the Ghost is there
local GOOD_ENOUGH = 100 -- stands for all that is longer
local FARTHEST = 2.5 -- how many seconds away it looks for such a spot
local LOYALTY = 1.5 -- how much sooner it may come where the CPU is going already

-- The nearest spot where that takes long enough, or else the one where it takes longest. It goes on to the one
-- it has chosen before if that will do.
function Evade.way(cpu)
  local best, longest = nil, -math.huge
  local enough = cpu.target and GOOD_ENOUGH + LOYALTY or GOOD_ENOUGH
  cpu:spread(function(spot)
    if spot.rotation ~= cpu.me.rotation then return false end -- to Turn as well gains nothing
    local seconds = cpu.dangers:seconds_to(spot, 0, spot.seconds + RESPITE)
    if seconds >= spot.seconds + RESPITE then seconds = GOOD_ENOUGH end
    if spot:is_same(cpu.target) then seconds = seconds + LOYALTY end
    if seconds > longest then best, longest = spot, seconds end
    return longest >= enough or spot.seconds > FARTHEST
  end)
  return best
end

function Evade.choose(cpu)
  local seconds, cause = cpu.dangers:seconds(cpu.me.cells)
  if cause ~= "ghost" or seconds >= RESPITE then return nil end
  return { spot = Evade.way(cpu) }
end

return Evade
