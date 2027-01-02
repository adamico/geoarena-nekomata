-- The CPU Partner fills the shadow of the Stomper with you. It works out who could Capture which of the Cells that are
-- missing, one body after the other: you those next to you, and itself those farthest from you. Only if that is done
-- in time it goes there, and it works it out again for every decision. So it gives up as soon as you leave, or are too
-- slow, and cpu_escape.lua takes it out. It is done in time if both can start their last Capture while the CPU
-- could still get away: from then on it can see that the shadow will be filled.
--
-- Fill.update leaves, for all others:
--   cpu.fill       its plan to fill the shadow, or nil
--   cpu.fill_news  "goes" in the decision in which it begins with that, "gives_up" in the one in which it gives up
--                  though the shadow isn't filled, or nil

local Cells = require("src.cells")
local Escape = require("src.cpu_escape")
local Forms = require("src.forms")
local Tuning = require("src.tuning")

local Fill = {}

local SPARE = 0.1 -- seconds it wants to have left for each thing that must be done in time
local DARE = 0.6 -- how sure it wants to be that no Monster comes first, from 0 to 1. With few Lives it is sure
local MOST_TRIES = 6 -- with how many Cells it tries to begin
local COMING = 0.5 -- for so long after a step towards the shadow you are on your way there

local function steps_between(a, b) return math.abs(a.x - b.x) + math.abs(a.y - b.y) end

local function steps_to_any(cell, others)
  local nearest = math.huge
  for _, other in ipairs(others) do nearest = math.min(nearest, steps_between(cell, other)) end
  return nearest
end

-- The steps from a body on these `cells` to the nearest of the `others`.
local function steps_from(cells, others)
  local nearest = math.huge
  for _, cell in ipairs(cells) do nearest = math.min(nearest, steps_to_any(cell, others)) end
  return nearest
end

-- The Cells below the shadow that aren't Ground yet, or nil if one of them can't be Captured.
local function missing_cells(view)
  local missing = {}
  for _, cell in ipairs(view.boss.cells) do
    if view:is_free(cell.x, cell.y) then
      table.insert(missing, cell)
    elseif not view:is_ground(cell.x, cell.y) then
      return nil
    end
  end
  return missing
end

-- Are you there to help: on one of the `missing` Cells, below the shadow and not on your way out, or coming?
local function do_you_help(cpu, missing)
  local you, known = cpu.view.partner, cpu.your_way or {}
  if you.is_out then return false end
  local steps = steps_from(you.cells, missing)
  local before = known.cells and steps_from(known.cells, missing) or steps
  local way = { cells = you.cells, comes = known.comes, moved_at = known.moved_at or -math.huge }
  if steps ~= before then way.comes, way.moved_at = steps < before, cpu.now end
  cpu.your_way = way
  if steps == 0 then return true end
  if steps_from(you.cells, cpu.view.boss.cells) == 0 then return way.comes ~= false end
  return way.comes == true and cpu.now - way.moved_at <= COMING
end

-- Somebody who Captures: where they are, and when they can begin with the next one.
local function worker(body, speed, capture_time)
  return {
    x = body.x, y = body.y, size = body.size, rotation = body.rotation, cells = body.cells,
    speed = speed, capture_time = capture_time, free_at = 0, started = 0,
  }
end

-- How long it takes to Capture the Cells that are left on those `cells`.
local function time_for(view, cells, capture_time)
  return (1 - view:progress_of(view:free_among(cells))) * capture_time
end

-- The best place for that `who` to Capture the Cell `goal`: with most of the `missing` ones, and then the nearest.
-- `way(x, y, rotation)` returns the seconds to there, or nil if there is none, and its spot.
local function place_for(view, who, goal, missing, way)
  local best, most, soonest = nil, 0, math.huge
  local is_missing = {}
  for _, cell in ipairs(missing) do is_missing[view:index(cell.x, cell.y)] = true end
  for rotation = 0, Forms.can_turn(who.size) and 3 or 0 do
    for _, offset in ipairs(Forms.cells(who.size, rotation, 0, 0)) do
      local x, y = goal.x - offset.x, goal.y - offset.y
      local cells, count = Forms.cells(who.size, rotation, x, y), 0
      if view:has_all(cells) and view:has_floor(x, y) then
        for _, cell in ipairs(cells) do
          if is_missing[view:index(cell.x, cell.y)] then count = count + 1 end
        end
        local seconds, spot
        if count >= most then seconds, spot = way(x, y, rotation) end
        if seconds and (count > most or seconds < soonest) then
          best, most, soonest = { x = x, y = y, rotation = rotation, cells = cells, spot = spot }, count, seconds
        end
      end
    end
  end
  return best, soonest
end

