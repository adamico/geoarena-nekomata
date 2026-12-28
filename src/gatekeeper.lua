-- The Gatekeeper, the Boss of World 2: two guards who carry a gate from hall to hall. It
-- goes where it heard you, trembles, and opens the gate, which draws in all that is near.
-- Only a bridge that is all your ground hurts it: that falls under it. boss.lua says what the
-- Round asks of it.
-- (x, y) is the top left cell of its body. As with yours it changes at once when a step
-- starts, and `glide` slides the body there from (from_x, from_y). It never stands over a hole,
-- and never on the cell where you start again.

local Board = require("src.board")
local Boss = require("src.boss")
local Collapse = require("src.collapse")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Gatekeeper = setmetatable({
  kind = "gatekeeper",
  full_toughness = Tuning.gatekeeper_toughness,
  reach = Tuning.gatekeeper_reach,
}, Boss)
Gatekeeper.__index = Gatekeeper

local ON_FLOOR = { walking = true, pacing = true, trembling = true, pulling = true, stunned = true }
local COMING = { arriving = true, climbing = true } -- its cells are taken, but it isn't there yet

local SIDE = 3
local HALF = SIDE / 2
local BESIDE = HALF + 0.5 -- from its middle to that of a cell right beside it
local ELSEWHERE = 3 -- how far away it opens the gate next, if it hears nothing

local function sign(n) return n > 0 and 1 or n < 0 and -1 or 0 end

local function is_in(patch, x, y)
  return x >= patch.x and x < patch.x + patch.w and y >= patch.y and y < patch.y + patch.h
end

local function overlap(a, b)
  return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

-- The patch of floor under its body with the top left cell on (x, y).
local function body_at(x, y)
  return { x = x, y = y, w = SIDE, h = SIDE }
end

-- The first of `patches` that its body touches from (x, y), or nil.
local function touched(patches, x, y)
  for _, patch in ipairs(patches) do
    if overlap(patch, body_at(x, y)) then return patch end
  end
end

local function hall_at(board, x, y)
  for _, hall in ipairs(board.collapse.halls) do
    if is_in(hall, x, y) then return hall end
  end
end

function Gatekeeper:cells()
  return Collapse.cells({ patch = body_at(self.x, self.y) })
end

function Gatekeeper:is_on_floor()
  return ON_FLOOR[self.mood] == true
end

function Gatekeeper:covers(x, y)
  return is_in(body_at(self.x, self.y), x, y)
end

-- Nothing walks onto the cells where it is about to be.
function Gatekeeper:blocks(x, y)
  return (self:is_on_floor() or COMING[self.mood] == true) and self:covers(x, y)
end

-- How far the body still trails its cells, in cells.
function Gatekeeper:trail()
  local behind = 1 - self.glide
  return (self.from_x - self.x) * behind, (self.from_y - self.y) * behind
end

-- The middle of its cells, in cells from the board's top left corner.
function Gatekeeper:cells_centre()
  return self.x - 1 + HALF, self.y - 1 + HALF
end

-- The middle of its body, which may still be sliding there.
function Gatekeeper:centre()
  local x, y = self:cells_centre()
  local tx, ty = self:trail()
  return x + tx, y + ty
end

function Gatekeeper:is_touched_by(point, radius)
  local x, y = self:centre()
  return self:is_on_floor() and math.abs(point.x - x) <= HALF + radius and math.abs(point.y - y) <= HALF + radius
end

local function set_wait(keeper, time)
  keeper.wait, keeper.wait_time = time, time
end

local function wait_over(keeper, dt)
  keeper.wait = keeper.wait - dt
  return keeper.wait <= 0
end

-- Where it goes -------------------------------------------------------------------------------

