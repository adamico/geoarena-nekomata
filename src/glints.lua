-- The Glints: now and then a wave runs over the Board from the top left to the bottom right, and every Cell that
-- hides a Shard glints as it passes. This decides which, and the Board remembers it. view.lua draws it.

local Tuning = require("src.tuning")

local Glints = {}
Glints.__index = Glints

function Glints.new()
  return setmetatable({
    cells = {}, -- { x, y, left } for each that glints now, for `left` more seconds
    wait = Tuning.glint_interval, -- seconds until the next wave
    front = nil, -- how many steps from the top left cell the wave has come, or nil between two
  }, Glints)
end

-- All glint that are more than `from` and up to `to` steps from the top left cell.
local function light_up(glints, board, from, to)
  for y = 1, board.rows do
    -- Only a few Cells of a row are so far away, and this runs in every update.
    for x = math.max(1, math.floor(from) + 3 - y), math.min(board.cols, math.floor(to) + 2 - y) do
      if board:shows_shard(x, y) then
        table.insert(glints.cells, { x = x, y = y, left = Tuning.glint_time })
        board:mark_glinted(x, y)
      end
    end
  end
end

function Glints:update(dt, board)
  for i = #self.cells, 1, -1 do
    local cell = self.cells[i]
    cell.left = cell.left - dt
    if cell.left <= 0 or not board:shows_shard(cell.x, cell.y) then table.remove(self.cells, i) end
  end
  if not self.front then
    self.wait = self.wait - dt
    if self.wait > 0 then return end
    self.front = -1
  end
  local before = self.front
  self.front = before + Tuning.glint_speed * dt
  light_up(self, board, before, self.front)
  if self.front >= board.cols + board.rows - 2 then self.front, self.wait = nil, Tuning.glint_interval end
end

return Glints