-- That `who` Captures there next, and what they get isn't missing any more.
local function work(view, who, place, seconds, missing)
  who.x, who.y, who.rotation, who.cells = place.x, place.y, place.rotation, place.cells
  who.started = who.free_at + seconds
  who.free_at = who.started + time_for(view, place.cells, who.capture_time)
  local left = {}
  for _, cell in ipairs(missing) do
    if not Cells.has(place.cells, cell.x, cell.y) then table.insert(left, cell) end
  end
  return left
end

-- The `missing` Cells as goals, the one with the lowest `order(cell)` first.
local function sorted(missing, order)
  local goals = {}
  for i, cell in ipairs(missing) do goals[i] = { x = cell.x, y = cell.y, order = order(cell), number = i } end
  table.sort(goals, function(a, b)
    if a.order ~= b.order then return a.order < b.order end
    return a.number < b.number
  end)
  return goals
end

-- The ways to later Captures, where nobody can know yet what is in between.
local function straight_way(who)
  return function(x, y) return steps_between(who, { x = x, y = y }) / who.speed end
end

-- The places where the CPU could begin now, as a function for `place_for`: no Monster may come before it is done.
local function first_way(cpu, missing, is_careful)
  local view, me, spots, tested = cpu.view, cpu.me, {}, {}
  local care = is_careful and 1 or DARE
  local goals, time = {}, cpu.dangers.stomp.stomp_in
  for _, cell in ipairs(missing) do goals[view:index(cell.x, cell.y)] = true end
  cpu:spread(function(spot)
    for _, i in ipairs(spot:indices()) do
      if goals[i] then spots[view:index(spot.x, spot.y) * 4 + spot.rotation] = spot end
    end
    return spot.effort > time -- the rest is too far, or too dangerous
  end)
  local function is_fine(spot)
    local needed = spot.seconds + time_for(view, spot:cells(), me.capture_time) + SPARE
    if is_careful and cpu.dangers:seconds_to_stomp(spot) < needed then return false end
    if cpu.dangers:seconds_beside_ghost(spot:cells(), me.noise) < needed * care then return false end
    return Escape.can_pass(cpu, spot, care) and cpu.dangers.ghost:seconds_to(spot, needed) >= needed
  end
  return function(x, y, rotation)
    local spot = spots[view:index(x, y) * 4 + rotation]
    if not spot then return nil end
    if tested[spot] == nil then tested[spot] = is_fine(spot) end
    if tested[spot] then return spot.seconds, spot end
    return nil
  end
end

-- The next Capture of that `who`, who takes the Cell with the lowest `order(cell)`. Returns what is missing then,
-- or nil.
local function go_on(view, who, missing, order)
  -- What will be in between, nobody knows.
  local function way(x, y) return steps_between(who, { x = x, y = y }) / who.speed end
  local place, seconds = place_for(view, who, sorted(missing, order)[1], missing, way)
  return place and work(view, who, place, seconds, missing)
end

-- You as a worker, and what is missing once you have Captured where you are.
local function your_work(view, missing)
  local you = view.partner
  local helper = worker(you, Tuning.by_rank(Tuning.speed, you.ranks.speed),
    Tuning.capture_seconds(you.size, you.ranks.capture))
  if steps_from(you.cells, missing) == 0 then
    missing = work(view, helper, helper, 0, missing)
    helper.free_at = view:your_capture_left() or helper.free_at
  end
  return helper, missing
end

-- Can the `missing` Cells be filled in time if the CPU begins at the place `first`? `you` is nil if it can't count on
-- you. Then it takes the nearest next, and else those farthest from you.
local function works_out(cpu, missing, you, first)
  local view, stomp = cpu.view, cpu.dangers.stomp
  local latest = stomp.stomp_in - stomp.IN_TIME - SPARE
  local me = worker(cpu.me, cpu.me.speed, cpu.me.capture_time)
  local helper
  if you then helper, missing = your_work(view, missing) end
  missing = work(view, me, first, first.seconds, missing)
  while missing and #missing > 0 and math.max(me.free_at, helper and helper.free_at or 0) <= latest do
    local who = helper and helper.free_at < me.free_at and helper or me
    local is_far = helper and who == me
    missing = go_on(view, who, missing, function(cell)
      return is_far and -steps_to_any(cell, you.cells) or steps_to_any(cell, who.cells)
    end)
  end
  if not missing or math.max(me.free_at, helper and helper.free_at or 0) > latest then return false end
  local way_out = stomp:time_to_clear(me.cells) + Tuning.cpu_stomp_headroom
  if cpu:is_careful() then return me.free_at + way_out <= stomp.stomp_in end
  local seen = helper and helper.started > 0 and helper.started + Tuning.cpu_reaction or 0
  return math.max(me.started, seen) + way_out + SPARE <= stomp.stomp_in
end

