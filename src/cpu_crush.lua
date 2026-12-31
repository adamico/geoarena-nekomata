-- The CPU Partner takes a chance to Crush a Monster with you, on your Ground: it steps behind one that is
-- right next to you and holds there for a moment, as the wall you Crush it against. If you don't, it gives up and goes
-- back to its job. Only if the Monster is between you already, it steps in itself. It does so only from Ground and over
-- Ground, so it never leaves a Capture for that, and it doesn't plan traps.

local Cells = require("src.cells")
local Escape = require("src.cpu_escape")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Crush = {}

local NEAR = 2 -- steps to where it stands as the wall, at most
local STEP_TIME = 0.3 -- seconds for its own step into the Monster

-- Do the `cells`, moved by (dx, dy), stay clear of the `others` and on the Board?
local function can_step(view, cells, dx, dy, others)
  for _, cell in ipairs(cells) do
    local x, y = cell.x + dx, cell.y + dy
    if not view:has(x, y) or Cells.has(others, x, y) then return false end
  end
  return true
end

-- Will that Monster be off in a dash `seconds` from now, or is it already?
local function dashes_by(view, monster, seconds)
  if monster.mood == "dashing" then return true end
  return monster.mood == "aiming" and monster.mood_age + view.age + seconds >= Tuning.dasher_warning
end

-- The Ground cells with a Monster on them, `seconds` from now, as { x, y }.
local function monster_cells(cpu, seconds)
  local cells, view = {}, cpu.view
  for _, monster in ipairs(cpu.dangers.monsters) do
    local x = math.floor(monster.x + monster.vx * seconds) + 1
    local y = math.floor(monster.y + monster.vy * seconds) + 1
    if not dashes_by(view, monster, seconds) and view:is_ground(x, y) then table.insert(cells, { x = x, y = y }) end
  end
  return cells
end

-- With its body on these `cells`, is it the wall for a step of yours into a Monster?
local function is_wall(cpu, cells, seconds)
  local yours = cpu.view.partner.cells
  for _, cell in ipairs(monster_cells(cpu, seconds)) do
    for _, side in ipairs(Walker.SIDES) do
      local dx, dy = side[1], side[2]
      if Cells.has(yours, cell.x - dx, cell.y - dy) and Cells.has(cells, cell.x + dx, cell.y + dy)
        and not Cells.has(cells, cell.x, cell.y) and can_step(cpu.view, yours, dx, dy, cells) then
        return true
      end
    end
  end
  return false
end

-- How many steps it takes to get to that `spot`, or nil if that isn't over Ground all the way, or takes a Shard
-- it leaves to you.
local function steps_to(spot)
  local steps = 0
  while spot do
    if spot:free_count() > 0 or spot:is_shunned() then return nil end
    if spot.move and spot.move.turn == 0 then steps = steps + 1 end
    spot = spot.before
  end
  return steps
end

-- The nearest spot where it is the wall, or nil.
local function wall(cpu)
  if not cpu.view.partner.is_safe then return nil end
  local found
  cpu:spread(function(spot)
    local steps = steps_to(spot)
    local can_stand = steps and steps <= NEAR and not spot:is_in_lane() and Escape.is_quiet(cpu, spot)
    if can_stand and is_wall(cpu, spot:cells(), spot.seconds) then found = spot end
    return found ~= nil or spot.effort > NEAR + 1
  end)
  return found
end

-- The step into a Monster that has your body right behind it, or nil.
local function step_in(cpu)
  local yours, found = cpu.view.partner.cells, nil
  cpu:spread(function(spot)
    if not spot.before then return false end
    if spot.effort > 1 then return true end
    if spot.before.before or spot.move.turn ~= 0 or spot:free_count() > 0 or spot:is_shunned() then
      return false
    end
    if not Escape.is_quiet(cpu, spot) then return false end
    local dx, dy = spot.move.dx, spot.move.dy
    for _, cell in ipairs(monster_cells(cpu, 0)) do
      if Cells.has(spot:cells(), cell.x, cell.y) and Cells.has(yours, cell.x + dx, cell.y + dy) then found = spot end
    end
    return found ~= nil
  end)
  return found
end

-- A try is one of two things: it steps in at once if the Monster is between you to begin with, or else it stands as
-- the wall. That lasts until `cpu.crush_until`, and then it gives up and rests before the next.
function Crush.choose(cpu)
  if not cpu.me.is_safe or cpu.view.partner.is_out then return nil end
  local now = cpu.now
  if cpu.crush_until and now >= cpu.crush_until + Tuning.cpu_crush_rest then
    cpu.crush_until, cpu.crush_spot = nil, nil
  end
  local is_new = not cpu.crush_until
  if not is_new and now > cpu.crush_until then return nil end
  if is_new or cpu.crush_spot then
    local spot = step_in(cpu)
    if spot then
      cpu.crush_until, cpu.crush_spot = cpu.crush_until or now + STEP_TIME, spot
      return { spot = spot }
    end
    -- The Crush comes as the body gets there, so no Turn may take it away again before.
    if not is_new then return cpu.me.is_moving and cpu.crush_spot:is_same(cpu.me) and {} or nil end
  end
  local spot = wall(cpu)
  if not spot then return nil end
  cpu.crush_until = cpu.crush_until or now + spot.seconds + Tuning.cpu_crush_time
  return { spot = spot }
end

return Crush
