-- Draws the Stomper, its shadow and its Shockwave, in the layers that boss.lua lists.

local Canvas = require("src.canvas")
local Plates = require("src.plates")
local Shockwave = require("src.shockwave")
local Tuning = require("src.tuning")

local StomperView = {}

local CELL, px, py = Canvas.CELL, Canvas.px, Canvas.py
local DANGER, DOOR, TEXT = Canvas.DANGER, Canvas.DOOR, Canvas.TEXT
local ARMOR, ARMOR_EDGE = Canvas.ARMOR, Canvas.ARMOR_EDGE
local BOSS, BOSS_EDGE = Canvas.BOSS, Canvas.BOSS_EDGE

-- Where it came down for the last time, as long as its Door isn't found.
function StomperView.on_floor(round)
  local crater = round.boss.crater
  if not crater or round.board:is_door_found() then return end
  local alpha = 0.25 + 0.12 * math.sin(round.stats.time * 4)
  for _, cell in ipairs(crater) do
    if not round.board:owns(cell.x, cell.y) then
      gfx.rect_fill(px(cell.x - 1), py(cell.y - 1), CELL, CELL, DOOR, alpha)
    end
  end
end

-- The shadows of its plates, with a soft edge that gets sharper near the floor.
local function draw_plate_shadows(boss, time, color, darkest)
  local mx, my = boss:cells_centre()
  local x, y = px(mx), py(my)
  local function layer(shadow, grow, alpha)
    local size = util.round(shadow.size) + grow
    gfx.rect_fill(x + util.round(shadow.x) - size // 2, y + util.round(shadow.y) - size // 2, size, size, color, alpha)
  end
  for _, shadow in ipairs(Plates.shadows(boss, time)) do
    if shadow.dark > 0 then
      layer(shadow, 4, 0.3 * darkest * (1 - shadow.dark))
      layer(shadow, 0, darkest * shadow.dark)
    end
  end
end

-- The cells it is about to land on, under its shadow. Those that aren't yours
-- yet glow: filling them hurts it, or saves the others if its armor is closed.
function StomperView.under_lines(round)
  local boss = round.boss
  if boss.mood ~= "aloft" then return end
  local bright = util.flash(boss.wait, boss.wait < 0.8 and 12 or 5)
  local missing = {}
  for _, cell in ipairs(boss:cells()) do
    if not round.board:owns(cell.x, cell.y) then
      table.insert(missing, cell)
      gfx.rect_fill(px(cell.x - 1), py(cell.y - 1), CELL, CELL, DANGER, bright and 0.6 or 0.45)
    end
  end
  draw_plate_shadows(boss, round.stats.time, gfx.COLOR_BLACK, 0.75)
  for _, cell in ipairs(missing) do gfx.rect(px(cell.x - 1), py(cell.y - 1), CELL, CELL, DANGER, bright and 1 or 0.7) end
  local side = Tuning.stomper_side * CELL
  gfx.rect(px(boss.x - 1), py(boss.y - 1), side, side, DANGER)
end

local PATH_GAP, PATH_SPEED = 6, 8 -- cells between two lights that run along a path, and cells per second

-- Where the Shockwave will go, under its shadow: gone once you have filled all of it.
local function draw_wave_paths(round)
  local boss = round.boss
  if boss.mood ~= "aloft" or round.board:owns_all(boss:cells()) then return end
  local alpha = boss.wait < 0.8 and util.flash(boss.wait, 12) and 0.32 or 0.14
  local light = math.floor(round.stats.time * PATH_SPEED) % PATH_GAP
  for _, lane in ipairs(Shockwave.lanes_from(boss)) do
    for step = 1, lane.length do
      local lit = step % PATH_GAP == light
      Canvas.fill_cell(lane.x + lane.dx * step, lane.y + lane.dy * step, DANGER, lit and alpha + 0.14 or alpha)
    end
  end
end

local FRONT_WIDTH = 3 -- pixels

-- The Shockwave: a white front, then cells that glow less and less.
local function draw_wave(wave)
  if not wave then return end
  for _, lane in ipairs(wave.lanes) do
    for step = math.max(1, wave.front - Shockwave.TAIL), math.min(wave.front, lane.length) do
      local x, y = lane.x + lane.dx * step, lane.y + lane.dy * step
      Canvas.fill_cell(x, y, DANGER, 1 - (wave.front - step) / (Shockwave.TAIL + 1))
      if step == wave.front then
        local left = px(x - 1) + (lane.dx > 0 and CELL - FRONT_WIDTH or 0)
        local top = py(y - 1) + (lane.dy > 0 and CELL - FRONT_WIDTH or 0)
        gfx.rect_fill(left, top, lane.dx ~= 0 and FRONT_WIDTH or CELL, lane.dy ~= 0 and FRONT_WIDTH or CELL, TEXT)
      end
    end
  end
end

function StomperView.under_player(round)
  draw_wave_paths(round)
  draw_wave(round.wave)
end

local function draw_plate(x, y, size, color, edge)
  local half = size // 2
  gfx.rect_fill(x - half, y - half, size, size, color)
  gfx.rect_fill(x - half, y - half + size - 2, size, 2, edge)
end

local EYE, PUPIL = 14, 6 -- pixels

-- Its eye looks where it heard you, or else where it is going.
local function draw_its_eye(boss, x, y)
  if boss.mood == "stunned" then
    gfx.rect_fill(x - EYE // 2, y - EYE // 2, EYE, EYE, TEXT)
    for i = -5, 4 do
      gfx.rect_fill(x + i, y + i, 1, 1, gfx.COLOR_BLACK)
      gfx.rect_fill(x + i, y - 1 - i, 1, 1, gfx.COLOR_BLACK)
    end
    return
  end
  local look = { x = boss.dx, y = boss.dy }
  if boss.heard then
    local mx, my = boss:centre()
    look = { x = boss.heard.x - mx, y = boss.heard.y - my }
  end
  look = util.vec_normalize(look)
  gfx.rect_fill(x - EYE // 2, y - EYE // 2, EYE, EYE, TEXT)
  gfx.rect_fill(x - PUPIL // 2 + util.round(look.x * 4), y - PUPIL // 2 + util.round(look.y * 4), PUPIL, PUPIL, gfx.COLOR_BLACK)
end

-- The colors of one plate. `opened` goes from 0 to 1 while the armor opens.
local function plate_colors(boss, plate, opened)
  if boss.mood == "stunned" then return BOSS_EDGE, gfx.COLOR_INDIGO end
  local since = opened - Plates.armor_turn(plate.column, plate.row)
  if opened > 0 and opened < 1 and math.abs(since) < 0.12 then return TEXT, TEXT end -- it is turning
  if since > 0 then return BOSS, BOSS_EDGE end
  return ARMOR, ARMOR_EDGE
end

function StomperView.body(round, juice)
  local boss, time = round.boss, round.stats.time
  local mx, my = boss:cells_centre()
  local x, y = px(mx), py(my)
  local plates = Plates.of(boss, time)
  local eye_x, eye_y, holders = 0, 0, 0
  -- On the way down `under_lines` has drawn them, under you.
  if boss.mood ~= "aloft" then draw_plate_shadows(boss, time, BOSS_EDGE, 0.6) end
  for _, plate in ipairs(plates) do
    local left, top = x + util.round(plate.x), y + util.round(plate.y - plate.up)
    local color, edge = plate_colors(boss, plate, juice.opened)
    draw_plate(left, top, util.round(plate.size), color, edge)
    if Plates.holds_eye(plate.column, plate.row) then
      eye_x, eye_y, holders = eye_x + left, eye_y + top, holders + 1
    end
  end
  -- Across the plates in its middle, wherever those are right now.
  if holders > 0 then draw_its_eye(boss, util.round(eye_x / holders), util.round(eye_y / holders)) end
end

local PLATE_OUTLINE = { { 7, 7 }, { -7, 7 }, { -7, -7 }, { 7, -7 } }

-- Plates that broke off, spinning away.
function StomperView.over_monsters(_, juice)
  for _, piece in ipairs(juice.debris) do
    local gone = 1 - piece.left / piece.duration
    local x, y = px(piece.x + piece.dx * gone), py(piece.y + piece.dy * gone)
    Canvas.draw_outline(PLATE_OUTLINE, x, y, piece.spin * gone, BOSS, math.min(1, 2 * (1 - gone)), 1 - 0.4 * gone)
    if piece.eye then Canvas.draw_eye(x, y, 8, piece.spin * gone) end
  end
end

return StomperView