-- Are you on all that is `missing`, with enough time for it? Then there is nothing for the CPU to do.
local function do_you_end_it(cpu, missing)
  local view, you, stomp = cpu.view, cpu.view.partner, cpu.dangers.stomp
  for _, cell in ipairs(missing) do
    if not Cells.has(you.cells, cell.x, cell.y) then return false end
  end
  local time = time_for(view, you.cells, Tuning.capture_seconds(you.size, you.ranks.capture))
  return time + SPARE <= stomp.stomp_in - stomp.IN_TIME
end

-- Could the two fill so many Cells at all? This spares it the search for a way most of the time.
local function is_hopeless(cpu, count, you)
  local function most(body, capture_time) -- one that was begun may be nearly done
    return #body.cells * (cpu.dangers.stomp.stomp_in // capture_time + (body.capturing and 1 or 0))
  end
  local yours = you and most(you, Tuning.capture_seconds(you.size, you.ranks.capture)) or 0
  return count > most(cpu.me, cpu.me.capture_time) + yours
end

-- Where the CPU Captures now or is going already, as a place to begin, or nil.
local function begun(cpu, missing, way)
  local me, target = cpu.me, cpu.last_fill
  if me.capture_left and steps_from(me.cells, missing) == 0 then
    return { x = me.x, y = me.y, rotation = me.rotation, cells = me.cells, seconds = 0 }
  end
  if not target or target.size ~= me.size or steps_from(target:cells(), missing) > 0 then return nil end
  local seconds, spot = way(target.x, target.y, target.rotation)
  return seconds and { x = spot.x, y = spot.y, rotation = spot.rotation, cells = spot:cells(), spot = spot,
    seconds = seconds }
end

-- A place to begin from which the two of you fill them in time, or the CPU alone if `you` is nil. Together it only
-- begins with the Cells on the far side from you.
local function beginning(cpu, missing, you, way)
  local near = you and you.cells or cpu.me.cells
  local goals = sorted(missing, function(cell) return (you and -1 or 1) * steps_to_any(cell, near) end)
  for i, goal in ipairs(goals) do
    if i > MOST_TRIES or you and goal.order > goals[1].order / 2 then return nil end
    local place, seconds = place_for(cpu.view, cpu.me, goal, missing, way)
    if place then
      place.seconds = seconds
      if works_out(cpu, missing, you, place) then return place end
    end
  end
  return nil
end

-- Its plan, or nil. The second value is true if it only has none because you end it yourself.
local function find(cpu)
  local view, me = cpu.view, cpu.me
  if not cpu:may_work_on_boss() then return nil end
  if view.boss.is_armored and steps_from(me.cells, view.boss.cells) > Tuning.cpu_fill_near then return nil end
  local missing = missing_cells(view)
  if not missing or #missing == 0 then return nil end
  local you = view.partner
  local helps = do_you_help(cpu, missing)
  if helps and do_you_end_it(cpu, missing) then return nil, true end
  helps = helps and not cpu:is_careful()
  if is_hopeless(cpu, #missing, helps and you) then return nil end
  local way = first_way(cpu, missing, cpu:is_careful())
  local first = begun(cpu, missing, way)
  local tries = helps and { you } or {}
  -- Alone it can't get to where you are.
  if you.is_out or steps_from(you.cells, missing) > 0 then table.insert(tries, false) end
  for _, helper in ipairs(tries) do
    local goes_on = first and works_out(cpu, missing, helper or nil, first)
    local place = goes_on and first or beginning(cpu, missing, helper or nil, way)
    if place then return { spot = place.spot, hold = true } end
  end
  return nil
end

function Fill.update(cpu)
  local stomp, was_filling = cpu.dangers.stomp, cpu.is_filling
  if not stomp or not stomp.stomp_in then
    cpu.last_fill, cpu.your_way, cpu.is_filling = nil, nil, nil
    return
  end
  -- Once the last Captures are under way it only has to end its own.
  if stomp.is_filled then
    cpu.fill = cpu.me.capture_left and { hold = true } or nil
    return
  end
  local is_yours
  cpu.fill, is_yours = find(cpu)
  cpu.last_fill = cpu.fill and (cpu.fill.spot or cpu.last_fill)
  cpu.is_filling = cpu.fill ~= nil
  if cpu.fill and not was_filling then cpu.fill_news = "goes" end
  if was_filling and not cpu.fill and not is_yours then cpu.fill_news = "gives_up" end
end

-- Could you still fill the shadow before the Stomp, without the CPU?
function Fill.can_you_end_it(cpu)
  local missing = missing_cells(cpu.view)
  if not missing then return false end
  local latest, you = cpu.dangers.stomp.stomp_in - SPARE, nil
  you, missing = your_work(cpu.view, missing)
  while missing and #missing > 0 and you.free_at <= latest do
    missing = go_on(cpu.view, you, missing, function(cell) return steps_to_any(cell, you.cells) end)
  end
  return missing ~= nil and you.free_at <= latest
end

function Fill.choose(cpu) return cpu.fill end

return Fill
