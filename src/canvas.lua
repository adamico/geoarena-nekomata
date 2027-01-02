-- Where the board is on the screen, and what view.lua shares with the modules that draw
-- a Boss: a few shapes, and the colors that mean the same everywhere.

local Board = require("src.board")

local Canvas = {}

local CELL = 16
local BOARD_X, BOARD_Y = 16, 19

Canvas.CELL, Canvas.BOARD_X, Canvas.BOARD_Y = CELL, BOARD_X, BOARD_Y
Canvas.BOARD_W, Canvas.BOARD_H = Board.COLS * CELL, Board.ROWS * CELL

Canvas.DANGER = gfx.COLOR_RED
Canvas.DOOR = gfx.COLOR_GREEN
Canvas.TEXT = gfx.COLOR_WHITE
Canvas.ARMOR, Canvas.ARMOR_EDGE = gfx.COLOR_LIGHT_GRAY, gfx.COLOR_INDIGO
Canvas.BOSS, Canvas.BOSS_EDGE = gfx.COLOR_RED, gfx.COLOR_DARK_PURPLE

Canvas.MONSTER_COLORS = {
  hunter = gfx.COLOR_RED, dasher = gfx.COLOR_PINK, exploder = gfx.COLOR_ORANGE, blighter = gfx.COLOR_INDIGO,
  egg = gfx.COLOR_INDIGO, larva = gfx.COLOR_INDIGO,
}

-- From cells to pixels.
local function px(x) return BOARD_X + util.round(x * CELL) end
local function py(y) return BOARD_Y + util.round(y * CELL) end
Canvas.px, Canvas.py = px, py

-- How many quarter turns, clockwise, take "to the right" to the way (dx, dy).
function Canvas.turn_of(dx, dy)
  if dx < 0 then return 2 end
  return dy > 0 and 1 or dy < 0 and 3 or 0
end

-- The cell (x, y), full.
function Canvas.fill_cell(x, y, color, alpha)
  gfx.rect_fill(px(x - 1), py(y - 1), CELL, CELL, color, alpha)
end

-- Those of these cells that aren't yours glow green, as the Door of a Boss is under one of them,
-- until you have found it.
function Canvas.glow_over_door(round, cells)
  local board = round.board
  if not board.door or board:is_door_found() then return end
  for _, cell in ipairs(cells) do
    if board:has_floor(cell.x, cell.y) and not board:owns(cell.x, cell.y) then
      Canvas.fill_cell(cell.x, cell.y, Canvas.DOOR, 0.25 + 0.12 * math.sin(round.stats.time * 4))
    end
  end
end

-- Returns a function from the points of an outline to where they are on the screen.
local function placed_at(x, y, angle, scale)
  local cos, sin = math.cos(angle) * scale, math.sin(angle) * scale
  return function(point)
    return x + point[1] * cos - point[2] * sin, y + point[1] * sin + point[2] * cos
  end
end

