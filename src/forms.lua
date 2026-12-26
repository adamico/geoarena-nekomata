-- The form ladder. A form is a list of cell offsets around a pivot, so adding
-- or swapping forms is a data change. Each form contains the one before it:
-- growing only adds cells and a hit only removes some.

local Forms = {}

local LADDER = {
  { name = "Dot", cells = { { 0, 0 } } },
  { name = "Line", cells = { { 0, 0 }, { 1, 0 } } },
  { name = "Angle", cells = { { 0, 0 }, { 1, 0 }, { 0, 1 } } },
  { name = "Zigzag", cells = { { 0, 0 }, { 1, 0 }, { 0, 1 }, { -1, 1 } } },
  {
    name = "Square",
    cells = { { -1, -1 }, { 0, -1 }, { 1, -1 }, { -1, 0 }, { 0, 0 }, { 1, 0 }, { -1, 1 }, { 0, 1 }, { 1, 1 } },
    fires_all_sides = true,
  },
}

Forms.DOT, Forms.SQUARE = 1, #LADDER

-- Nudges tried when a form doesn't fit where it is, nearest first.
local NUDGES = { { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } }

function Forms.name(size)
  return LADDER[size].name
end

function Forms.fires_all_sides(size)
  return LADDER[size].fires_all_sides == true
end

-- A Dot looks the same every way round, and so does a Square.
function Forms.can_turn(size)
  return size ~= Forms.DOT and size ~= Forms.SQUARE
end

-- The cells a form covers, with its pivot at (x, y), after `rotation` quarter
-- turns clockwise.
function Forms.cells(size, rotation, x, y)
  local cells = {}
  for i, offset in ipairs(LADDER[size].cells) do
    local ox, oy = offset[1], offset[2]
    for _ = 1, rotation do
      ox, oy = -oy, ox
    end
    cells[i] = { x = x + ox, y = y + oy }
  end
  return cells
end

-- The placement nearest to (x, y, rotation) where the form is on the board:
-- another rotation first, then a step aside.
function Forms.fit(board, size, rotation, x, y)
  for _, nudge in ipairs(NUDGES) do
    for turn = 0, 3 do
      local r, px, py = (rotation + turn) % 4, x + nudge[1], y + nudge[2]
      if board:has_all(Forms.cells(size, r, px, py)) then return px, py, r end
    end
  end
  error("no room for a " .. Forms.name(size) .. " at " .. x .. "," .. y)
end

return Forms
