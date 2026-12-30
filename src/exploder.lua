-- The Exploder: walks slowly from cell to cell, and to any Noise it hears. Near the spot it
-- stops and swells, and then the floor falls under it and around it, and takes it along.
-- Destroying it first saves the floor. The Board it is on has to have a `collapse`.
-- Positions are in cells from the board's top left corner.

local Search = require("src.search")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Exploder = { kind = "exploder", on_grid = true, is_in_cell = Walker.is_in_cell }
Exploder.__index = Exploder

local REACH = Tuning.exploder_reach

-- Remember the cell of that player's body that is nearest to it.
local function target(exploder, player)
  local nearest = math.huge
  for _, cell in ipairs(player:cells()) do
    local distance = util.vec_dist(exploder, { x = cell.x - 0.5, y = cell.y - 0.5 })
    if distance < nearest then
      nearest, exploder.target_x, exploder.target_y = distance, cell.x - 0.5, cell.y - 0.5
    end
  end
end

-- Does it hear somebody, or does Blight give them away? Then it remembers where the nearest is.
local function listen(exploder, round)
  local player = round:nearest_player(exploder.x, exploder.y, function(player, distance)
    return player:is_heard_at(distance) or player:is_given_away(round.board)
  end)
  if not player then return false end
  target(exploder, player)
  return true
end

local function is_near(exploder)
  return math.abs(exploder.target_x - exploder.x) <= REACH and math.abs(exploder.target_y - exploder.y) <= REACH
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

local moods = util.state_machine({
  roaming = {
    enter = function(exploder) exploder.wait = Tuning.exploder_pause end,
    update = function(exploder, dt, round)
      if listen(exploder, round) then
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
  -- On its way to where it heard you. Where the floor may not fall, as on the last bridge
  -- that stands, it comes closer, waits a while and gives up.
  coming = {
    enter = function(exploder) exploder.wait = Tuning.exploder_patience end,
    update = function(exploder, dt, round)
      listen(exploder, round)
      if not Walker.advance(exploder, dt, Tuning.exploder_speed) then return end
      if is_near(exploder) then
        exploder.fall = round.collapse:shake_for(exploder, patch_under(exploder, round.board), Tuning.exploder_swell)
        if exploder.fall then
          round:emit("swelled", exploder.x, exploder.y)
          return "swelling"
        end
      end
      local step = next_step(exploder, round)
      if step then
        Walker.step_towards(exploder, step[1], step[2])
        return
      end
      exploder.wait = exploder.wait - dt
      if exploder.wait <= 0 then return "roaming" end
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
    fall = nil, -- of the floor under it, once it swells: see collapse.lua
  }, Exploder)
  moods:change(exploder, "roaming")
  return exploder
end

-- A shot gives away where its `shooter` is, also from out of earshot.
function Exploder:struck(round, shooter)
  if self.mood ~= "roaming" and self.mood ~= "coming" then return end
  if self.mood == "roaming" then
    round:emit("heard", self.x, self.y)
    moods:change(self, "coming")
  end
  target(self, shooter)
end

-- Only destroying it stops the swelling.
function Exploder:bounce(nx, ny, round, thrower)
  Walker.throw_back(self, nx, ny, round, thrower)
  if self.mood ~= "swelling" then moods:change(self, "resting") end
end

function Exploder:update(dt, round)
  self.flash = math.max(0, self.flash - dt)
  moods:update(self, dt, round)
end

return Exploder
