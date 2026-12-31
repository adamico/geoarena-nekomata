-- Draws the Rival and its laser, in the layers that boss.lua lists.

local Canvas = require("src.canvas")
local Forms = require("src.forms")
local Tuning = require("src.tuning")

local RivalView = {}

local CELL, px, py = Canvas.CELL, Canvas.px, Canvas.py
local DANGER, TEXT = Canvas.DANGER, Canvas.TEXT
local FILL, STUNNED = gfx.COLOR_INDIGO, gfx.COLOR_DARK_GRAY
local YOURS = gfx.COLOR_BLUE

RivalView.colors = { fill = FILL, edge = gfx.COLOR_DARK_PURPLE }
RivalView.warning = "WHOEVER OWNS THE FLOOR CAN SHOVE!"

local BEAM_TIME = 0.25

function RivalView.on_floor(round)
  if round.board.door then Canvas.glow_over_door(round, { round.board.door }) end
end

-- The row or the column it is about to fire along.
local function draw_line(rival)
  if rival.mood ~= "aiming" then return end
  local alpha = util.flash(rival.wait, 10) and 0.5 or 0.3
  for _, cell in ipairs(rival:line()) do Canvas.fill_cell(cell.x, cell.y, DANGER, alpha) end
end

-- Where it is about to come, as an outline that closes in.
local function draw_landing(rival)
  local time = rival.mood == "arriving" and Tuning.rival_arrival or rival.mood == "returning" and Tuning.rival_return
  if not time then return end
  local lit = util.flash(rival.wait, rival.wait < 1 and 8 or 3)
  for _, cell in ipairs(rival:cells()) do Canvas.fill_cell(cell.x, cell.y, FILL, (lit and 0.6 or 0.35) * (1 - 0.5 * rival.wait / time)) end
end

function RivalView.under_lines(round)
  draw_landing(round.boss)
  draw_line(round.boss)
end

local function draw_crossed_eye(x, y)
  gfx.rect_fill(x - 5, y - 5, 10, 10, TEXT)
  for i = -3, 2 do
    gfx.rect_fill(x + i, y + i, 1, 1, gfx.COLOR_BLACK)
    gfx.rect_fill(x + i, y - 1 - i, 1, 1, gfx.COLOR_BLACK)
  end
end

-- It looks at what it heard or aims at, or else where it goes.
local function draw_its_eye(rival, x, y)
  if rival.mood == "stunned" then
    draw_crossed_eye(x, y)
    return
  end
  local look_x, look_y = rival.dx, rival.dy
  if rival.mood == "aiming" then
    look_x, look_y = rival.aim[1], rival.aim[2]
  elseif rival.heard then
    look_x, look_y = rival.heard.x - rival.x + 0.5, rival.heard.y - rival.y + 0.5
  end
  Canvas.draw_eye(x, y, 10, math.atan(look_y, look_x))
end

-- On its way down it follows the Shove and shrinks to nothing. `gone` runs from 0 to 1.
local function draw_falling(rival, gone)
  if gone >= 1 then return end
  local scale = 1 - gone * gone
  local slid = 1 - (1 - gone) ^ 2
  local x, y = px(rival.x - 0.5 + rival.thrown.x * slid), py(rival.y - 0.5 + rival.thrown.y * slid)
  local side = math.ceil(CELL * scale)
  for _, cell in ipairs(Forms.cells(rival.size, rival.rotation, 0, 0)) do
    gfx.rect_fill(util.round(x + (cell.x - 0.5) * CELL * scale), util.round(y + (cell.y - 0.5) * CELL * scale), side, side, FILL)
  end
  if scale > 0.4 then draw_crossed_eye(x, y) end
end

local function draw_crushed(rival, gone)
  if gone >= 1 then return end
  local crush = {
    x = rival.x - 0.5, y = rival.y - 0.5, dx = rival.thrown.x, dy = rival.thrown.y,
    cells = Forms.cells(rival.size, rival.rotation, 0, 0),
  }
  local x, y = Canvas.draw_crush(crush, gone, FILL, TEXT)
  if gone < 0.4 then draw_crossed_eye(x, y) end
end

-- How it goes after a Shove that cost it a Form, `time` seconds ago.
local function draw_thrown(rival, time)
  if rival.thrown.is_crush then
    draw_crushed(rival, time / Tuning.shove_crush)
  else
    draw_falling(rival, time / Tuning.rival_falling)
  end
end

-- The Form it is about to have again, around the one it has.
local function draw_growth(rival)
  local lit = util.flash(rival.tremble, 8)
  for _, cell in ipairs(Forms.cells(rival:next_size(), rival.rotation, rival.x, rival.y)) do
    if not rival:covers(cell.x, cell.y) then Canvas.fill_cell(cell.x, cell.y, DANGER, lit and 0.45 or 0.2) end
  end
end

function RivalView.body(round)
  local rival = round.boss
  if rival.mood == "falling" then
    draw_thrown(rival, Tuning.rival_falling - rival.wait)
  elseif rival.mood == "destroyed" then
    draw_thrown(rival, (rival.wave or 0) / Tuning.rival_wave)
  end
  if not rival:is_on_floor() then return end
  local tx, ty = rival:trail()
  if rival.tremble then
    draw_growth(rival)
    tx = tx + (util.flash(rival.tremble, 15) and 1 or -1) / CELL
  end
  -- Your color around it means that you can Shove it, from one side at least.
  local can_shove = rival:can_be_shoved(round)
  local fill = rival.mood == "stunned" and STUNNED or FILL
  Canvas.draw_body(rival:cells(), tx, ty, fill, can_shove and YOURS or TEXT, can_shove and 2 or 1)
  if rival.mood == "capturing" then
    local height = math.ceil(CELL * (1 - rival.wait / rival.wait_time))
    for _, cell in ipairs(rival:cells()) do
      gfx.rect_fill(px(cell.x - 1), py(cell.y) - height, CELL, height, gfx.COLOR_DARK_PURPLE, 0.75)
    end
  end
  draw_its_eye(rival, px(rival.x - 0.5 + tx), py(rival.y - 0.5 + ty))
end

function RivalView.over_monsters(round, juice)
  local beam = juice.beam
  local gone = beam and (round.stats.time - beam.at) / BEAM_TIME
  if not beam or gone >= 1 or #beam.cells == 0 then return end
  local first, last = beam.cells[1], beam.cells[#beam.cells]
  local width = util.round(10 * (1 - gone))
  local left, right = math.min(first.x, last.x), math.max(first.x, last.x)
  local top, bottom = math.min(first.y, last.y), math.max(first.y, last.y)
  local function bar(thick, color)
    if beam.is_level then
      gfx.rect_fill(px(left - 1), py(top - 0.5) - thick // 2, (right - left + 1) * CELL, thick, color)
    else
      gfx.rect_fill(px(left - 0.5) - thick // 2, py(top - 1), thick, (bottom - top + 1) * CELL, color)
    end
  end
  bar(width, DANGER)
  bar(math.max(1, width // 2), TEXT)
end

return RivalView
