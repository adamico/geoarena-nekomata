-- The Blighter: walks from cell to cell, over your Ground if that is near, leaves a trail of Blight
-- and lays its eggs on it. Its larvae come for you, but it never does: it runs from your Noise and from you, also when you are Hidden. Its way
-- ends in a corner, where you can catch it. The Board it is on has to have `hearts`.
-- Positions are in cells from the board's top left corner.

local Egg = require("src.egg")
local Search = require("src.search")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Blighter = {
  kind = "blighter", on_grid = true, is_harmless = true, is_in_cell = Walker.is_in_cell,
  first_pause = Tuning.blighter_first_break, pause = Tuning.blighter_break,
}
Blighter.__index = Blighter

-- The four sides, in another order each time.
local function shuffled_sides()
  local sides = {}
  for _, side in ipairs(Walker.SIDES) do table.insert(sides, math.random(#sides + 1), side) end
  return sides
end

local function is_scared(blighter, round)
  if blighter.flash > 0 or Walker.hears(blighter, round) then return true end -- or just shot
  for _, player in ipairs(round:players_inside()) do
    for _, cell in ipairs(player:cells()) do
      if util.vec_dist(blighter, { x = cell.x - 0.5, y = cell.y - 0.5 }) <= Tuning.blighter_sight then return true end
    end
  end
  return false
end

-- The first step of the way to the nearest cell it can turn into Blight. Your ground counts as
-- nearer than it is. Nil if there is none.
local function step_to_food(blighter, round)
  local least, step = math.huge, nil
  Search.spread({ x = blighter.goal_x, y = blighter.goal_y }, function(x, y)
    return Walker.can_enter(blighter, round, x, y)
  end, function(spot)
    if spot.steps - Tuning.blighter_taste >= least then return true end -- no better one can follow
    if not spot.first or not round:may_blight(spot.x, spot.y) then return false end
    local cost = spot.steps - (round:is_ground_at(spot.x, spot.y) and Tuning.blighter_taste or 0)
    if cost < least then least, step = cost, spot.first end
    return false
  end, shuffled_sides())
  return step
end

-- The step that takes it farthest from the nearest of you, as you would have to walk, and over your Ground if
-- it can choose. Nil in a corner, where every step brings it closer.
local function step_away(blighter, round)
  local steps_to = {} -- each cell, from the nearest of you
  local function key(x, y) return y * 1000 + x end
  for _, player in ipairs(round:players_inside()) do
    local start = { x = player.x - 0.5, y = player.y - 0.5 }
    Search.spread(start, function(x, y) return round:is_open_at(x, y) end, function(spot)
      local place = key(spot.x, spot.y)
      steps_to[place] = math.min(spot.steps, steps_to[place] or math.huge)
    end)
  end
  local function worth(x, y)
    local steps = steps_to[key(x, y)] or 0
    return steps + (round:is_ground_at(x, y) and 0.5 or 0)
  end
  local here = steps_to[key(blighter.goal_x, blighter.goal_y)] or 0
  local most, best = here + 1, nil
  for _, side in ipairs(shuffled_sides()) do
    local x, y = blighter.goal_x + side[1], blighter.goal_y + side[2]
    if Walker.can_enter(blighter, round, x, y) and worth(x, y) >= most then
      most, best = worth(x, y) + 0.1, side -- the first of two as good
    end
  end
  return best
end

local function has_room_to_lay(round)
  local larvae = 0
  for _, monster in ipairs(round.monsters) do
    larvae = larvae + (monster.kind == "larva" and 1 or monster.kind == "egg" and Tuning.brood or 0)
  end
  return larvae + Tuning.brood <= Tuning.most_larvae
end

-- The cell it has just left becomes Blight, now and then with an egg on it.
local function leave_trail(blighter, round)
  local x, y = Walker.centre_of(blighter.x), Walker.centre_of(blighter.y)
  if x == blighter.on_x and y == blighter.on_y then return end
  if round:leave_blight(blighter, blighter.on_x, blighter.on_y) and blighter.lay_wait <= 0 and has_room_to_lay(round) then
    blighter.lay_wait = Tuning.lay_interval
    table.insert(round.monsters, Egg.new(blighter.on_x, blighter.on_y))
    round:emit("laid", blighter.on_x, blighter.on_y)
  end
  blighter.on_x, blighter.on_y = x, y
end

local moods = util.state_machine({
  roaming = {
    update = function(blighter, dt, round)
      if is_scared(blighter, round) then return "fleeing" end
      local speed = round:is_blight_at(blighter.x, blighter.y) and Tuning.blighter_hurry_speed or Tuning.blighter_speed
      if not Walker.advance(blighter, dt, speed) then return end
      local step = step_to_food(blighter, round)
      if step then
        Walker.step_towards(blighter, step[1], step[2])
      else
        Walker.wander(blighter, round)
      end
    end,
  },
  fleeing = {
    enter = function(blighter) blighter.calm, blighter.wait = Tuning.blighter_calm, 0 end,
    update = function(blighter, dt, round)
      blighter.calm = is_scared(blighter, round) and Tuning.blighter_calm or blighter.calm - dt
      if not Walker.advance(blighter, dt, Tuning.blighter_flee_speed) then return end
      if blighter.calm <= 0 then return "roaming" end
      local step = step_away(blighter, round)
      if not step then
        blighter.wait = Tuning.blighter_fright
        return
      end
      -- Cornered, it takes a moment to see that there is a way out again.
      blighter.wait = blighter.wait - dt
      if blighter.wait <= 0 then Walker.step_towards(blighter, step[1], step[2]) end
    end,
  },
}, { field = "mood" })

function Blighter.new(x, y)
  x, y = Walker.centre_of(x), Walker.centre_of(y)
  local blighter = setmetatable({
    x = x, y = y,
    goal_x = x, goal_y = y,
    on_x = x, on_y = y, -- the middle of the cell it is on
    dx = 1, dy = 0, angle = 0,
    toughness = Tuning.blighter_toughness,
    flash = 0,
    lay_wait = 0, -- until it can lay its next egg
  }, Blighter)
  moods:change(blighter, "roaming")
  return blighter
end

function Blighter:bounce(nx, ny, round, thrower)
  Walker.throw_back(self, nx, ny, round, thrower)
end

function Blighter:update(dt, round)
  self.lay_wait = self.lay_wait - dt
  moods:update(self, dt, round)
  self.flash = math.max(0, self.flash - dt)
  leave_trail(self, round)
end

return Blighter
