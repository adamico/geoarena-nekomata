-- The pull of the Gatekeeper's open gate: what it does to you and to the Monsters in its reach.
-- It moves everything one cell at a time, so that nobody ever leaves the grid. Player:move
-- does your steps, and gatekeeper.lua says when the gate is open and what going through it costs.

local Forms = require("src.forms")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Pull = {}

local BESIDE = 2 -- from the middle of the gate to that of a cell right beside it
local WAY_OUT = 10 -- the most steps that still get you out of its reach in time, also without Speed

local function sign(n) return n > 0 and 1 or n < 0 and -1 or 0 end

-- Its speed at that distance.
local function pull_speed(keeper, distance)
  local near = util.clamp((keeper.reach - distance) / (keeper.reach - BESIDE), 0, 1)
  return util.lerp(Tuning.gatekeeper_pull[1], Tuning.gatekeeper_pull[2], near)
end

-- One cell towards the gate, along the row or the column on which it is farther away. If
-- both are as far, rather where there is floor.
local function way_in(round, x, y, mx, my)
  local dx, dy = mx - x, my - y
  local across = math.abs(dx) > math.abs(dy)
  if math.abs(dx) == math.abs(dy) then across = round:is_floor_at(x + sign(dx), y) end
  if across then return sign(dx), 0 end
  return 0, sign(dy)
end

-- Walking away from the gate you hold your own, only slower. Otherwise you get one step
-- towards it whenever one is due.
local function pull_player(keeper, round, dt)
  local player = round.player
  local mx, my = keeper:cells_centre()
  local x, y = player.x - 0.5, player.y - 0.5
  local distance = util.vec_dist({ x = x, y = y }, { x = mx, y = my })
  if player.invulnerable > 0 or distance > keeper.reach then
    player.pull = nil
    return
  end
  local pull = player.pull or { x = mx, y = my, due = 0 }
  player.pull, pull.rate = pull, pull_speed(keeper, distance)
  if player:is_moving() then
    pull.due = (player.dragged or player.resists) and 0 or pull.due + pull.rate * dt
    return
  end
  pull.due = 0
  if player:drag(round.board, way_in(round, x, y, mx, my)) then round:emit("dragged", player:centre()) end
end

local function swallow(keeper, round, monster)
  local mx, my = keeper:cells_centre()
  local away = util.vec_normalize({ x = mx - monster.x, y = my - monster.y })
  round:emit("swallowed", monster.x, monster.y, { kind = monster.kind, angle = monster.angle, dx = away.x, dy = away.y })
  round:kill(monster)
end

-- It has to catch its breath where the pull leaves it.
local function release(round, monster)
  monster.pulled = nil
  monster:bounce(0, 0, round)
end

-- Those that walk go from cell to cell and are Dropped over a hole, those that fly come
-- straight. Whatever reaches the gate is gone.
local function pull_monster(keeper, round, monster, dt)
  local mx, my = keeper:cells_centre()
  local distance = util.vec_dist(monster, { x = mx, y = my })
  if distance > keeper.reach then
    if monster.pulled then release(round, monster) end
    return
  end
  local travel = pull_speed(keeper, distance) * dt
  if monster.flies then
    local way = util.vec_normalize({ x = mx - monster.x, y = my - monster.y })
    monster.x, monster.y = monster.x + way.x * travel, monster.y + way.y * travel
  else
    if not monster.pulled then
      monster.goal_x, monster.goal_y = Walker.centre_of(monster.x), Walker.centre_of(monster.y)
    end
    if Walker.advance(monster, dt, travel / dt) then
      local dx, dy = way_in(round, monster.x, monster.y, mx, my)
      monster.goal_x, monster.goal_y = monster.goal_x + dx, monster.goal_y + dy
    end
  end
  monster.pulled = true
  if keeper:covers(math.floor(monster.x) + 1, math.floor(monster.y) + 1) then
    swallow(keeper, round, monster)
  elseif not monster.flies and not round:is_floor_at(monster.x, monster.y) then
    round:kill_by("dropped", monster, 0, 0)
  end
end

function Pull.update(keeper, round, dt)
  pull_player(keeper, round, dt)
  for _, monster in ipairs(round.monsters) do pull_monster(keeper, round, monster, dt) end
  round:remove_dead()
end

function Pull.stop(round)
  round.player.pull = nil
  for _, monster in ipairs(round.monsters) do
    if monster.pulled then release(round, monster) end
  end
end

-- Would its gate leave you no time to get out? With a hole beside it the way can be closed or too
-- long. What shakes counts as gone already.
function Pull.traps_player(keeper, round)
  local board, player = round.board, round.player
  local mx, my = keeper:cells_centre()
  local function is_out(x, y)
    return util.vec_dist({ x = x - 0.5, y = y - 0.5 }, { x = mx, y = my }) > keeper.reach
  end
  local seen, queue, place = {}, { { x = player.x, y = player.y, steps = 0 } }, 1
  while queue[place] do
    local spot = queue[place]
    place = place + 1
    if is_out(spot.x, spot.y) then return false end
    for _, side in ipairs(spot.steps < WAY_OUT and Walker.SIDES or {}) do
      local x, y = spot.x + side[1], spot.y + side[2]
      local cells = Forms.cells(player.size, player.rotation, x, y)
      local free = not seen[board:index(x, y)] and board:has_all(cells) and board:has_floor(x, y)
        and not round.collapse:fall_at(x, y, "shaking")
      for _, cell in ipairs(free and cells or {}) do free = free and not keeper:covers(cell.x, cell.y) end
      if free then
        seen[board:index(x, y)] = true
        table.insert(queue, { x = x, y = y, steps = spot.steps + 1 })
      end
    end
  end
  return true
end

return Pull
