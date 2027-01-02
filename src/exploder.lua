-- The Exploder: walks slowly from cell to cell until it hears you. That lights its fuse, and it
-- runs after you, also where Hunters lose you. Beside you, or when the fuse has burnt down, it
-- stops and swells, and then the floor falls under it and around it, and takes it along.
-- Destroying it first saves the floor. The Board it is on has to have a `collapse`.
-- Positions are in cells from the board's top left corner.

local Search = require("src.search")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Exploder = { kind = "exploder", on_grid = true, is_in_cell = Walker.is_in_cell }
Exploder.__index = Exploder

local REACH = Tuning.exploder_reach

-- Head for the cell of its Prey's body that is nearest to it. Once they are out, whoever is left is its Prey.
local function target_prey(exploder, round)
  if exploder.prey.is_out then exploder.prey = round:nearest_player(exploder.x, exploder.y) end
  local nearest = math.huge
  for _, cell in ipairs(exploder.prey:cells()) do
    local distance = util.vec_dist(exploder, { x = cell.x - 0.5, y = cell.y - 0.5 })
    if distance < nearest then
      nearest, exploder.target_x, exploder.target_y = distance, cell.x - 0.5, cell.y - 0.5
    end
  end
end

-- Whoever it hears, or Blight gives away: the nearest if there are two, or nil.
local function notice(exploder, round)
  return (round:nearest_player(exploder.x, exploder.y, function(player, distance)
    return player:is_heard_at(distance) or player:is_given_away(round.board)
  end))
end

-- What would fall around the cell it is on.
local function patch_under(exploder, board)
  local x, y = math.floor(exploder.x) + 1, math.floor(exploder.y) + 1
  local left, top = math.max(1, x - REACH), math.max(1, y - REACH)
  local right, bottom = math.min(board.cols, x + REACH), math.min(board.rows, y + REACH)
  return { x = left, y = top, w = right - left + 1, h = bottom - top + 1 }
end

-- The first step of the shortest way to the cell nearest to its target that it can walk to,
-- around pits and every body. Returns nil if it is there already.
local function next_step(exploder, round)
  local nearest, best, goal = math.huge, nil, { x = exploder.target_x, y = exploder.target_y }
  Search.spread(exploder, function(x, y)
    return round:is_open_at(x, y) and not round:is_body_on(x + 0.5, y + 0.5)
  end, function(spot)
    local distance = util.vec_dist(spot, goal)
    if distance < nearest then nearest, best = distance, spot end
  end)
  return best.first
end

-- The floor under it starts to shake, if it may fall.
local function shake_floor(exploder, round)
  exploder.fall = round.collapse:shake_for(exploder, patch_under(exploder, round.board), Tuning.exploder_swell)
  if exploder.fall then round:emit("swelled", exploder.x, exploder.y) end
  return exploder.fall ~= nil
end

local function is_beside_you(exploder)
  return util.vec_dist(exploder, { x = exploder.target_x, y = exploder.target_y }) <= 1
end

local moods = util.state_machine({
  roaming = {
    enter = function(exploder) exploder.wait = Tuning.exploder_pause end,
    update = function(exploder, dt, round)
      exploder.prey = notice(exploder, round)
      if exploder.prey then
        round:emit("heard", exploder.x, exploder.y)
        return "coming"
      end
      if not Walker.advance(exploder, dt, Tuning.exploder_speed) then return end
      exploder.wait = exploder.wait - dt
      if exploder.wait > 0 then return end
      exploder.wait = Tuning.exploder_pause
      Walker.wander(exploder, round)
    end,
  },
  -- Its fuse is lit: it runs after you, wherever you are, and stops to swell beside you or
  -- when the fuse has burnt down. Where the floor may not fall, as on the last bridge that stands, it runs
  -- on for a while and then the fuse goes out. `wait` is what is left of the fuse.
  coming = {
    enter = function(exploder) exploder.wait = Tuning.exploder_fuse end,
    update = function(exploder, dt, round)
      exploder.wait = exploder.wait - dt
      target_prey(exploder, round)
      if not Walker.advance(exploder, dt, Tuning.exploder_run_speed) then return end
      if (exploder.wait <= 0 or is_beside_you(exploder)) and shake_floor(exploder, round) then return "swelling" end
      if exploder.wait <= -Tuning.exploder_patience then return "roaming" end
      local step = next_step(exploder, round)
      if step then Walker.step_towards(exploder, step[1], step[2]) end
    end,
  },
  -- Until its patch falls, which the Collapse decides. Pushed away, it swells on.
  swelling = {
    update = function(exploder, dt)
      Walker.advance(exploder, dt, Tuning.exploder_bounce_speed)
      if exploder.fall.mood == "still" then return "roaming" end -- called off
    end,
  },
  -- Deaf for a moment, after a bounce.
  resting = {
    enter = function(exploder) exploder.wait = Tuning.exploder_rest end,
    update = function(exploder, dt)
      Walker.advance(exploder, dt, Tuning.exploder_bounce_speed)
      exploder.wait = exploder.wait - dt
      if exploder.wait <= 0 then return "roaming" end
    end,
  },
}, { field = "mood" })

function Exploder.new(x, y)
  x, y = Walker.centre_of(x), Walker.centre_of(y)
  local exploder = setmetatable({
    x = x, y = y,
    goal_x = x, goal_y = y,
    dx = 1, dy = 0, angle = 0,
    toughness = Tuning.exploder_toughness,
    flash = 0,
    prey = nil, -- whose Noise or shot has lit its fuse: it runs after them
    fall = nil, -- of the floor under it, once it swells: see collapse.lua
  }, Exploder)
  moods:change(exploder, "roaming")
  return exploder
end

-- A shot lights its fuse, also from out of earshot, and its `shooter` is the Prey.
function Exploder:struck(round, shooter)
  if self.mood ~= "roaming" then return end
  self.prey = shooter
  round:emit("heard", self.x, self.y)
  moods:change(self, "coming")
end

-- It touched a body, that of the `thrower` if it was one alone. Returns true if that makes it
-- swell, and then it isn't thrown back.
function Exploder:touched(round, thrower)
  if self.mood == "swelling" or not shake_floor(self, round) then return false end
  Walker.throw_back(self, 0, 0, round, thrower)
  moods:change(self, "swelling")
  return true
end

-- Your body throws it back, but only destroying it puts its fuse out.
function Exploder:bounce(nx, ny, round, thrower)
  Walker.throw_back(self, nx, ny, round, thrower)
  if self.mood == "roaming" then moods:change(self, "resting") end
end

function Exploder:update(dt, round)
  self.flash = math.max(0, self.flash - dt)
  moods:update(self, dt, round)
end

return Exploder
