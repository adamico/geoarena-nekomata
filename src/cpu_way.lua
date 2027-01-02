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
  local index_offsets = {} -- of the cells of its Form from its Pivot, for each rotation
  for rotation = 0, 3 do
    index_offsets[rotation] = {}
    for n, offset in ipairs(outlines[rotation]) do index_offsets[rotation][n] = offset.y * cols + offset.x end
  end

  local pits, fallen, stomp = view.pits, view.fallen, dangers.stomp

  -- Every spot and its rotation has a key of its own, also just off the Board, where there never is a spot.
  local key_row = 4 * (cols + 2)
  local move_keys = {} -- how far each of STEPS changes it
  for n, step in ipairs(STEPS) do move_keys[n] = step.dx * 4 + step.dy * key_row end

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
    local offsets = index_offsets[rotation]
    for n = 1, #offsets do
      local i = pivot + offsets[n]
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
      x = x, y = y, rotation = rotation, size = me.size, key = y * key_row + x * 4 + rotation,
      cost = cost, index_list = indices, free = free, in_lane = in_lane, shunned = is_shunned, behind = on_ground and worst or 0,
      before = nil, move = nil, seconds = 0, effort = 0, cell_list = nil,
    }, Spot)
  end

  local start = new_spot(me.x, me.y, me.rotation) or setmetatable({
    x = me.x, y = me.y, rotation = me.rotation, size = me.size, key = me.y * key_row + me.x * 4 + me.rotation,
    index_list = {}, free = 0, behind = 0, seconds = 0, effort = 0,
  }, Spot)
  local buckets, waiting, cost = { [0] = { start } }, 1, 0 -- the spots to go on from, by their cost
  local done, spots, cheapest = {}, {}, {} -- by the `key`

  local step_time = 1 / me.speed
  -- `key` is that of the spot the `move` leads to, which isn't done yet.
  local function add(before, move, rotation, key)
    local is_turn, spot = move.turn ~= 0, spots[key]
    if not spot then
      spot = new_spot(before.x + move.dx, before.y + move.dy, rotation)
      if not spot then
        done[key] = true
        return
      end
      spots[key] = spot
    end
    local total = cost + (is_turn and TURN or STEP) + spot.cost + (spot.free == 0 and 0 or before.behind)
    local least = cheapest[key]
    if least and total >= least then return end
    if stomp and stomp:stops(spot.index_list, spot.free, before.seconds, is_turn) then return end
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
          local rotation = spot.rotation
          for n = 1, 4 do
            local to = key + move_keys[n]
            if not done[to] then add(spot, STEPS[n], rotation, to) end
          end
          if can_turn then
            for n = 1, 2 do
              local turned = (rotation + TURNS[n].turn) % 4
              local to = key - rotation + turned
              if not done[to] then add(spot, TURNS[n], turned, to) end
            end
          end
          return spot
        end
      end
    end
    return nil
  end
end

return Way
