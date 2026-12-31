-- With a Laser, the CPU Partner shoots at what comes for you or for it, whatever else it is doing. A Capture keeps
-- the Laser silent, so it lets go of one for a Monster that is after somebody, unless it is nearly done.

local Dangers = require("src.cpu_dangers")
local Tuning = require("src.tuning")

local Laser = {}

-- Cells. A shot that passes a Monster this close hits it: a little less, to be sure.
local WIDTH = Tuning.monster_radius + Tuning.shot_radius - 0.1

-- Does a shot from that `muzzle` hit the Monster, if it goes on as it does? Returns how far it flies, or nil.
local function flight(muzzle, monster, range)
  local distance = 0
  for _ = 1, 2 do -- first to where it is, then to where it will be by then
    local seconds = distance / Tuning.shot_speed
    local dx, dy = monster.x + monster.vx * seconds - muzzle.x, monster.y + monster.vy * seconds - muzzle.y
    distance = dx * muzzle.dx + dy * muzzle.dy
    if distance < 0 or distance > range or math.abs(dx * muzzle.dy - dy * muzzle.dx) > WIDTH then distance = nil end
    if not distance then return nil end
  end
  return distance
end

-- Where to aim now, as { x, y }, or nil if there is nothing to shoot at.
function Laser.aim(cpu)
  local me, plan = cpu.me, cpu.plan
  if not me.muzzles or me.leaving > 0 or cpu.leaves_since and plan.hold then return nil end
  if me.capture_left and me.capture_left < Tuning.cpu_nearly_done then return nil end
  local aim, nearest = nil, math.huge
  for _, monster in ipairs(cpu.dangers.monsters) do
    if Dangers.CHASING[monster.mood] or monster.mood == "curious" and not plan.hold then
      for _, muzzle in ipairs(me.muzzles) do
        local distance = flight(muzzle, monster, me.shot_range)
        if distance and distance < nearest then aim, nearest = { x = muzzle.dx, y = muzzle.dy }, distance end
      end
    end
  end
  return aim
end

return Laser
