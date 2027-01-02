-- What the Monsters that walk from cell to cell have in common. Such a Monster has the
-- middle of the cell it is on or heading for in `goal_x` and `goal_y`, and `on_grid`: other
-- Monsters give way to it, because a nudge off its cell would keep it from ever arriving.
-- Those on the grid avoid one another by picking free cells.

local Board = require("src.board")
local Tuning = require("src.tuning")

local Walker = {}

Walker.SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

function Walker.centre_of(position) return math.floor(position) + 0.5 end

-- Head for the middle of the goal cell. Returns true once there.
function Walker.advance(monster, dt, speed)
  local dx, dy = monster.goal_x - monster.x, monster.goal_y - monster.y
  local distance, step = math.sqrt(dx * dx + dy * dy), speed * dt
  if distance <= step then
    monster.x, monster.y = monster.goal_x, monster.goal_y
    return true
  end
  monster.x, monster.y = monster.x + dx / distance * step, monster.y + dy / distance * step
  return false
end

function Walker.face(monster, dx, dy)
  monster.dx, monster.dy = dx, dy
  monster.angle = math.atan(dy, dx)
end

function Walker.step_towards(monster, dx, dy)
  Walker.face(monster, dx, dy)
  monster.goal_x, monster.goal_y = monster.goal_x + dx, monster.goal_y + dy
end

-- Is another Monster on that cell, or on its way there?
function Walker.is_taken(monster, round, x, y)
  for _, other in ipairs(round.monsters) do
    if other ~= monster and other.on_grid and other.goal_x == x and other.goal_y == y then return true end
  end
  return false
end

-- Is it in that cell, or will it be on its way to its goal?
function Walker.is_in_cell(monster, x, y)
  local left, right = math.min(monster.x, monster.goal_x), math.max(monster.x, monster.goal_x)
  local top, bottom = math.min(monster.y, monster.goal_y), math.max(monster.y, monster.goal_y)
  return x > left and x - 1 < right and y > top and y - 1 < bottom
end

-- Can it go to that cell: is there floor, and nobody on it?
function Walker.can_enter(monster, round, x, y)
  return round:is_open_at(x, y) and not round:touches_body(x, y) and not Walker.is_taken(monster, round, x, y)
end

-- A step to any free cell beside it.
function Walker.wander(monster, round)
  local open = {}
  for _, side in ipairs(Walker.SIDES) do
    local x, y = monster.goal_x + side[1], monster.goal_y + side[2]
    if Walker.can_enter(monster, round, x, y) then table.insert(open, side) end
  end
  if #open == 0 then return end
  local side = open[math.random(#open)]
  Walker.step_towards(monster, side[1], side[2])
end

-- Whoever it hears, the nearest if there are two, or nil.
function Walker.hears(monster, round)
  return (round:nearest_player(monster.x, monster.y, function(player, distance)
    return player:is_heard_at(distance)
  end))
end

-- Is there floor all the way between two spots, going straight? It looks at the
-- whole rectangle between them, so a Monster doesn't cut the corner of a pit.
local function is_floor_between(round, x1, y1, x2, y2)
  for y = Walker.centre_of(math.min(y1, y2)), math.max(y1, y2) + 0.5 do
    for x = Walker.centre_of(math.min(x1, x2)), math.max(x1, x2) + 0.5 do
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
-- nearest cell that no body is on, on this side of any pit and of your Partner. With no such
-- cell it stays in its own. `thrower` is the player who threw it, if it was one alone.
function Walker.throw_back(monster, nx, ny, round, thrower)
  local landing = { x = monster.x + nx * Tuning.bounce_distance, y = monster.y + ny * Tuning.bounce_distance }
  local cells = {}
  for y = 0.5, Board.ROWS do
    for x = 0.5, Board.COLS do
      table.insert(cells, { x = x, y = y, distance = util.vec_dist(landing, { x = x, y = y }), place = #cells })
    end
  end
  table.sort(cells, function(a, b)
    if a.distance ~= b.distance then return a.distance < b.distance end
    return a.place < b.place
  end)
  -- The nearest first: to look at the whole way to each of them takes longer than a frame.
  for _, cell in ipairs(cells) do
    local x, y = cell.x, cell.y
    if not round:touches_body(x, y) and not Walker.is_taken(monster, round, x, y)
      and is_floor_between(round, monster.x, monster.y, x, y)
      and not is_body_between(round, thrower, monster.x, monster.y, x, y) then
      monster.goal_x, monster.goal_y = x, y
      return
    end
  end
  monster.goal_x, monster.goal_y = Walker.centre_of(monster.x), Walker.centre_of(monster.y)
end

return Walker
