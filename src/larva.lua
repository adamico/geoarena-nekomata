-- The larva of a Blighter: small, quick, and never alone. It comes straight at you from anywhere,
-- also when you are Hidden, and dies with its first touch. That is a Hit only while you stand still
-- off your Ground: moving onto it, or waiting for it where you are Safe, gets rid of it without a laser.
-- Positions are in cells from the board's top left corner.

local Search = require("src.search")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Larva = {
  kind = "larva", mood = "swarming", on_grid = true, is_fragile = true, is_squashable = true,
  is_in_cell = Walker.is_in_cell,
}
Larva.__index = Larva

-- The first step of the shortest way to the nearest body, around the others. Nil if there is none.
local function step_to_body(larva, round)
  local step
  Search.spread({ x = larva.goal_x, y = larva.goal_y }, function(x, y)
    return round:is_open_at(x, y) and not Walker.is_taken(larva, round, x, y)
  end, function(spot)
    if round:is_body_on(spot.x + 0.5, spot.y + 0.5) then step = spot.first end
    return step ~= nil
  end)
  return step
end

function Larva.new(x, y)
  x, y = Walker.centre_of(x), Walker.centre_of(y)
  return setmetatable({
    x = x, y = y,
    goal_x = x, goal_y = y,
    dx = 1, dy = 0, angle = 0,
    toughness = Tuning.larva_toughness,
    flash = 0,
  }, Larva)
end

function Larva:bounce(nx, ny, round, thrower)
  Walker.throw_back(self, nx, ny, round, thrower)
end

function Larva:update(dt, round)
  self.flash = math.max(0, self.flash - dt)
  if not Walker.advance(self, dt, Tuning.larva_speed) then return end
  local step = step_to_body(self, round)
  if step then Walker.step_towards(self, step[1], step[2]) else Walker.wander(self, round) end
end

return Larva
