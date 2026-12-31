-- The Glints: now and then one Cell that hides a Shard glints, never the same one twice in a
-- row while there are others. This decides which, and the Board remembers it. view.lua draws it.

local Tuning = require("src.tuning")

local Glints = {}
Glints.__index = Glints

function Glints.new()
  return setmetatable({
    cell = nil, -- { x, y, left } while that one glints, for `left` more seconds
    wait = Tuning.glint_interval, -- seconds until the next one
    last = nil, -- the index of the cell that glinted last
  }, Glints)
end

function Glints:update(dt, board)
  local cell = self.cell
  if cell then
    cell.left = cell.left - dt
    if cell.left <= 0 or not board:shows_shard(cell.x, cell.y) then self.cell = nil end
    return
  end
  self.wait = self.wait - dt
  if self.wait > 0 then return end
  self.wait = Tuning.glint_interval
  self:begin(board)
end

function Glints:begin(board)
  local cells, last = {}, nil
  for y = 1, board.rows do
    for x = 1, board.cols do
      if board:shows_shard(x, y) then
        if board:index(x, y) == self.last then last = { x = x, y = y } else table.insert(cells, { x = x, y = y }) end
      end
    end
  end
  local cell = #cells > 0 and cells[math.random(#cells)] or last
  if not cell then return end
  cell.left = Tuning.glint_time
  self.cell, self.last = cell, board:index(cell.x, cell.y)
  board:mark_glinted(cell.x, cell.y)
end

return Glints
