-- The Dasher: wanders from cell to cell like you do. When it hears a Capture, or
-- sees you in front of it, it lines up with you, shows the line it will take,
-- then rushes along it to the wall, the rim of a pit or a Boss. It never changes
-- course, so you step aside.
-- Positions are in cells from the board's top left corner.

local Board = require("src.board")
local Tuning = require("src.tuning")

-- `on_grid`: other Monsters give way to it, because a nudge off its cell would
-- keep it from ever arriving. Dashers avoid one another by picking free cells.
local Dasher = { kind = "dasher", on_grid = true }
Dasher.__index = Dasher

local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

local function centre_of(position) return math.floor(position) + 0.5 end

local function sign(n) return n > 0 and 1 or n < 0 and -1 or 0 end

-- Head for the middle of the goal cell. Returns true once there.
local function advance(dasher, dt, speed)
  local dx, dy = dasher.goal_x - dasher.x, dasher.goal_y - dasher.y
  local distance, step = math.sqrt(dx * dx + dy * dy), speed * dt
  if distance <= step then
    dasher.x, dasher.y = dasher.goal_x, dasher.goal_y
    return true
  end
  dasher.x, dasher.y = dasher.x + dx / distance * step, dasher.y + dy / distance * step
  return false
end

local function face(dasher, dx, dy)
  dasher.dx, dasher.dy = dx, dy
  dasher.angle = math.atan(dy, dx)
end

local function step_towards(dasher, dx, dy)
  face(dasher, dx, dy)
  dasher.goal_x, dasher.goal_y = dasher.goal_x + dx, dasher.goal_y + dy
end

-- Is another Dasher on that cell, or on its way there?
local function is_taken(dasher, round, x, y)
  for _, other in ipairs(round.monsters) do
    if other ~= dasher and other.kind == "dasher" and other.goal_x == x and other.goal_y == y then return true end
  end
  return false
end

-- Is it in that cell, or will it be on its way to its goal?
function Dasher:is_in_cell(x, y)
  local left, right = math.min(self.x, self.goal_x), math.max(self.x, self.goal_x)
  local top, bottom = math.min(self.y, self.goal_y), math.max(self.y, self.goal_y)
  return x > left and x - 1 < right and y > top and y - 1 < bottom
end

local function wander(dasher, round)
  local open = {}
  for _, side in ipairs(SIDES) do
    local x, y = dasher.goal_x + side[1], dasher.goal_y + side[2]
    if round:is_open_at(x, y) and not round:touches_body(x, y) and not is_taken(dasher, round, x, y) then table.insert(open, side) end
  end
  if #open == 0 then return end
  local side = open[math.random(#open)]
  step_towards(dasher, side[1], side[2])
end

-- One step closer to being in line, the shorter way unless a Dasher is on it.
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
  elseif second_open and is_taken(dasher, round, dasher.goal_x + first[1], dasher.goal_y + first[2])
    and not is_taken(dasher, round, dasher.goal_x + second[1], dasher.goal_y + second[2]) then
    step = second
  end
  step_towards(dasher, step[1], step[2])
  return true
end

-- Where a dash would end: the middle of the last cell before the wall or a pit
-- that no other Dasher has.
function Dasher.dash_end(dasher, round)
  local start_x, start_y = dasher.goal_x, dasher.goal_y
  local x, y = start_x, start_y
  while round:is_open_at(x + dasher.dx, y + dasher.dy) do x, y = x + dasher.dx, y + dasher.dy end
  while (x ~= start_x or y ~= start_y) and is_taken(dasher, round, x, y) do x, y = x - dasher.dx, y - dasher.dy end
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
      if not advance(dasher, dt, Tuning.dasher_speed) then return end
      dasher.wait = dasher.wait - dt
      if dasher.wait > 0 then return end
      dasher.wait = Tuning.dasher_pause
      wander(dasher, round)
    end,
  },
  lining_up = {
    update = function(dasher, dt, round)
      notices(dasher, round)
      if dasher.prey and dasher.prey.is_out then return "roaming" end
      if not advance(dasher, dt, Tuning.dasher_speed) then return end
      local dx, dy = dasher.target_x - dasher.x, dasher.target_y - dasher.y
      if dx == 0 and dy == 0 then return "roaming" end -- on the very spot, and nobody is there
      if dx == 0 or dy == 0 then
        face(dasher, sign(dx), sign(dy))
        return "aiming"
      end
      if not step_into_line(dasher, round, dx, dy) then
        wander(dasher, round) -- so that it tries again from another cell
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
      if advance(dasher, dt, Tuning.dasher_dash_speed) then return "resting" end
    end,
  },
  -- Deaf and blind until it has caught its breath, after a dash or a bounce.
  resting = {
    enter = function(dasher) dasher.wait = Tuning.dasher_rest end,
    update = function(dasher, dt)
      advance(dasher, dt, Tuning.dasher_bounce_speed)
      dasher.wait = dasher.wait - dt
      if dasher.wait <= 0 then return "roaming" end
    end,
  },
}, { field = "mood" })

function Dasher.new(x, y)
  x, y = centre_of(x), centre_of(y)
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

-- Is there floor all the way between two spots, going straight? It looks at the
-- whole rectangle between them, so a Dasher doesn't cut the corner of a pit.
local function is_floor_between(round, x1, y1, x2, y2)
  for y = centre_of(math.min(y1, y2)), math.max(y1, y2) + 0.5 do
    for x = centre_of(math.min(x1, x2)), math.max(x1, x2) + 0.5 do
      if not round:is_open_at(x, y) then return false end
    end
  end
  return true
end

local WAY_STEP = 0.1 -- cells between the spots where its way back is checked

-- Would it run into one of two players between two spots, going straight? `thrower` doesn't
-- count: it leaves them. Alone, there is nobody else to run into.
local function is_body_between(round, thrower, x1, y1, x2, y2)
  if #round.players == 1 then return false end
  local steps = math.ceil(util.vec_dist({ x = x1, y = y1 }, { x = x2, y = y2 }) / WAY_STEP)
  for i = 1, steps do
    local part = i / steps
    for _, player in ipairs(round:touched_players(x1 + (x2 - x1) * part, y1 + (y2 - y1) * part)) do
      if player ~= thrower then return true end
    end
  end
  return false
end

-- Thrown back from your body in the direction (nx, ny), a unit vector, to the
-- nearest cell that no body is on, on this side of any pit and of your Partner. With no
-- such cell it stays in its own. It loses its dash, and has to rest. `thrower` is the
-- player who threw it, if it was one alone.
function Dasher:bounce(nx, ny, round, thrower)
  local landing = { x = self.x + nx * Tuning.bounce_distance, y = self.y + ny * Tuning.bounce_distance }
  local nearest = math.huge
  self.goal_x, self.goal_y = centre_of(self.x), centre_of(self.y)
  for y = 0.5, Board.ROWS do
    for x = 0.5, Board.COLS do
      local distance = util.vec_dist(landing, { x = x, y = y })
      if distance < nearest and not round:touches_body(x, y) and not is_taken(self, round, x, y)
        and is_floor_between(round, self.x, self.y, x, y)
        and not is_body_between(round, thrower, self.x, self.y, x, y) then
        nearest, self.goal_x, self.goal_y = distance, x, y
      end
    end
  end
  moods:change(self, "resting")
end

function Dasher:update(dt, round)
  self.flash = math.max(0, self.flash - dt)
  moods:update(self, dt, round)
end

return Dasher
