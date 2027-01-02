-- The Dasher: wanders from cell to cell like you do. When it hears a Capture, or
-- sees you in front of it, it lines up with you, shows the line it will take,
-- then rushes along it to the wall, the rim of a pit or a Boss. It never changes
-- course, so you step aside.
-- Positions are in cells from the board's top left corner.

local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Dasher = { kind = "dasher", on_grid = true, is_in_cell = Walker.is_in_cell }
Dasher.__index = Dasher

local function sign(n) return n > 0 and 1 or n < 0 and -1 or 0 end

-- One step closer to being in line, the shorter way unless a Monster is on it.
-- With one on both, it goes ahead anyway: overlapping beats waiting for ever.
-- Around a pit it goes the other way. Returns false if there is a pit on both.
local function step_into_line(dasher, round, dx, dy)
  local across, down = { sign(dx), 0 }, { 0, sign(dy) }
  local first, second = across, down
  if math.abs(dx) >= math.abs(dy) then first, second = down, across end
  local step = first
  local first_open = round:is_open_at(dasher.goal_x + first[1], dasher.goal_y + first[2])
  local second_open = round:is_open_at(dasher.goal_x + second[1], dasher.goal_y + second[2])
  if not first_open and not second_open then return false end
  if not first_open then
    step = second
  elseif second_open and Walker.is_taken(dasher, round, dasher.goal_x + first[1], dasher.goal_y + first[2])
    and not Walker.is_taken(dasher, round, dasher.goal_x + second[1], dasher.goal_y + second[2]) then
    step = second
  end
  Walker.step_towards(dasher, step[1], step[2])
  return true
end

-- Where a dash would end: the middle of the last cell before the wall or a pit
-- that no other Dasher has.
function Dasher.dash_end(dasher, round)
  local start_x, start_y = dasher.goal_x, dasher.goal_y
  local x, y = start_x, start_y
  while round:is_open_at(x + dasher.dx, y + dasher.dy) do x, y = x + dasher.dx, y + dasher.dy end
  while (x ~= start_x or y ~= start_y) and Walker.is_taken(dasher, round, x, y) do x, y = x - dasher.dx, y - dasher.dy end
  return x, y
end

-- Is the middle of that cell in front of it, and near enough?
local function in_view(dasher, x, y)
  local dx, dy = x - dasher.x, y - dasher.y
  local distance = math.sqrt(dx * dx + dy * dy)
  if distance > Tuning.dasher_sight then return false end
  return dx * dasher.dx + dy * dasher.dy >= distance * math.cos(math.rad(Tuning.dasher_view / 2))
end

local function sees(dasher, player, board)
  if player:is_given_away(board) then return true end
  if player:is_hidden(board) then return false end
  for _, cell in ipairs(player:cells()) do
    if in_view(dasher, cell.x - 0.5, cell.y - 0.5) then return true end
  end
  return false
end

-- If it sees or hears the player it is after, remember the cell of their body that is
-- easiest to line up with. Without one, it goes after the nearest it notices.
local function notices(dasher, round)
  local player = round:nearest_player(dasher.x, dasher.y, function(player, distance)
    return (not dasher.prey or player == dasher.prey)
      and (player:is_heard_at(distance) or sees(dasher, player, round.board))
  end)
  if not player then return false end
  dasher.prey = player
  local easiest = math.huge
  for _, cell in ipairs(player:cells()) do
    local dx, dy = math.abs(cell.x - 0.5 - dasher.goal_x), math.abs(cell.y - 0.5 - dasher.goal_y)
    if math.min(dx, dy) < easiest then
      easiest = math.min(dx, dy)
      dasher.target_x, dasher.target_y = cell.x - 0.5, cell.y - 0.5
    end
  end
  return true
end

local moods = util.state_machine({
  roaming = {
    enter = function(dasher) dasher.prey, dasher.wait = nil, Tuning.dasher_pause end,
    update = function(dasher, dt, round)
      if notices(dasher, round) then return "lining_up" end
      if not Walker.advance(dasher, dt, Tuning.dasher_speed) then return end
      dasher.wait = dasher.wait - dt
      if dasher.wait > 0 then return end
      dasher.wait = Tuning.dasher_pause
      Walker.wander(dasher, round)
    end,
  },
  lining_up = {
    update = function(dasher, dt, round)
      notices(dasher, round)
      if dasher.prey and dasher.prey.is_out then return "roaming" end
      if not Walker.advance(dasher, dt, Tuning.dasher_speed) then return end
      local dx, dy = dasher.target_x - dasher.x, dasher.target_y - dasher.y
      if dx == 0 and dy == 0 then return "roaming" end -- on the very spot, and nobody is there
      if dx == 0 or dy == 0 then
        Walker.face(dasher, sign(dx), sign(dy))
        return "aiming"
      end
      if not step_into_line(dasher, round, dx, dy) then
        Walker.wander(dasher, round) -- so that it tries again from another cell
        return "roaming"
      end
    end,
  },
  -- Standing still, its line already fixed: this is your time to step aside.
  aiming = {
    enter = function(dasher) dasher.wait = Tuning.dasher_warning end,
    update = function(dasher, dt, round)
      dasher.wait = dasher.wait - dt
      if dasher.wait > 0 then return end
      dasher.goal_x, dasher.goal_y = dasher:dash_end(round)
      return "dashing"
    end,
  },
  dashing = {
    update = function(dasher, dt)
      if Walker.advance(dasher, dt, Tuning.dasher_dash_speed) then return "resting" end
    end,
  },
  -- Deaf and blind until it has caught its breath, after a dash or a bounce.
  resting = {
    enter = function(dasher) dasher.wait = Tuning.dasher_rest end,
    update = function(dasher, dt)
      Walker.advance(dasher, dt, Tuning.dasher_bounce_speed)
      dasher.wait = dasher.wait - dt
      if dasher.wait <= 0 then return "roaming" end
    end,
  },
}, { field = "mood" })

function Dasher.new(x, y)
  x, y = Walker.centre_of(x), Walker.centre_of(y)
  local dasher = setmetatable({
    x = x, y = y,
    goal_x = x, goal_y = y, -- the middle of the cell it is on or heading for
    dx = 1, dy = 0, angle = 0,
    toughness = Tuning.dasher_toughness,
    flash = 0,
  }, Dasher)
  moods:change(dasher, "roaming")
  return dasher
end

-- Thrown back from your body in the direction (nx, ny), a unit vector. It loses its
-- dash, and has to rest.
function Dasher:bounce(nx, ny, round, thrower)
  Walker.throw_back(self, nx, ny, round, thrower)
  moods:change(self, "resting")
end

function Dasher:update(dt, round)
  self.flash = math.max(0, self.flash - dt)
  moods:update(self, dt, round)
end

return Dasher
