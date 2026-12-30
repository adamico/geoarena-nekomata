-- A patch of floor: { x, y, w, h }, in cells from its top left one. What can Collapse is one,
-- and so are a hall, a bridge, and the cells under a Boss.

local Patch = {}

-- The one of `side` by `side` cells with its top left one on (x, y).
function Patch.square(x, y, side)
  return { x = x, y = y, w = side, h = side }
end

function Patch.covers(patch, x, y)
  return x >= patch.x and x < patch.x + patch.w and y >= patch.y and y < patch.y + patch.h
end

function Patch.covers_any(patch, cells)
  for _, cell in ipairs(cells) do
    if Patch.covers(patch, cell.x, cell.y) then return true end
  end
  return false
end

function Patch.overlaps(a, b)
  return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

-- The first of `patches` that overlaps this one, or nil.
function Patch.first_over(patches, patch)
  for _, other in ipairs(patches) do
    if Patch.overlaps(other, patch) then return other end
  end
end

-- Row by row, from the top left.
function Patch.cells(patch)
  local cells = {}
  for y = patch.y, patch.y + patch.h - 1 do
    for x = patch.x, patch.x + patch.w - 1 do table.insert(cells, { x = x, y = y }) end
  end
  return cells
end

-- Its middle, in cells from the board's top left corner.
function Patch.centre(patch)
  return patch.x - 1 + patch.w / 2, patch.y - 1 + patch.h / 2
end

return Patch
