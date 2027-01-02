-- The ways over the Board for a whole Form, by steps and Turns. A "spot" is a place for the body:
-- its Pivot's cell (x, y) and its `rotation`, with the `seconds` it takes to get there and the `effort`,
-- which are the same seconds with more for every danger on the way.

local Forms = require("src.forms")
local Tuning = require("src.tuning")

local Way = {}

local Spot = {}
Spot.__index = Spot

local STEP = 6 -- what it costs
local TURN = STEP * Tuning.cpu_turn_cost
local TURN_TIME = 1 / 60 -- one update
local LANE_COST = 30 -- of a spot in the way of your Partner, or where it would pick up a Shard of theirs
local STEPS = { { dx = 1, dy = 0 }, { dx = -1, dy = 0 }, { dx = 0, dy = 1 }, { dx = 0, dy = -1 } }
local TURNS = { { dx = 0, dy = 0, turn = 1 }, { dx = 0, dy = 0, turn = -1 } }
for _, step in ipairs(STEPS) do step.turn = 0 end

-- The cells of each Form in each rotation, seen from its Pivot, and the middle of them.
local OUTLINES = {}
for size = Forms.DOT, Forms.SQUARE do
  OUTLINES[size] = {}
  for rotation = 0, 3 do
    local cells, x, y = Forms.cells(size, rotation, 0, 0), 0, 0
    for _, cell in ipairs(cells) do x, y = x + cell.x / #cells, y + cell.y / #cells end
    cells.middle_x, cells.middle_y = x - 0.5, y - 0.5
    cells.left, cells.right, cells.top, cells.bottom = 0, 0, 0, 0 -- how far it reaches from the Pivot
    for _, cell in ipairs(cells) do
      cells.left, cells.right = math.min(cells.left, cell.x), math.max(cells.right, cell.x)
      cells.top, cells.bottom = math.min(cells.top, cell.y), math.max(cells.bottom, cell.y)
    end
    OUTLINES[size][rotation] = cells
  end
end

-- Whoever asks gets the same list, so it isn't to be changed.
function Spot:cells()
  local cells = self.cell_list
  if cells then return cells end
  cells = {}
  for i, offset in ipairs(OUTLINES[self.size][self.rotation]) do
    cells[i] = { x = self.x + offset.x, y = self.y + offset.y }
  end
  self.cell_list = cells
  return cells
end

-- The middle of the body there, { x, y } from the corner of the Board.
function Spot:middle()
  local outline = OUTLINES[self.size][self.rotation]
  return { x = self.x + outline.middle_x, y = self.y + outline.middle_y }
end

-- The cells as a list of their indices, which costs less.
function Spot:indices() return self.index_list end

-- How many of those cells aren't Ground.
function Spot:free_count() return self.free end

-- Would it be in the way of its Partner there?
function Spot:is_in_lane() return self.in_lane end

-- Would it pick up a Shard there that it leaves to its Partner?
function Spot:is_shunned() return self.shunned end

local function is_at(spot, body)
  return spot.x == body.x and spot.y == body.y and spot.rotation == body.rotation
end

-- Is `other`, which may be nil or older, the same place for the body?
function Spot:is_same(other) return other ~= nil and is_at(self, other) end

-- What to do next to get there: { dx, dy, turn }. Nil once that `body` is there, or if it isn't on the way.
function Spot:next_step(body)
  local spot, after = self, nil
  while spot do
    if is_at(spot, body) then return after and after.move end
    spot, after = spot.before, spot
  end
  return nil
end

-- The spot after the start on the way to this one.
function Spot:first()
  local spot = self
  while spot.before and spot.before.before do spot = spot.before end
  return spot
end

-- Cells the Partner's body is on, by index. A step it has just been refused tells more than what it sees.
local function taken_cells(view, me)
  local taken = {}
  if not view.partner.is_out then
    for _, cell in ipairs(view.partner.cells) do taken[view:index(cell.x, cell.y)] = true end
  end
  if me.refused then
    for _, cell in ipairs(me.cells) do taken[view:index(cell.x + me.refused.dx, cell.y + me.refused.dy)] = true end
  end
  for _, cell in ipairs(me.cells) do taken[view:index(cell.x, cell.y)] = nil end
  return taken
end

