-- What a missed Stomp sends out: from each side of the Boss a front as wide as the Boss
-- runs to the edge of the board, across everything. It is made of lanes, one from each cell
-- along those sides.

local Board = require("src.board")
local Tuning = require("src.tuning")

local Shockwave = {}
Shockwave.__index = Shockwave

Shockwave.TAIL = 3 -- how many cells behind its front still glow, and can't hurt you

local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

local function cells_to_edge(cell, dx, dy)
  if dx ~= 0 then return dx > 0 and Board.COLS - cell.x or cell.x - 1 end
  return dy > 0 and Board.ROWS - cell.y or cell.y - 1
end

-- The lanes of a Shockwave from where the Boss is, or will land: each starts beside
-- (x, y) and goes `length` cells along (dx, dy).
function Shockwave.lanes_from(boss)
  local lanes = {}
  for _, side in ipairs(SIDES) do
    local dx, dy = side[1], side[2]
    for _, cell in ipairs(boss:cells()) do
      if not boss:covers(cell.x + dx, cell.y + dy) then
        table.insert(lanes, { x = cell.x, y = cell.y, dx = dx, dy = dy, length = cells_to_edge(cell, dx, dy) })
      end
    end
  end
  return lanes
end

-- The areas that those lanes cover, as boss.lua wants them from `warned`.
function Shockwave.areas(lanes)
  local areas = {}
  for _, lane in ipairs(lanes) do
    local to_x, to_y = lane.x + lane.dx * lane.length, lane.y + lane.dy * lane.length
    if lane.length > 0 then
      local x, y = lane.x + lane.dx, lane.y + lane.dy -- its first cell
      table.insert(areas, { left = math.min(x, to_x), top = math.min(y, to_y), right = math.max(x, to_x), bottom = math.max(y, to_y) })
    end
  end
  return areas
end

function Shockwave.new(boss)
  local wave = setmetatable({
    lanes = Shockwave.lanes_from(boss),
    longest = 0,
    age = 0,
    front = 0, -- how many cells out it is...
    last_front = 0, -- ...and was before the last update
    spared = {}, -- player -> true, once they have lost a Life since it started: it can't hurt them any more
  }, Shockwave)
  for _, lane in ipairs(wave.lanes) do wave.longest = math.max(wave.longest, lane.length) end
  return wave
end

function Shockwave:update(dt)
  self.age = self.age + dt
  self.last_front = self.front
  self.front = math.ceil(self.age * Tuning.shockwave_speed)
end

-- Is any cell of your body where its front is, or was a moment ago? Or you could step
-- through it as it moves on.
function Shockwave:hits(player)
  for _, lane in ipairs(self.lanes) do
    for step = math.max(1, self.last_front), math.min(self.front, lane.length) do
      if player:covers(lane.x + lane.dx * step, lane.y + lane.dy * step) then return true end
    end
  end
  return false
end

function Shockwave:is_over()
  return self.front - Shockwave.TAIL > self.longest
end

return Shockwave
