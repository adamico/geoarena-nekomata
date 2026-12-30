-- The Shove: what holds for both bodies when one steps onto the other. Whoever owns the floor
-- where they meet pushes, if it is at least as big.

local Walker = require("src.walker")

local Shove = {}

-- Does everything where a body that steps onto `cells` meets the other lie on floor that is
-- `owned(x, y)`? The other covers the cells `covers(x, y)`. What is over a Pit belongs to nobody.
function Shove.is_on_own_floor(board, cells, covers, owned)
  local count = 0
  for _, cell in ipairs(cells) do
    if covers(cell.x, cell.y) and board:has_floor(cell.x, cell.y) then
      if not owned(cell.x, cell.y) then return false end
      count = count + 1
    end
  end
  return count > 0
end

-- Has a body with these cells a side where it could be Shoved wherever the other meets it: with
-- nothing but floor that is `owned(x, y)`?
function Shove.has_open_side(board, cells, owned)
  local function covers(x, y)
    for _, cell in ipairs(cells) do
      if cell.x == x and cell.y == y then return true end
    end
    return false
  end
  for _, side in ipairs(Walker.SIDES) do
    local facing = {}
    for _, cell in ipairs(cells) do
      if not covers(cell.x + side[1], cell.y + side[2]) then table.insert(facing, cell) end
    end
    if Shove.is_on_own_floor(board, facing, covers, owned) then return true end
  end
  return false
end

-- Does a body with these cells go over the edge, or with its Pivot on (x, y) into a Pit?
function Shove.falls(board, cells, x, y)
  return not board:has_all(cells) or not board:has_floor(x, y)
end

return Shove
