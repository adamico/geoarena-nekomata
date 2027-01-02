-- The Ghost, which comes for you when you stay too long after the Goal. It slides
-- along a row or a column until it is level with where you were, pauses, and slides
-- again, faster each time. Nothing on the board stops it, so it isn't one of the
-- Monsters in round.lua: only its touch matters.

local Tuning = require("src.tuning")

local Ghost = { kind = "ghost" }
Ghost.__index = Ghost

-- `player` is whom it is after: each has their own.
function Ghost.new(x, y, player)
  return setmetatable({
    player = player,
    x = x, y = y,
    mood = "pausing", -- or "sliding"
    wait = Tuning.ghost_pause,
    slides = 0, -- how many it has begun
    from_x = x, from_y = y, -- where this slide began...
    to_x = x, to_y = y, -- ...and where it ends
  }, Ghost)
end

-- These three are its rules, for the CPU Partner too: see cpu_ghost.lua.

-- How fast it is on a slide, the first or a later one.
function Ghost.speed(slides)
  return Tuning.ghost_speed + Tuning.ghost_speed_up * math.max(0, slides - 1)
end

-- How long it pauses after so many slides.
function Ghost.pause(slides)
  return math.max(Tuning.ghost_shortest_pause, Tuning.ghost_pause - Tuning.ghost_pause_cut * slides)
end

-- Where a slide from (from_x, from_y) ends if it aims at (x, y): it goes along the axis on which that is farther away.
function Ghost.slide_end(from_x, from_y, x, y)
  if math.abs(x - from_x) >= math.abs(y - from_y) then return x, from_y end
  return from_x, y
end

function Ghost:start_pause()
  self.mood = "pausing"
  self.wait = Ghost.pause(self.slides)
end

function Ghost:slide_towards(x, y)
  if x == self.x and y == self.y then return self:start_pause() end
  self.mood = "sliding"
  self.slides = self.slides + 1
  self.from_x, self.from_y = self.x, self.y
  self.to_x, self.to_y = Ghost.slide_end(self.x, self.y, x, y)
end

-- (x, y) is where you are now, which it only looks at when a pause ends.
function Ghost:update(dt, x, y)
  if self.mood == "pausing" then
    self.wait = self.wait - dt
    if self.wait <= 0 then self:slide_towards(x, y) end
    return
  end
  local step = Ghost.speed(self.slides) * dt
  self.x, self.y = util.approach(self.x, self.to_x, step), util.approach(self.y, self.to_y, step)
  if self.x == self.to_x and self.y == self.to_y then self:start_pause() end
end

return Ghost
