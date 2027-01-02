-- Small helpers for cells, and for the way between two spots, without a table for each spot: they are called often.

local Cells = {}

-- Is the cell (x, y) one of these `cells`?
function Cells.has(cells, x, y)
  for _, cell in ipairs(cells) do
    if cell.x == x and cell.y == y then return true end
  end
  return false
end

-- The cell with that index on a Board with so many columns, the other way round than Board:index.
function Cells.at(index, cols)
  return (index - 1) % cols + 1, (index - 1) // cols + 1
end

function Cells.distance(x1, y1, x2, y2)
  return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2)
end

return Cells
