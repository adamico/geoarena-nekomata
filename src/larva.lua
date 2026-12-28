-- The larva of a Blighter: small, quick, and never alone. It comes straight at you from anywhere,
-- unless you are Hidden, and dies with its first touch, also when that doesn't hurt you.
-- Positions are in cells from the board's top left corner.

local Search = require("src.search")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Larva = { kind = "larva", on_grid = true, is_fragile = true, is_in_cell = Walker.is_in_cell }
Larva.__index = Larva

local function finds_you(round)
  return round:is_given_away() or not round.player:is_hidden(round.board)
end

-- The first step of the shortest way to your body, around the others. Nil if there is none.
local function step_to_you(larva, round)
  local step
  Search.spread({ x = larva.goal_x, y = larva.goal_y }, function(x, y)
    return round:is_open_at(x, y) and not Walker.is_taken(larva, round, x, y)
  end, function(spot)
    if round.player:covers(spot.x + 0.5, spot.y + 0.5) then step = spot.first end
    return step ~= nil
  end)
  return step
end

local moods = util.state_machine({
  roaming = {
    enter = function(larva) larva.wait = Tuning.larva_pause end,
    update = function(larva, dt, round)
      if finds_you(round) then return "swarming" end
      if not Walker.advance(larva, dt, Tuning.larva_speed) then return end
      larva.wait = larva.wait - dt
      if larva.wait > 0 then return end
      larva.wait = Tuning.larva_pause
      Walker.wander(larva, round)
    end,
  },
  swarming = {
    update = function(larva, dt, round)
      if not finds_you(round) then return "roaming" end
      if not Walker.advance(larva, dt, Tuning.larva_speed) then return end
      local step = step_to_you(larva, round)
      if step then Walker.step_towards(larva, step[1], step[2]) else Walker.wander(larva, round) end
    end,
  },
}, { field = "mood" })

function Larva.new(x, y)
  x, y = Walker.centre_of(x), Walker.centre_of(y)
  local larva = setmetatable({
    x = x, y = y,
    goal_x = x, goal_y = y,
    dx = 1, dy = 0, angle = 0,
    toughness = Tuning.larva_toughness,
    flash = 0,
  }, Larva)
  moods:change(larva, "roaming")
  return larva
end

function Larva:bounce(nx, ny, round)
  Walker.throw_back(self, nx, ny, round)
end

function Larva:update(dt, round)
  self.flash = math.max(0, self.flash - dt)
  moods:update(self, dt, round)
end

return Larva