-- Must this patch wait before it falls? Not only what is under the body: from its first
-- step onto a bridge on, the whole way across stays.
local function needs(keeper, patch)
  if not keeper:is_on_floor() and not COMING[keeper.mood] then return false end
  if overlap(patch, body_at(keeper.x, keeper.y)) or overlap(patch, body_at(keeper.from_x, keeper.from_y)) then return true end
  local bridge = keeper.crossing and keeper.bridge
  return bridge and overlap(patch, { x = bridge.x - SIDE, y = bridge.y, w = bridge.w + 2 * SIDE, h = bridge.h }) or false
end

-- Can its body be there? What shakes counts as gone already, unless it stands on it.
local function has_room(keeper, round, x, y)
  local board, collapse = round.board, round.collapse
  local body = body_at(x, y)
  if is_in(body, collapse.start_x, collapse.start_y) then return false end
  for _, cell in ipairs(Collapse.cells({ patch = body })) do
    if not board:has_floor(cell.x, cell.y) then return false end
  end
  for _, fall in ipairs(collapse:falls()) do
    if fall.mood == "shaking" and overlap(fall.patch, body) and not needs(keeper, fall.patch) then return false end
  end
  return true
end

local function is_yours(round, bridge)
  return round.board:is_all_solid_ground(Collapse.cells({ patch = bridge }))
end

-- The shortest way to where its middle is nearest to `target`, without the bridges in `closed`.
-- It has to end in the hall of the target, or if that is on a bridge in any of them. Returns
-- nil if it can't get there, else { dx, dy, bridge }: its first step, or no step if it is there,
-- and the first bridge on the way.
local function find_way(keeper, round, target, closed)
  local board = round.board
  local hall = hall_at(board, math.floor(target.x) + 1, math.floor(target.y) + 1)
  local sides = { { keeper.dx, keeper.dy }, table.unpack(Walker.SIDES) } -- rather straight on
  local start = { x = keeper.x, y = keeper.y }
  local seen, queue, best, nearest = { [board:index(start.x, start.y)] = true }, { start }, nil, math.huge
  local place = 1
  while queue[place] do
    local spot = queue[place]
    place = place + 1
    local here = not touched(board.collapse.bridges, spot.x, spot.y) and hall_at(board, spot.x, spot.y)
    if here and (not hall or here == hall) then
      local distance = util.vec_dist({ x = spot.x - 1 + HALF, y = spot.y - 1 + HALF }, target)
      if distance < nearest then nearest, best = distance, spot end
    end
    for _, side in ipairs(sides) do
      local x, y = spot.x + side[1], spot.y + side[2]
      local i = board:index(x, y)
      if not seen[i] and has_room(keeper, round, x, y) and not touched(closed, x, y) then
        seen[i] = true
        table.insert(queue, {
          x = x, y = y, first = spot.first or side,
          bridge = spot.bridge or touched(board.collapse.bridges, x, y),
        })
      end
    end
  end
  if not best then return nil end
  local first = best.first or { 0, 0 }
  return { dx = first[1], dy = first[2], bridge = best.bridge }
end

-- It knows what hurts it: a bridge that is all yours is its last choice.
local function choose_way(keeper, round, target)
  local yours = {}
  for _, bridge in ipairs(round.board.collapse.bridges) do
    if is_yours(round, bridge) then table.insert(yours, bridge) end
  end
  local way = find_way(keeper, round, target, yours)
  if not way and #yours > 0 then way = find_way(keeper, round, target, {}) end
  return way
end

-- Remember that it takes this bridge, or none.
local function head_for(keeper, bridge)
  if bridge ~= keeper.bridge then keeper.has_chosen = false end
  keeper.bridge = bridge
end

-- The Monsters that walk give way to it, to the nearest free cell.
local function shove(keeper, round)
  for _, monster in ipairs(round.monsters) do
    local is_in_way = false
    for _, cell in ipairs(keeper:cells()) do is_in_way = is_in_way or monster:is_in_cell(cell.x, cell.y) end
    if is_in_way then
      monster:bounce(0, 0, round)
      if keeper:covers(monster.goal_x + 0.5, monster.goal_y + 0.5) then
        local nearest = math.huge
        for y = 0.5, Board.ROWS do
          for x = 0.5, Board.COLS do
            local distance = util.vec_dist(monster, { x = x, y = y })
            if distance < nearest and round:is_open_at(x, y) and not Walker.is_taken(monster, round, x, y) then
              nearest, monster.goal_x, monster.goal_y = distance, x, y
            end
          end
        end
      end
    end
  end
