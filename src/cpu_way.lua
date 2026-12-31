-- The ways over the Board for a whole Form, by steps and Turns. A "spot" is a place for the body:
-- its Pivot's cell (x, y) and its `rotation`, with the `seconds` it takes to get there and the `effort`,
-- which are the same seconds with more for every danger on the way.

local Forms = require("src.forms")

local Way = {}

local Spot = {}
Spot.__index = Spot

local STEP, TURN = 6, 1 -- what they cost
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
    OUTLINES[size][rotation] = cells
  end
end

function Spot:cells()
  local cells = {}
  for i, offset in ipairs(OUTLINES[self.size][self.rotation]) do
    cells[i] = { x = self.x + offset.x, y = self.y + offset.y }
  end
  return cells
end

-- The middle of the body there, { x, y } from the corner of the Board.
function Spot:middle()
  local outline = OUTLINES[self.size][self.rotation]
  return { x = self.x + outline.middle_x, y = self.y + outline.middle_y }
end

-- The cells as a list of their indices, which costs less.
function Spot:indices() return self.place.indices end

-- How many of those cells aren't Ground.
function Spot:free_count() return self.place.free end

-- Would it be in the way of its Partner there?
function Spot:is_in_lane() return self.place.in_lane end

-- Would it pick up a Shard there that it leaves to its Partner?
function Spot:is_shunned() return self.place.is_shunned end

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

-- Returns a function that gives the spots the `cpu` can get to one by one, the cheapest first, and nil after
-- the last. (A coroutine would do the same, but is slow in the web build.)
function Way.spread(cpu)
  local view, me, dangers, lane = cpu.view, cpu.me, cpu.dangers, cpu.lane or {}
  local shuns = cpu.shuns
  local taken, outlines = taken_cells(view, me), OUTLINES[me.size]
  local owned, costs, ghost_costs, cols, rows = view.owned, dangers.costs, dangers.ghost_costs, view.cols, view.rows
  local can_turn = Forms.can_turn(me.size)

  -- What it costs to be there besides the way, or nil if there is no room. And the danger to a body that
  -- is on its way from there to a cell that isn't Ground.
  local function price(x, y, rotation)
    if not view:has_floor(x, y) then return nil end
    local worst, always, free, in_lane, is_shunned, indices = 0, 0, 0, false, false, {}
    for n, offset in ipairs(outlines[rotation]) do
      local cx, cy = x + offset.x, y + offset.y
      local i = (cy - 1) * cols + cx
      if cx < 1 or cx > cols or cy < 1 or cy > rows or taken[i] then return nil end
      worst, always = math.max(worst, costs[i] or 0), math.max(always, ghost_costs[i] or 0)
      in_lane, is_shunned = in_lane or lane[i] == true, is_shunned or shuns[i] == true
      if not owned[i] then free = free + 1 end
      indices[n] = i
    end
    local on_ground = free == 0
    local cost = (on_ground and always or math.max(worst, always)) + ((in_lane or is_shunned) and LANE_COST or 0)
    return {
      cost = cost, indices = indices, free = free, in_lane = in_lane, is_shunned = is_shunned,
      on_ground = on_ground, behind = on_ground and worst or 0,
    }
  end

  local start = setmetatable({
    x = me.x, y = me.y, rotation = me.rotation, size = me.size, seconds = 0, effort = 0,
    place = price(me.x, me.y, me.rotation) or { cost = 0, indices = {}, free = 0, behind = 0 },
  }, Spot)
  local buckets, waiting, cost = { [0] = { start } }, 1, 0 -- the spots to go on from, by their cost
  local done, places, cheapest = {}, {}, {} -- by where the spot is, and its rotation

  local function add(before, move)
    local x, y, rotation = before.x + move.dx, before.y + move.dy, (before.rotation + move.turn) % 4
    if not view:has(x, y) then return end
    local key = view:index(x, y) * 4 + rotation
    if done[key] then return end
    if places[key] == nil then places[key] = price(x, y, rotation) or false end
    local place = places[key]
    if not place then return end
    local is_turn = move.turn ~= 0
    local total = cost + (is_turn and TURN or STEP) + place.cost + (place.on_ground and 0 or before.place.behind)
    if total >= (cheapest[key] or math.huge) then return end
    cheapest[key] = total
    buckets[total] = buckets[total] or {}
    waiting = waiting + 1
    table.insert(buckets[total], setmetatable({
      x = x, y = y, rotation = rotation, size = me.size, before = before, move = move, place = place,
      seconds = before.seconds + (is_turn and TURN_TIME or 1 / me.speed), effort = total / STEP / me.speed,
    }, Spot))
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
        local key = view:index(spot.x, spot.y) * 4 + spot.rotation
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