-- No way leads into the Stomper, or through its Stomp or its Shockwave as they come.
-- Returns a function that gives the spots the `cpu` can get to one by one, the cheapest first, and nil after
-- the last. (A coroutine would do the same, but is slow in the web build.)
function Way.spread(cpu)
  local view, me, dangers, lane = cpu.view, cpu.me, cpu.dangers, cpu.lane or {}
  local shuns = cpu.shuns
  local taken, outlines = taken_cells(view, me), OUTLINES[me.size]
  local owned, costs, ghost_costs, cols, rows = view.owned, dangers.costs, dangers.ghost_costs, view.cols, view.rows
  local can_turn = Forms.can_turn(me.size)

  local pits, fallen, stomp = view.pits, view.fallen, dangers.stomp

  -- The spot there, before there is a way to it, or nil if there is no room. `cost` is what it costs to be there
  -- besides the way, and `behind` the danger to a body that is on its way from there to a cell that isn't Ground.
  -- This runs for every spot, so it does without calls, and all of a spot is in one table.
  local function new_spot(x, y, rotation)
    local outline, pivot = outlines[rotation], (y - 1) * cols + x
    if x + outline.left < 1 or x + outline.right > cols or y + outline.top < 1 or y + outline.bottom > rows
      or pits[pivot] or fallen[pivot] then
      return nil
    end
    local worst, always, free, in_lane, is_shunned, indices = 0, 0, 0, false, false, {}
    for n = 1, #outline do
      local offset = outline[n]
      local i = pivot + offset.y * cols + offset.x
      if taken[i] then return nil end
      local cost, ghost_cost = costs[i], ghost_costs[i]
      if cost and cost > worst then worst = cost end
      if ghost_cost and ghost_cost > always then always = ghost_cost end
      if lane[i] then in_lane = true end
      if shuns[i] then is_shunned = true end
      if not owned[i] then free = free + 1 end
      indices[n] = i
    end
    local on_ground = free == 0
    local cost = (on_ground or always > worst) and always or worst
    if in_lane or is_shunned then cost = cost + LANE_COST end
    return setmetatable({
      x = x, y = y, rotation = rotation, size = me.size, key = pivot * 4 + rotation, cost = cost, index_list = indices,
      free = free, in_lane = in_lane, shunned = is_shunned, behind = on_ground and worst or 0,
      before = nil, move = nil, seconds = 0, effort = 0, cell_list = nil,
    }, Spot)
  end

  local start = new_spot(me.x, me.y, me.rotation) or setmetatable({
    x = me.x, y = me.y, rotation = me.rotation, size = me.size, key = view:index(me.x, me.y) * 4 + me.rotation,
    index_list = {}, free = 0, behind = 0, seconds = 0, effort = 0,
  }, Spot)
  local buckets, waiting, cost = { [0] = { start } }, 1, 0 -- the spots to go on from, by their cost
  local done, spots, cheapest = {}, {}, {} -- by the `key`, which says where the spot is and its rotation

  local step_time = 1 / me.speed
  local function add(before, move)
    local x, y, rotation = before.x + move.dx, before.y + move.dy, (before.rotation + move.turn) % 4
    if x < 1 or x > cols or y < 1 or y > rows then return end
    local key = ((y - 1) * cols + x) * 4 + rotation
    if done[key] then return end
    local spot = spots[key]
    if spot == nil then
      spot = new_spot(x, y, rotation) or false
      spots[key] = spot
    end
    if not spot or stomp and stomp:stops(spot.index_list, spot.free, before.seconds, move.turn ~= 0) then return end
    local is_turn = move.turn ~= 0
    local total = cost + (is_turn and TURN or STEP) + spot.cost + (spot.free == 0 and 0 or before.behind)
    if total >= (cheapest[key] or math.huge) then return end
    -- If it waits in a later bucket too, it is done by then.
    cheapest[key] = total
    spot.before, spot.move = before, move
    spot.seconds, spot.effort = before.seconds + (is_turn and TURN_TIME or step_time), total / STEP / me.speed
    waiting = waiting + 1
    local bucket = buckets[total]
    if not bucket then
      bucket = {}
      buckets[total] = bucket
    end
    bucket[#bucket + 1] = spot
  end

  local place_in_bucket = 0
  return function()
    while waiting > 0 do
      place_in_bucket = place_in_bucket + 1
      local spot = buckets[cost] and buckets[cost][place_in_bucket]
      if not spot then
        buckets[cost] = nil
        cost, place_in_bucket = cost + 1, 0
      else
        waiting = waiting - 1
        local key = spot.key
        if not done[key] then
          done[key] = true
          for _, move in ipairs(STEPS) do add(spot, move) end
          if can_turn then
            for _, move in ipairs(TURNS) do add(spot, move) end
          end
          return spot
        end
      end
    end
    return nil
  end
end

return Way
