-- With a Laser, the CPU Partner shoots at what comes for you or for it, whatever else it is doing. A Capture keeps
-- the Laser silent, so it lets go of one for a Monster that is after somebody, unless it is nearly done.
-- While nothing is after either of you, it Stuns the Stomper, unless your laser does that for longer, or it is
-- calling the Stomper to a gap.

local Dangers = require("src.cpu_dangers")
local Tuning = require("src.tuning")

local Laser = {}

-- Cells. A shot that passes a Monster this close hits it: a little less, to be sure.
local WIDTH = Tuning.monster_radius + Tuning.shot_radius - 0.1
local ON_FLOOR = Tuning.stomper_landing + Tuning.stomper_roam -- seconds, before the Stomper leaps off again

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

-- How far a shot from that `muzzle` flies until it hits the Boss where it stands, or nil if it doesn't.
local function flight_to_boss(muzzle, boss, range)
  local half = boss.side / 2
  local dx, dy = boss.x - 1 + half - muzzle.x, boss.y - 1 + half - muzzle.y
  local distance = dx * muzzle.dx + dy * muzzle.dy - half
  if distance < 0 or distance > range or math.abs(dx * muzzle.dy - dy * muzzle.dx) > half then return nil end
  return distance
end

-- Is it calling the Stomper to a gap? See cpu_call.lua. A Stun would keep that on the floor until the call is over, and
-- then it goes for what it hears next.
local function is_calling(cpu)
  return cpu.now - (cpu.called_at or -math.huge) < Tuning.cpu_call_time
    and cpu.now - (cpu.you_captured_at or -math.huge) > Tuning.cpu_still_capturing
end

-- Where to aim to Stun the Stomper, or nil. Only one shot counts between two Stomps.
local function stun(cpu)
  local me, boss = cpu.me, cpu.view.boss
  if not boss or boss.kind ~= "stomper" or boss.place ~= "floor" or boss.was_stunned then return nil end
  if me.reload > 0 or cpu.now < (cpu.stuns_at or 0) or not cpu:may_work_on_boss() then return nil end
  if cpu.view.partner.ranks.laser > me.ranks.laser or is_calling(cpu) then return nil end
  for _, monster in ipairs(cpu.dangers.monsters) do
    if Dangers.CHASING[monster.mood] then return nil end
  end
  local aim, nearest = nil, math.huge
  for _, muzzle in ipairs(me.muzzles) do
    local distance = flight_to_boss(muzzle, boss, me.shot_range)
    if distance and distance < nearest then aim, nearest = { x = muzzle.dx, y = muzzle.dy }, distance end
  end
  local seconds = nearest / Tuning.shot_speed
  if boss.place_age + cpu.view.age + seconds > ON_FLOOR then return nil end
  -- It waits until it can have seen whether that shot has hit.
  cpu.stuns_at = cpu.now + seconds + Tuning.cpu_reaction + 0.1
  return aim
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
  return aim or stun(cpu)
end

return Laser
