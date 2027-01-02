-- The CPU Partner and the gaps in your Ground, while the Armor of the Stomper is open. A gap is an area of the Stomper's
-- size that is all yours but for a few Cells: one that you can fill once the shadow is there. It leaves them to you.
-- While you don't Capture it calls the Stomper to one, by Capturing where the Stomper hears it and goes for that
-- area. Some Cells of the gap are always left. One that has Ground all around stays as you made it.
--
-- Call.update leaves `cpu.gaps` for cpu_capture.lua: the missing Cells of all gaps, by index, or nil while the Armor is
-- closed or a shadow shows. `cpu.areas` and `cpu.called_at` are only for here.

local Cells = require("src.cells")
local Escape = require("src.cpu_escape")
local Shards = require("src.cpu_shards")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Call = {}

local CARE = 1 -- how sure it wants to be that nothing comes, from 0 to 1
local IN_TIME = 0.2 -- how long before the Stomper leaps off it wants to begin
local EARSHOT = 1 -- how many cells closer than its Noise reaches it wants to be: the Stomper hops around

local function count(cells)
  local result = 0
  for _ in pairs(cells) do result = result + 1 end
  return result
end

-- All areas where no Cell is Cracked, by the index of their top left cell: { x, y, missing = by index }
local function find_areas(view)
  local areas, side = {}, view.boss.side
  local function missing_in(x, y)
    local missing = {}
    for cy = y, y + side - 1 do
      for cx = x, x + side - 1 do
        if view:is_free(cx, cy) then
          missing[view:index(cx, cy)] = true
        elseif not view:is_ground(cx, cy) then
          return nil -- it can't be filled
        end
      end
    end
    return missing
  end
  for y = 1, view.rows - side + 1 do
    for x = 1, view.cols - side + 1 do
      local missing = missing_in(x, y)
      areas[view:index(x, y)] = missing and { x = x, y = y, missing = missing }
    end
  end
  return areas
end

-- How many Cells are left of that area for you, once those with these `indices` are Captured.
local function count_left(area, indices)
  local left = count(area.missing)
  for _, i in ipairs(indices) do
    if area.missing[i] then left = left - 1 end
  end
  return left
end

-- The area the Stomper goes for if it hears a Capture of the cells with these `indices`, around that `middle`: of
-- those it is in, the one with the most Ground, and then the nearest. It never goes where all is yours.
local function area_called(cpu, middle, indices)
  local view, half = cpu.view, cpu.view.boss.side / 2
  local best, highest = nil, -math.huge
  for y = math.max(1, math.ceil(middle.y + 1 - 2 * half)), math.min(view.rows, math.floor(middle.y + 1)) do
    for x = math.max(1, math.ceil(middle.x + 1 - 2 * half)), math.min(view.cols, math.floor(middle.x + 1)) do
      local area = cpu.areas[view:index(x, y)]
      local left = area and count_left(area, indices) or 0
      local away = math.abs(x - 1 + half - middle.x) + math.abs(y - 1 + half - middle.y)
      if left > 0 and -left - 0.1 * away > highest then best, highest = area, -left - 0.1 * away end
    end
  end
  return best
end

-- Does the Stomper hear a Capture of its body around that `middle`?
local function is_heard(cpu, middle)
  local boss = cpu.view.boss
  local dx = math.max(0, boss.x - 1 - middle.x, middle.x - (boss.x - 1 + boss.side))
  local dy = math.max(0, boss.y - 1 - middle.y, middle.y - (boss.y - 1 + boss.side))
  return Cells.distance(dx, dy, 0, 0) <= cpu.me.noise - EARSHOT
end

-- Is the Cell with that index in a gap that has Ground all around, with no more Cells than a gap may have?
local function is_enclosed(cpu, index)
  local view, known, found = cpu.view, { [index] = true }, { index }
  local i = 1
  while found[i] do
    local x, y = Cells.at(found[i], view.cols)
    for _, side in ipairs(Walker.SIDES) do
      local next_x, next_y = x + side[1], y + side[2]
      local next_index = view:index(next_x, next_y)
      if view:is_free(next_x, next_y) and not known[next_index] then
        if #found == Tuning.cpu_gap_cells then return false end
        known[next_index] = true
        table.insert(found, next_index)
      end
    end
    i = i + 1
  end
  return true
end

local function takes_enclosed(cpu, spot)
  for _, i in ipairs(spot:indices()) do
    if cpu.gaps[i] and is_enclosed(cpu, i) then return true end
  end
  return false
end

-- Would a Capture at that `spot` bring the Stomper to a gap?
local function calls_from(cpu, spot)
  if spot:free_count() == 0 or spot:is_in_lane() or not Shards.count(cpu, spot:indices()) then return false end
  local free = cpu.view:free_among(spot:cells()) -- without those that are Cracked
  if #free == 0 then return false end
  local middle = spot:middle()
  if not is_heard(cpu, middle) then return false end
  local area = area_called(cpu, middle, spot:indices())
  if not area or count_left(area, spot:indices()) > Tuning.cpu_gap_cells or takes_enclosed(cpu, spot) then
    return false
  end
  local time = (1 - cpu.view:progress_of(free)) * cpu.me.capture_time
  return Escape.has_time(cpu, spot, time, CARE)
end

-- How long the Stomper stays on the floor from now on. Nobody can tell once it was Stunned.
local function floor_time(cpu)
  local boss = cpu.view.boss
  if boss.was_stunned then return math.huge end
  return Tuning.stomper_landing + Tuning.stomper_roam - boss.place_age - cpu.view.age
end

-- May it call now? Not while you Capture, or are on your way to the next: then you decide where the Stomper goes.
local function is_time(cpu)
  local boss = cpu.view.boss
  if not cpu.gaps or boss.place ~= "floor" or not cpu:may_work_on_boss() then return false end
  if cpu.now - (cpu.you_captured_at or -math.huge) <= Tuning.cpu_still_capturing then return false end
  local since = cpu.now - (cpu.called_at or -math.huge)
  return since < Tuning.cpu_call_time or since >= Tuning.cpu_call_time + Tuning.cpu_call_rest
end

function Call.update(cpu)
  local boss = cpu.view.boss
  cpu.areas = nil
  if boss.is_armored or boss.place == "shadow" then return end
  cpu.areas, cpu.gaps = find_areas(cpu.view), {}
  for _, area in pairs(cpu.areas) do
    if count(area.missing) <= Tuning.cpu_gap_cells then
      for i in pairs(area.missing) do cpu.gaps[i] = true end
    end
  end
end

function Call.choose(cpu)
  if cpu.me.capture_left or not is_time(cpu) then return nil end -- it ends what it has begun first
  local time, best = floor_time(cpu) - IN_TIME, nil
  cpu:spread(function(spot)
    if spot.seconds <= time and (not best or spot:is_same(cpu.target)) and calls_from(cpu, spot) then best = spot end
    return spot.effort > math.min(time, Tuning.cpu_call_time) or best ~= nil and best:is_same(cpu.target)
  end)
  if not best then return nil end
  if cpu.now - (cpu.called_at or -math.huge) >= Tuning.cpu_call_time then cpu.called_at = cpu.now end
  return { spot = best, hold = true }
end

return Call
