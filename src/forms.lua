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

-- The offsets of each form after 0 to 3 quarter turns, worked out once, as the cells are asked for all the time.
local TURNED = {}
for size, form in ipairs(LADDER) do
  TURNED[size] = { [0] = form.cells }
  for rotation = 1, 3 do
    TURNED[size][rotation] = {}
    for i, offset in ipairs(TURNED[size][rotation - 1]) do TURNED[size][rotation][i] = { -offset[2], offset[1] } end
  end
end

-- The cells a form covers, with its pivot at (x, y), after `rotation` quarter
-- turns clockwise.
function Forms.cells(size, rotation, x, y)
  local cells, offsets = {}, TURNED[size][rotation % 4]
  for i = 1, #offsets do
    local offset = offsets[i]
    cells[i] = { x = x + offset[1], y = y + offset[2] }
  end
  return cells
end

-- The placement nearest to (x, y, rotation) where the form is on the board:
-- another rotation first, then a step aside. No cell of it may be one that
-- `is_taken(x, y)`, if that is given. Returns nil if there is no such place, which
-- never happens with nothing taken.
function Forms.fit(board, size, rotation, x, y, is_taken)
  for _, nudge in ipairs(NUDGES) do
    for turn = 0, 3 do
      local r, px, py = (rotation + turn) % 4, x + nudge[1], y + nudge[2]
      local cells = Forms.cells(size, r, px, py)
      local free = board:has_all(cells)
      for _, cell in ipairs(cells) do free = free and not (is_taken and is_taken(cell.x, cell.y)) end
      if free then return px, py, r end
    end
  end
  return nil
end

return Forms
