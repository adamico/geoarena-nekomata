-- The Ghost, which comes for you when you stay too long after the Goal. It slides
-- along a row or a column until it is level with where you were, pauses, and slides
-- again, faster each time. Nothing on the board stops it, so it isn't one of the
-- Monsters in round.lua: only its touch matters.

local Tuning = require("src.tuning")

local Ghost = { kind = "ghost" }
Ghost.__index = Ghost

function Ghost.new(x, y)
  return setmetatable({
    x = x, y = y,
    mood = "pausing", -- or "sliding"
    wait = Tuning.ghost_pause,
    slides = 0, -- how many it has begun
    from_x = x, from_y = y, -- where this slide began...
    to_x = x, to_y = y, -- ...and where it ends
  }, Ghost)
end

function Ghost:speed()
  return Tuning.ghost_speed + Tuning.ghost_speed_up * math.max(0, self.slides - 1)
end

function Ghost:pause()
  self.mood = "pausing"
  self.wait = math.max(Tuning.ghost_shortest_pause, Tuning.ghost_pause - Tuning.ghost_pause_cut * self.slides)
end

-- Aim at (x, y) along the axis on which it is farther away.
function Ghost:slide_towards(x, y)
  if x == self.x and y == self.y then return self:pause() end
  self.mood = "sliding"
  self.slides = self.slides + 1
  self.from_x, self.from_y = self.x, self.y
  self.to_x, self.to_y = self.x, self.y
  if math.abs(x - self.x) >= math.abs(y - self.y) then self.to_x = x else self.to_y = y end
end

-- (x, y) is where you are now, which it only looks at when a pause ends.
function Ghost:update(dt, x, y)
  if self.mood == "pausing" then
    self.wait = self.wait - dt
    if self.wait <= 0 then self:slide_towards(x, y) end
    return
  end
  local step = self:speed() * dt
  self.x, self.y = util.approach(self.x, self.to_x, step), util.approach(self.y, self.to_y, step)
  if self.x == self.to_x and self.y == self.to_y then self:pause() end
end

return Ghost