end

local function step(keeper, round, dx, dy)
  keeper.dx, keeper.dy = dx, dy
  keeper.from_x, keeper.from_y = keeper.x, keeper.y
  keeper.x, keeper.y = keeper.x + dx, keeper.y + dy
  keeper.glide = 0
  keeper.step_count = keeper.step_count + 1
  shove(keeper, round)
  round:emit("gatekeeper_stepped", keeper:centre())
end

-- Returns true once it stands on its cells.
local function glide_on(keeper, dt)
  keeper.glide = math.min(1, keeper.glide + dt * keeper:by_damage(Tuning.gatekeeper_speed))
  return keeper.glide >= 1
end

-- Once it has started onto a bridge it goes on to the other side, whatever it hears.
local function cross(keeper, round)
  if touched({ keeper.bridge }, keeper.x, keeper.y) then
    step(keeper, round, keeper.dx, 0)
    return true
  end
  keeper.crossing, keeper.was_held = false, false
  head_for(keeper, nil)
  return false
end

-- One step along its hall: straight on if it can, back only if there is no other way, and never
-- onto you or a Monster that walks.
local function pace(keeper, round)
  local open, back = {}, nil
  for _, side in ipairs(Walker.SIDES) do
    local x, y = keeper.x + side[1], keeper.y + side[2]
    local free = has_room(keeper, round, x, y) and not touched(round.board.collapse.bridges, x, y)
    for _, cell in ipairs(free and Collapse.cells({ patch = body_at(x, y) }) or {}) do
      if round.player:covers(cell.x, cell.y) then free = false end
      for _, monster in ipairs(round.monsters) do
        if not keeper:covers(cell.x, cell.y) and monster:is_in_cell(cell.x, cell.y) then free = false end
      end
    end
    if free and side[1] == keeper.dx and side[2] == keeper.dy then
      step(keeper, round, side[1], side[2])
      return
    elseif free and side[1] == -keeper.dx and side[2] == -keeper.dy then
      back = side
    elseif free then
      table.insert(open, side)
    end
  end
  local side = #open > 0 and open[math.random(#open)] or back
  if side then step(keeper, round, side[1], side[2]) end
end

local function count_yours(board, hall)
  local count = 0
  for _, cell in ipairs(Collapse.cells({ patch = hall })) do
    if board:owns(cell.x, cell.y) then count = count + 1 end
  end
  return count
end