-- Fills an outline from its middle, so every point has to be in sight of it.
function Canvas.draw_outline(points, x, y, angle, color, alpha, scale)
  local place = placed_at(x, y, angle, scale or 1)
  for i, point in ipairs(points) do
    local x1, y1 = place(point)
    local x2, y2 = place(points[i % #points + 1])
    gfx.tri_fill(x, y, x1, y1, x2, y2, color, alpha)
  end
end

-- The steps, in pixels, to the rim of a disc of this radius.
local function rim_of(radius)
  local steps = {}
  local function is_in(dx, dy) return dx * dx + dy * dy <= radius * radius + 1 end
  for dy = -radius, radius do
    for dx = -radius, radius do
      local is_inner = is_in(dx - 1, dy) and is_in(dx + 1, dy) and is_in(dx, dy - 1) and is_in(dx, dy + 1)
      if is_in(dx, dy) and not is_inner then table.insert(steps, { dx, dy }) end
    end
  end
  return steps
end
local RIMS = {}
for width = 1, 6 do RIMS[width] = rim_of(width) end

-- What reaches `width` pixels out of an outline, as thick on its slanted sides and around its
-- corners as on the others, which a larger copy of it isn't. Draw the outline over it. The
-- color has to be opaque.
function Canvas.draw_edge(points, x, y, angle, color, width)
  local place = placed_at(x, y, angle, 1)
  for i, point in ipairs(points) do
    local x1, y1 = place(point)
    local x2, y2 = place(points[i % #points + 1])
    for _, step in ipairs(RIMS[width]) do
      local dx, dy = step[1], step[2]
      gfx.tri_fill(x + dx, y + dy, x1 + dx, y1 + dy, x2 + dx, y2 + dy, color)
    end
  end
end

-- An eye of `size` pixels that looks along `angle`, white or in that `color`.
function Canvas.draw_eye(x, y, size, angle, alpha, color)
  local look = util.vec_from_angle(angle, size / 2 - 1)
  gfx.rect_fill(x - size / 2, y - size / 2, size, size, color or gfx.COLOR_WHITE, alpha)
  gfx.rect_fill(x - 1 + util.round(look.x), y - 1 + util.round(look.y), 2, 2, gfx.COLOR_BLACK, alpha)
end

-- One drawn cell of a body, with an outline only on its open edges, 1 pixel wide or `width`.
function Canvas.draw_body_cell(cell, body, tx, ty, fill, outline, alpha, width)
  width = width or 1
  local left, top = px(cell.x - 1 + tx), py(cell.y - 1 + ty)
  local function open(dx, dy) return not body[(cell.x + dx) .. "," .. (cell.y + dy)] end
  gfx.rect_fill(left, top, CELL, CELL, fill, alpha)
  if open(-1, 0) then gfx.rect_fill(left, top, width, CELL, outline) end
  if open(1, 0) then gfx.rect_fill(left + CELL - width, top, width, CELL, outline) end
  if open(0, -1) then gfx.rect_fill(left, top, CELL, width, outline) end
  if open(0, 1) then gfx.rect_fill(left, top + CELL - width, CELL, width, outline) end
end

-- All these cells as one body, `tx` and `ty` cells away from them.
function Canvas.draw_body(cells, tx, ty, fill, outline, width)
  local body = {}
  for _, cell in ipairs(cells) do body[cell.x .. "," .. cell.y] = true end
  for _, cell in ipairs(cells) do Canvas.draw_body_cell(cell, body, tx, ty, fill, outline, 1, width) end
end

-- A body Crushed against the edge of the Board: it gets flat, and wider. `crush` has its Pivot
-- (x, y), its `cells` around that, and the way (dx, dy) to the edge. `gone` runs from 0 to 1.
-- Returns where its Pivot is now, in pixels.
local CRUSH_SPREAD = 0.3

function Canvas.draw_crush(crush, gone, fill, outline)
  local flat, wide = 1 - gone, 1 + CRUSH_SPREAD * gone
  local far = 0 -- from its Pivot to the side that is against the edge
  for _, cell in ipairs(crush.cells) do far = math.max(far, cell.x * crush.dx + cell.y * crush.dy + 0.5) end
  local function place(along, across)
    along, across = far - (far - along) * flat, across * wide
    return crush.x + (crush.dx ~= 0 and along * crush.dx or across), crush.y + (crush.dy ~= 0 and along * crush.dy or across)
  end
  local function draw_cells(margin, color)
    for _, cell in ipairs(crush.cells) do
      local along = cell.x * crush.dx + cell.y * crush.dy
      local across = crush.dx ~= 0 and cell.y or cell.x
      local x1, y1 = place(along - 0.5, across - 0.5)
      local x2, y2 = place(along + 0.5, across + 0.5)
      local left, top = px(math.min(x1, x2)) - margin, py(math.min(y1, y2)) - margin
      local right, bottom = px(math.max(x1, x2)) + margin, py(math.max(y1, y2)) + margin
      gfx.rect_fill(left, top, right - left, bottom - top, color)
    end
  end
  draw_cells(1, outline)
  draw_cells(0, fill)
  local x, y = place(0, 0)
  return px(x), py(y)
end

Canvas.HINT_H = 12 -- pixels

-- Where a line of the tutorial can go: at the edge of these rows, or between the two in
-- the middle.
local HINT_PLACES = {
  { row = 1, y = BOARD_Y + 3 },
  { row = Board.ROWS, y = BOARD_Y + Canvas.BOARD_H - 15 },
  { row = (1 + Board.ROWS) / 2, y = BOARD_Y + Canvas.BOARD_H // 2 - 6 },
}

-- The place farthest from everybody. For one player that is never the middle.
function Canvas.hint_y(players)
  local farthest, best = -1, nil
  for _, place in ipairs(HINT_PLACES) do
    local nearest = math.huge
    for _, player in ipairs(players) do nearest = math.min(nearest, math.abs(player.y - place.row)) end
    if nearest > farthest then farthest, best = nearest, place.y end
  end
  return best
end

return Canvas
