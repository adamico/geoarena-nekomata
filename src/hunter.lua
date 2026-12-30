-- The Hunter: roams, runs to any noise it hears, and chases what it sees.
-- Positions are in cells from the board's top left corner.

local Board = require("src.board")
local Tuning = require("src.tuning")

local Hunter = { kind = "hunter", flies = true }
Hunter.__index = Hunter

local ARRIVED = 0.3 -- cells
local TURNS_ABOVE = 0.5 -- cells per second towards its target

local function pick_roam_target(hunter)
  hunter.target_x = math.random() * (Board.COLS - 1) + 0.5
  hunter.target_y = math.random() * (Board.ROWS - 1) + 0.5
end

local function distance_to_player(hunter, round)
  local x, y = round.player:centre()
  return math.sqrt((x - hunter.x) ^ 2 + (y - hunter.y) ^ 2), x, y
end

local function sees(hunter, round)
  if round:is_given_away() then return true end
  if round.player:is_hidden(round.board) then return false end
  return distance_to_player(hunter, round) <= Tuning.hunter_sight
end

-- Remember where the noise came from, if there is any in earshot.
local function hears(hunter, round)
  local noise = round:noise()
  if noise == 0 then return false end
  local distance, x, y = distance_to_player(hunter, round)
  if distance > noise then return false end
  hunter.target_x, hunter.target_y = x, y
  return true
end

-- Steer to the target. Returns true once there.
local function approach_target(hunter, dt, speed)
  local dx, dy = hunter.target_x - hunter.x, hunter.target_y - hunter.y
  local distance = math.sqrt(dx * dx + dy * dy)
  -- It faces the way it moves, but only while gaining on its target: a bounce
  -- throws it backwards, still facing you.
  if hunter.vx * dx + hunter.vy * dy > TURNS_ABOVE * distance then hunter.angle = math.atan(hunter.vy, hunter.vx) end
  if distance < ARRIVED then dx, dy, speed = 0, 0, 0 end
  local scale = distance > 0 and speed / distance or 0
  local change = Tuning.hunter_turn * dt
  hunter.vx = util.approach(hunter.vx, dx * scale, change)
  hunter.vy = util.approach(hunter.vy, dy * scale, change)
  hunter.x, hunter.y = hunter.x + hunter.vx * dt, hunter.y + hunter.vy * dt
  return distance < ARRIVED
end

local moods = util.state_machine({
  roaming = {
    enter = pick_roam_target,
    update = function(hunter, dt, round)
      if sees(hunter, round) then return "angry" end
      if hears(hunter, round) then return "curious" end
      -- Never head for a spot your body is on, even if it got there later.
      while round:touches_body(hunter.target_x, hunter.target_y) do pick_roam_target(hunter) end
      if approach_target(hunter, dt, Tuning.hunter_roam_speed * round:hunter_speed()) then pick_roam_target(hunter) end
    end,
  },
  -- On its way to a noise, or looking around where it lost you.
  curious = {
    enter = function(hunter) hunter.search = Tuning.hunter_search_time end,
    update = function(hunter, dt, round)
      if sees(hunter, round) then return "angry" end
      if hears(hunter, round) then hunter.search = Tuning.hunter_search_time end
      if approach_target(hunter, dt, Tuning.hunter_chase_speed * round:hunter_speed()) then
        hunter.search = hunter.search - dt
        if hunter.search <= 0 then return "roaming" end
      end
    end,
  },
  angry = {
    update = function(hunter, dt, round)
      if not sees(hunter, round) then
        -- Safe ground hides you completely: it stops where it stands.
        if round.player:is_hidden(round.board) then
          hunter.target_x, hunter.target_y = hunter.x, hunter.y
        end
        return "curious"
      end
      hunter.target_x, hunter.target_y = round.player:centre()
      approach_target(hunter, dt, Tuning.hunter_chase_speed * round:hunter_speed())
    end,
  },
}, { field = "mood" })

function Hunter.new(x, y)
  local hunter = setmetatable({ x = x, y = y, vx = 0, vy = 0, angle = 0, toughness = Tuning.hunter_toughness, flash = 0 }, Hunter)
  moods:change(hunter, "roaming")
  return hunter
end

-- Thrown back from your body in the direction (nx, ny), a unit vector.
function Hunter:bounce(nx, ny)
  local speed = math.sqrt(2 * Tuning.hunter_turn * Tuning.bounce_distance)
  self.vx, self.vy = nx * speed, ny * speed
  if self.mood == "roaming" then
    pick_roam_target(self) -- you are in the way of the old one
  elseif self.mood == "curious" then
    -- It can't get any closer, so it looks around where it lands.
    self.target_x = util.clamp(self.x + nx * Tuning.bounce_distance, 0.5, Board.COLS - 0.5)
    self.target_y = util.clamp(self.y + ny * Tuning.bounce_distance, 0.5, Board.ROWS - 0.5)
  end
end

-- A shot gives away where you are, also from out of its sight.
function Hunter:struck(round)
  if self.mood == "angry" then return end
  moods:change(self, "curious")
  self.target_x, self.target_y = round.player:centre()
end

-- It flies, so it is never in the way on the floor.
function Hunter:is_in_cell()
  return false
end

function Hunter:update(dt, round)
  self.flash = math.max(0, self.flash - dt)
  moods:update(self, dt, round)
end

return Hunter