-- Where to open the gate when it hears nothing: on your ground, in the hall where you have
-- most. If it still hears nothing after that it goes to the other hall, so that waiting never
-- keeps it on one side.
local function pick_target(keeper, round)
  local board = round.board
  local here = hall_at(board, keeper.x + 1, keeper.y + 1)
  local best, most = nil, -1
  for _, hall in ipairs(board.collapse.halls) do
    local count = count_yours(board, hall)
    if keeper.has_waited then count = hall == here and 0 or 1 end
    if count > most or (count == most and best == here) then best, most = hall, count end
  end
  keeper.has_waited = true
  local mx, my = keeper:cells_centre()
  local places, others = {}, {}
  for _, cell in ipairs(Collapse.cells({ patch = best })) do
    local spot = { x = cell.x - 0.5, y = cell.y - 0.5 }
    if util.vec_dist(spot, { x = mx, y = my }) >= ELSEWHERE then
      table.insert(board:is_solid_ground(cell.x, cell.y) and places or others, spot)
    end
  end
  if #places == 0 then places = others end
  return places[math.random(#places)]
end

-- It hears a Capture anywhere on the Board, and remembers the last one.
local function listen(keeper, round)
  if round:noise() == 0 then return end
  local x, y = round.player:centre()
  keeper.heard = { x = x, y = y }
  keeper.has_waited = false
end

-- The pull ------------------------------------------------------------------------------------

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

-- Those that walk go from cell to cell and are Dropped over a hole, those that fly come
-- straight. Whatever reaches the gate is gone.
local function pull_monster(keeper, round, monster, dt)
  local mx, my = keeper:cells_centre()
  local distance = util.vec_dist(monster, { x = mx, y = my })
  if distance > keeper.reach then
    if monster.pulled then keeper:release(round, monster) end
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

-- It has to catch its breath where the pull leaves it.
function Gatekeeper:release(round, monster)
  monster.pulled = nil
  monster:bounce(0, 0, round)
end

local function pull(keeper, round, dt)
  pull_player(keeper, round, dt)
  for _, monster in ipairs(round.monsters) do pull_monster(keeper, round, monster, dt) end
  round:remove_dead()
end

local function shut(keeper, round, early)
  round.player.pull = nil
  for _, monster in ipairs(round.monsters) do
    if monster.pulled then keeper:release(round, monster) end
  end
  keeper.was_stunned = false
  keeper.quiet = 0
  round:emit("gate_shut", keeper.x - 1 + HALF, keeper.y - 1 + HALF, { early = early })
end

-- Its falls -----------------------------------------------------------------------------------

-- The hall you aren't in. From a bridge that is the one farther from you.
local function hall_away_from(player, halls)
  local farthest, best = -1, nil
  for _, hall in ipairs(halls) do
    local distance = math.abs(player.x - 0.5 - (hall.x - 1 + hall.w / 2))
    if distance > farthest then farthest, best = distance, hall end
  end
  return best
end

-- Where it comes back up: on floor that stays, on nobody, and out of your reach if it can.
-- Returns nil if there is no such place right now.
local function pick_landing(keeper, round)
  local board, player = round.board, round.player
  local far_hall = hall_away_from(player, board.collapse.halls)
  local best, places = 0, {}
  for y = 1, Board.ROWS - SIDE + 1 do
    for x = 1, Board.COLS - SIDE + 1 do
      local hall = hall_at(board, x, y)
      if hall and has_room(keeper, round, x, y) and not touched(board.collapse.bridges, x, y) then
        local free = true
        for _, cell in ipairs(Collapse.cells({ patch = body_at(x, y) })) do
          if player:covers(cell.x, cell.y) then free = false end
          for _, monster in ipairs(round.monsters) do
            if monster:is_in_cell(cell.x, cell.y) then free = false end
          end
        end
        local distance = util.vec_dist({ x = x - 1 + HALF, y = y - 1 + HALF }, { x = player.x - 0.5, y = player.y - 0.5 })
        local worth = (hall == far_hall and 2 or 0) + (distance > keeper.reach and 1 or 0)
        if free and worth > best then best, places = worth, {} end
        if free and worth == best then table.insert(places, { x = x, y = y }) end
      end
    end
  end
  return places[math.random(math.max(1, #places))]
end

local moods -- below

-- The bridge goes, and it goes with it. After the last time nothing can hurt you any more,
-- so this fall can't either.
local function fall(keeper, round)
  local bridge, board = keeper.bridge, round.board
  local cells = Collapse.cells({ patch = bridge })
  local x, y = keeper:centre()
  keeper.toughness = keeper.toughness - 1
  keeper.fallen_bridge, keeper.fall = bridge, round.collapse:drop(bridge)
  keeper.crossing, keeper.was_held = false, false
  keeper.heard, keeper.target, keeper.has_waited = nil, nil, false
  round:earn(Tuning.fall_points, x, y, { boss = true })
  round:emit("gatekeeper_fell", x, y, { bridge = bridge, hurts = true })
  board:erase(cells)
  if keeper.toughness <= 0 then
    moods:change(keeper, "destroyed")
    round:destroy_boss()
  else
    moods:change(keeper, "falling")
  end
  round:emit("collapsed", Collapse.centre(keeper.fall))
  round:collapse_patch(cells)
end

-- With its whole body on a bridge that is all yours, that falls, or holds if its armor is closed.
local function test_bridge(keeper, round)
  local bridge = keeper.crossing and keeper.glide >= 1 and keeper.bridge
  if not bridge or keeper.x < bridge.x or keeper.x + SIDE > bridge.x + bridge.w then return end
  if not is_yours(round, bridge) then return end
  if not round:is_boss_armored() then
    fall(keeper, round)
  elseif not keeper.was_held then
    keeper.was_held = true
    round:emit("gatekeeper_held", keeper:centre())
  end
end

-- What it is up to ----------------------------------------------------------------------------

local function timed(time, after)
  return {
    enter = function(keeper) set_wait(keeper, Tuning[time]) end,
    update = function(keeper, dt, round)
      if wait_over(keeper, dt) then return after(keeper, round) end
    end,
  }
end

moods = util.state_machine({
  -- Not there yet.
  arriving = timed("gatekeeper_arrival", function(keeper, round)
    shove(keeper, round)
    return "pacing"
  end),
  -- Around its hall. It has heard nothing, or there is no way to where it did.
  pacing = {
    update = function(keeper, dt, round)
      keeper.quiet = keeper.quiet + dt
      if not glide_on(keeper, dt) then return end
      keeper.target = keeper.heard or keeper.target
      if not keeper.target and keeper.quiet >= Tuning.gatekeeper_patience then
        keeper.target = pick_target(keeper, round)
      end
      if keeper.target and choose_way(keeper, round, keeper.target) then return "walking" end
      pace(keeper, round)
    end,
  },
  -- On its way to the last Capture it heard, or to where it opens the gate for want of one.
  walking = {
    update = function(keeper, dt, round)
      if not glide_on(keeper, dt) then return end
      test_bridge(keeper, round)
      if keeper.mood ~= "walking" or (keeper.crossing and cross(keeper, round)) then return end
      keeper.target = keeper.heard or keeper.target
      local way = keeper.target and choose_way(keeper, round, keeper.target)
      head_for(keeper, way and way.bridge)
      if not way then return "pacing" end
      if way.dx == 0 and way.dy == 0 then
        round:emit("gate_warning", keeper:centre())
        return "trembling"
      end
      if way.bridge and not keeper.has_chosen and keeper.y == way.bridge.y and way.dy == 0 then
        keeper.has_chosen = true
        local x, y = keeper:centre()
        round:emit("chose_bridge", x, y, { bridge = way.bridge })
      end
      keeper.crossing = way.bridge ~= nil and touched({ way.bridge }, keeper.x + way.dx, keeper.y + way.dy) ~= nil
      step(keeper, round, way.dx, way.dy)
    end,
  },
  -- The warning.
  trembling = timed("gatekeeper_warning", function(keeper, round)
    keeper.heard, keeper.target = nil, nil
    round:emit("gate_opened", keeper:centre())
    return "pulling"
  end),
  pulling = {
    enter = function(keeper) set_wait(keeper, Tuning.gatekeeper_open) end,
    update = function(keeper, dt, round)
      if wait_over(keeper, dt) then
        shut(keeper, round, false)
        return "pacing"
      end
      pull(keeper, round, dt)
    end,
  },
  -- It finishes the step it was in, then doesn't move. Afterwards it goes on with what it was at.
  stunned = {
    update = function(keeper, dt)
      glide_on(keeper, dt)
      if wait_over(keeper, dt) then return (keeper.crossing or keeper.target) and "walking" or "pacing" end
    end,
  },
  falling = timed("gatekeeper_falling", function() return "gone" end),
  gone = timed("gatekeeper_gone", function(keeper, round)
    local spot = pick_landing(keeper, round)
    if not spot then return end -- it looks again
    keeper.x, keeper.y, keeper.from_x, keeper.from_y = spot.x, spot.y, spot.x, spot.y
    keeper.glide, keeper.quiet, keeper.dx, keeper.dy = 1, 0, 0, 1
    head_for(keeper, nil)
    return "climbing"
  end),
  climbing = timed("gatekeeper_climb", function(keeper, round)
    shove(keeper, round)
    round:emit("climbed", keeper:centre())
    return "pacing"
  end),
  destroyed = { update = function() end },
}, { field = "mood" })

-- It starts in the middle of the last hall, which is the one you aren't in.
function Gatekeeper.new(board)
  local hall = board.collapse.halls[#board.collapse.halls]
  local x, y = hall.x + (hall.w - SIDE) // 2, hall.y + (hall.h - SIDE) // 2
  local keeper = setmetatable({
    x = x, y = y, from_x = x, from_y = y, glide = 1,
    dx = 0, dy = 1, -- the way it walks or walked last
    step_count = 0,
    toughness = Gatekeeper.full_toughness,
    heard = nil, -- { x, y }, the last Capture since it opened the gate
    target = nil, -- { x, y }, where it goes: there, or a place it picked itself
    quiet = 0, -- seconds of pacing without a Noise
    has_waited = false, -- has it gone somewhere for want of a Noise, and heard nothing since?
    bridge = nil, -- the patch it is heading across, or is on...
    crossing = false, -- ...once it has started onto it
    has_chosen = false, -- has it told so?
    was_held = false, -- has this bridge held it, for its armor?
    was_stunned = false, -- since the gate was open?
    fall = nil, -- of the last bridge it fell through: see collapse.lua
    fallen_bridge = nil, -- which one that was
  }, Gatekeeper)
  moods:change(keeper, "arriving")
  return keeper
end

-- A shot has hit it. Once between two openings of the gate that Stuns it, for longer with a
-- better laser. All other shots do nothing.
function Gatekeeper:struck(round)
  local x, y = self:centre()
  if self.was_stunned or self.mood == "pulling" then
    round:emit("deflected", x, y)
    return
  end
  self.was_stunned = true
  moods:change(self, "stunned")
  set_wait(self, Tuning.by_rank(Tuning.gatekeeper_stun, round.player:rank("laser")))
  round:emit("stunned", x, y)
end

-- The gate shuts, and it forgets where it heard you: you start again far from your last Capture.
function Gatekeeper:life_lost(round)
  self.heard, self.target, self.has_waited = nil, nil, false
  self.quiet = 0
  if self.mood == "pulling" then shut(self, round, true) end
  if self.mood == "pulling" or self.mood == "trembling" then moods:change(self, "pacing") end
end

-- Being dragged over a hole costs a Life, and so does the open gate. The guards' touch is as
-- the Stomper's: your ground saves you from it.
local function test_player(keeper, round)
  local player = round.player
  if not round.board:has_floor(player.x, player.y) then
    if player.invulnerable <= 0 then round:hurt_player("gate_pit") end
    player:keep_on_floor(round.board)
  end
  if keeper:is_on_floor() and round:is_under_boss() then
    local open = keeper.mood == "pulling"
    keeper:push_out(round, not open and player:is_safe(round.board), open and "gate" or "touch")
  end
end

function Gatekeeper:update(dt, round)
  round.collapse.held = function(patch) return needs(self, patch) end
  if self:is_on_floor() then listen(self, round) end
  moods:update(self, dt, round)
  test_bridge(self, round)
  if not round.calm then test_player(self, round) end
  if self.fall and self.fall.mood == "still" then
    self.fall = nil
    round:emit("bridge_returned", self.fallen_bridge.x - 1 + self.fallen_bridge.w / 2,
      self.fallen_bridge.y - 1 + self.fallen_bridge.h / 2)
  end
  -- The Door is under the bridge, as soon as any of it is back.
  if self.mood == "destroyed" and not self.fall and not round.board.door then
    round:hide_door_under(Collapse.cells({ patch = self.fallen_bridge }))
  end
end

return Gatekeeper
