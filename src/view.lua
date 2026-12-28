-- Draws a round. The board fills the 320x180 screen under a score strip:
-- 18 x 10 cells of 16 pixels. One hue means one thing: blue is you and your
-- ground, orange is your Partner, red and pink are monsters, yellow is loot.
-- Whatever is about to hurt you is red, whichever monster it comes from.
-- The exception is orange next to yellow, which is loot too: it outlines the Shards
-- on the floor and fills what is left to buy in the lit Slot.

local Board = require("src.board")
local Forms = require("src.forms")
local Outlines = require("src.outlines")
local Plates = require("src.plates")
local PowerBar = require("src.power_bar")
local Shockwave = require("src.shockwave")
local Tuning = require("src.tuning")

local View = {}

local CELL = 16
local BOARD_X, BOARD_Y = 16, 19
local BOARD_W, BOARD_H = Board.COLS * CELL, Board.ROWS * CELL

local FLOOR, GRID = gfx.COLOR_BLACK, gfx.COLOR_DARK_GRAY
local PIT_RIM, PIT_SHADE = gfx.COLOR_LIGHT_GRAY, gfx.COLOR_DARK_GRAY
local GROUND, GROUND_GRID = gfx.COLOR_DARK_BLUE, gfx.COLOR_BLUE
local BODY, BODY_CORE = gfx.COLOR_BLUE, gfx.COLOR_WHITE
local BODY_COLORS = { BODY, gfx.COLOR_ORANGE } -- of each player
local MONSTER_COLORS = { hunter = gfx.COLOR_RED, dasher = gfx.COLOR_PINK }
local ARMOR, ARMOR_EDGE = gfx.COLOR_LIGHT_GRAY, gfx.COLOR_INDIGO
local CRACKED = gfx.COLOR_RED
local BOSS, BOSS_EDGE = gfx.COLOR_RED, gfx.COLOR_DARK_PURPLE
local DANGER, LOOT = gfx.COLOR_RED, gfx.COLOR_YELLOW
local SHIELD_ALPHA = 0.85 -- much lower and the blue underneath turns it green
-- Which cell of the Square each shield lights: its corners, clockwise from the top
-- left. The other forms light their cells in order.
local SQUARE_SHIELDS = { 1, 3, 9, 7 }
local DOOR = gfx.COLOR_GREEN
local SPREE = gfx.COLOR_GREEN
local TEXT, DIM = gfx.COLOR_WHITE, gfx.COLOR_INDIGO
-- The signs of the Power Bar's slots, drawn by hand: the font only scales in
-- whole steps.
local SLOT_SIGNS = {
  piece = {
    "......",
    ".####.",
    "######",
    "######",
    "######",
    "######",
    "######",
    ".####.",
    "......",
  },
  shield = {
    "##..##",
    "######",
    "######",
    "######",
    "######",
    "######",
    ".####.",
    ".####.",
    "..##..",
  },
  capture = {
    ".####.",
    "######",
    "##..##",
    "##....",
    "##....",
    "##....",
    "##..##",
    "######",
    ".####.",
  },
  speed = {
    ".#####",
    "######",
    "##....",
    "#####.",
    ".#####",
    "....##",
    "....##",
    "######",
    "#####.",
  },
  laser = {
    "##....",
    "##....",
    "##....",
    "##....",
    "##....",
    "##....",
    "##....",
    "######",
    "######",
  },
}

local function px(x) return BOARD_X + util.round(x * CELL) end
local function py(y) return BOARD_Y + util.round(y * CELL) end

local function text_centred(text, x, y, color, scale, alpha)
  scale = scale or 1
  local w = neko.measure_text(text, scale)
  gfx.text_ex(text, util.round(x - w / 2), y, scale, 0, color, alpha or 1, 0)
end
View.text_centred = text_centred

local SHADE_HEIGHT = 5

-- Missing floor: as black as what surrounds the board, with the same light rim,
-- and the side of the floor in view under its top edge.
local function draw_pit_cell(board, x, y)
  local left, top = px(x - 1), py(y - 1)
  gfx.rect_fill(left, top, CELL, CELL, gfx.COLOR_BLACK)
  if not board:is_pit(x, y - 1) then
    gfx.rect_fill(left, top, CELL, SHADE_HEIGHT, PIT_SHADE)
    gfx.rect_fill(left, top, CELL, 1, PIT_RIM)
  end
  if not board:is_pit(x, y + 1) then gfx.rect_fill(left, top + CELL - 1, CELL, 1, PIT_RIM) end
  if not board:is_pit(x - 1, y) then gfx.rect_fill(left, top, 1, CELL, PIT_RIM) end
  if not board:is_pit(x + 1, y) then gfx.rect_fill(left + CELL - 1, top, 1, CELL, PIT_RIM) end
end

local STRIPE_GAP = 4 -- pixels, a part of CELL so that the stripes go on from cell to cell

-- Red stripes over a cracked cell. They drain to the bottom as it mends.
local function draw_cracks(board, x, y, left, top)
  local height = math.ceil(CELL * board.cracks[board:index(x, y)] / Tuning.crack_time)
  for row = CELL - height, CELL - 1 do
    for column = (STRIPE_GAP - 1 - row) % STRIPE_GAP, CELL - 1, STRIPE_GAP do
      gfx.rect_fill(left + column, top + row, 1, 1, CRACKED, 0.7)
    end
  end
end

local SOON = 1 -- the last second of a warning, when it flashes faster

-- How far a shaking cell is from its place, in pixels. Each cell goes its own way.
local function tremor(collapse, x, y)
  if not collapse or not collapse:is_shaking(x, y) then return 0, 0 end
  local reach, phase = collapse.left < SOON and 2 or 1, collapse.left * 40 + x * 2.3 + y * 3.7
  return util.round(reach * math.sin(phase)), util.round(reach * math.cos(phase * 1.3))
end

local SINK_TIME = 0.4 -- how long a fallen cell can be seen going down

-- A fallen cell gets smaller at first, then it is a pit. A shade of your color stays where
-- it is still yours.
local function draw_fallen_cell(board, collapse, x, y)
  draw_pit_cell(board, x, y)
  local left, top = px(x - 1), py(y - 1)
  local is_yours = board:owns(x, y)
  if is_yours then gfx.rect_fill(left + 1, top + 1, CELL - 2, CELL - 2, GROUND, 0.4) end
  local sunk = (Tuning.collapse_gone - collapse.left) / SINK_TIME
  if sunk >= 1 then return end
  local side = util.round(CELL * (1 - sunk))
  local inset = (CELL - side) // 2
  gfx.rect_fill(left + inset, top + inset, side, side, is_yours and GROUND or GRID)
end

-- The frame of a patch: red while it shakes, and light just before it is back. Nothing else
-- that is red is only a frame.
local function draw_collapse(collapse)
  if not collapse or collapse.mood == "still" then return end
  local is_shaking, is_soon = collapse.mood == "shaking", collapse.left < SOON
  if not is_shaking and not is_soon then return end
  local color = is_shaking and DANGER or PIT_RIM
  local alpha = util.flash(collapse.left, is_soon and 10 or 4) and 1 or 0.5
  local patch = collapse.patch
  local left, top, w, h = px(patch.x - 1), py(patch.y - 1), patch.w * CELL, patch.h * CELL
  gfx.rect(left, top, w, h, color, alpha)
  gfx.rect(left + 1, top + 1, w - 2, h - 2, color, alpha)
end

local function draw_floor(board, collapse)
  gfx.rect_fill(BOARD_X, BOARD_Y, BOARD_W, BOARD_H, FLOOR)
  for y = 1, board.rows do
    for x = 1, board.cols do
      local shift_x, shift_y = tremor(collapse, x, y)
      local left, top = px(x - 1) + shift_x, py(y - 1) + shift_y
      if board:is_fallen(x, y) then
        draw_fallen_cell(board, collapse, x, y)
      elseif board:is_pit(x, y) then
        draw_pit_cell(board, x, y)
      elseif board:owns(x, y) then
        gfx.rect_fill(left, top, CELL, CELL, GROUND)
        gfx.rect(left, top, CELL, CELL, GROUND_GRID, 0.25)
      else
        gfx.rect(left, top, CELL, CELL, GRID, 0.35)
        if board:is_cracked(x, y) then draw_cracks(board, x, y, left, top) end
        local progress = board:capture_progress(x, y)
        if progress > 0 then
          -- The cell fills from the bottom, and fades as the progress runs out.
          local height = math.ceil(CELL * progress)
          local left_over = board.linger[board:index(x, y)] / Tuning.linger
          gfx.rect_fill(left, top + CELL - height, CELL, height, GROUND, 0.35 + 0.65 * left_over)
        end
      end
    end
  end
  gfx.rect(BOARD_X - 1, BOARD_Y - 1, BOARD_W + 2, BOARD_H + 2, gfx.COLOR_LIGHT_GRAY)
end

-- A shine that sweeps across the cell, from its top left to its bottom right.
local GLINT_WIDTH = 4

local function draw_glint(glint)
  if not glint then return end
  local left, top = px(glint.x - 1), py(glint.y - 1)
  local front = util.round((1 - glint.left / Tuning.glint_time) * (2 * CELL + GLINT_WIDTH))
  for row = 0, CELL - 1 do
    local from = math.max(0, front - row - GLINT_WIDTH)
    local to = math.min(CELL, front - row)
    if to > from then gfx.rect_fill(left + from, top + row, to - from, 1, LOOT, 0.8) end
  end
end

-- The Door, once found. It fills from the bottom while you leave.
local function draw_door(round)
  local door = round.board.door
  if not round.board:is_door_open() then return end
  local left, top = px(door.x - 1), py(door.y - 1)
  local leaving = 0
  for _, player in ipairs(round:players_inside()) do leaving = math.max(leaving, player.leaving) end
  local height = math.ceil((CELL - 4) * leaving)
  gfx.rect_fill(left + 2, top + 2, CELL - 4, CELL - 4, gfx.COLOR_BLACK, 0.7)
  gfx.rect_fill(left + 2, top + CELL - 2 - height, CELL - 4, height, DOOR)
  gfx.rect(left, top, CELL, CELL, DOOR)
  gfx.rect(left + 1, top + 1, CELL - 2, CELL - 2, DOOR, util.flash(round.stats.time, 2) and 1 or 0.4)
end

-- Where the Boss came down for the last time, as long as its Door isn't found.
local function draw_crater(round)
  if #round.crater == 0 or round.board:is_door_found() then return end
  local alpha = 0.25 + 0.12 * math.sin(round.stats.time * 4)
  for _, cell in ipairs(round.crater) do
    if not round.board:owns(cell.x, cell.y) then
      gfx.rect_fill(px(cell.x - 1), py(cell.y - 1), CELL, CELL, DOOR, alpha)
    end
  end
end

local function draw_flashes(flashes)
  for _, flash in ipairs(flashes) do
    local half = CELL / 2
    gfx.rect_fill(px(flash.x) - half, py(flash.y) - half, CELL, CELL, flash.color or TEXT, flash.left / flash.duration)
  end
end

-- A shard on the floor: a small bobbing diamond.
local function draw_drops(drops, time)
  for _, drop in ipairs(drops) do
    local x, y = px(drop.x - 0.5), py(drop.y - 0.5) + util.round(math.sin(time * 5 + drop.x))
    for row = -5, 5 do
      local half = 5 - math.abs(row)
      gfx.rect_fill(x - half, y + row, 2 * half + 1, 1, gfx.COLOR_ORANGE)
      if half > 0 then gfx.rect_fill(x - half + 1, y + row, 2 * half - 1, 1, LOOT) end
    end
  end
end

local function draw_warnings(warnings)
  for _, warning in ipairs(warnings) do
    local x, y, color = px(warning.x), py(warning.y), MONSTER_COLORS[warning.kind.kind]
    gfx.circ(x, y, 3 + 8 * warning.left / Tuning.spawn_warning, color)
    if util.flash(warning.left, 6) then
      gfx.line(x - 3, y - 3, x + 4, y + 4, color)
      gfx.line(x + 3, y - 3, x - 4, y + 4, color)
    end
  end
end

-- One drawn cell of the body, with an outline only on its open edges.
local function draw_body_cell(cell, body, tx, ty, fill, outline, alpha)
  local left, top = px(cell.x - 1 + tx), py(cell.y - 1 + ty)
  local function open(dx, dy) return not body[(cell.x + dx) .. "," .. (cell.y + dy)] end
  gfx.rect_fill(left, top, CELL, CELL, fill, alpha)
  if open(-1, 0) then gfx.rect_fill(left, top, 1, CELL, outline) end
  if open(1, 0) then gfx.rect_fill(left + CELL - 1, top, 1, CELL, outline) end
  if open(0, -1) then gfx.rect_fill(left, top, CELL, 1, outline) end
  if open(0, 1) then gfx.rect_fill(left, top + CELL - 1, CELL, 1, outline) end
end

local function draw_player(player, board)
  if player.invulnerable > 0 and util.flash(player.invulnerable, 12) then return end
  local cells, body = player:cells(), {}
  for _, cell in ipairs(cells) do body[cell.x .. "," .. cell.y] = true end
  local tx, ty = player:trail()
  local color = BODY_COLORS[player.number]
  -- A white outline means you can be hurt. Hidden, the body is see-through too.
  local outline = player:is_safe(board) and color or BODY_CORE
  local alpha = player:is_hidden(board) and 0.3 or 1
  local shielded = {}
  for shield = 1, player.shields do
    shielded[player.size == Forms.SQUARE and SQUARE_SHIELDS[shield] or shield] = true
  end
  for i, cell in ipairs(cells) do
    draw_body_cell(cell, body, tx, ty, color, outline, alpha)
    if shielded[i] then
      -- Inside the outline, which still has to say whether you can be hurt.
      gfx.rect_fill(px(cell.x - 1 + tx) + 1, py(cell.y - 1 + ty) + 1, CELL - 2, CELL - 2, LOOT, SHIELD_ALPHA * alpha)
    end
    if player.capturing then
      local height = math.ceil(CELL * board:capture_progress(cell.x, cell.y))
      gfx.rect_fill(px(cell.x - 1), py(cell.y) - height, CELL, height, BODY_CORE, 0.6)
    end
  end
  local x, y = px(player.x - 0.5 + tx), py(player.y - 0.5 + ty)
  gfx.rect_fill(x - 2, y - 2, 4, 4, BODY_CORE)
end

local function draw_noise(player, time)
  local noise = player:noise()
  if noise == 0 then return end
  local x, y = player:centre()
  local wave = time * 1.5 % 1
  gfx.circ(px(x), py(y), noise * CELL, LOOT, 0.35)
  gfx.circ(px(x), py(y), noise * CELL * wave, LOOT, 0.35 * (1 - wave))
end

local MOOD_SIGNS = { curious = "?", angry = "!" }

-- Fills an outline from its middle, so every point has to be in sight of it.
local function draw_outline(points, x, y, angle, color, alpha, scale)
  scale = scale or 1
  local cos, sin = math.cos(angle) * scale, math.sin(angle) * scale
  local function place(point)
    return x + point[1] * cos - point[2] * sin, y + point[1] * sin + point[2] * cos
  end
  for i, point in ipairs(points) do
    local x1, y1 = place(point)
    local x2, y2 = place(points[i % #points + 1])
    gfx.tri_fill(x, y, x1, y1, x2, y2, color, alpha)
  end
end

-- An eye of `size` pixels that looks along `angle`.
local function draw_eye(x, y, size, angle, alpha)
  local look = util.vec_from_angle(angle, size / 2 - 1)
  gfx.rect_fill(x - size / 2, y - size / 2, size, size, gfx.COLOR_WHITE, alpha)
  gfx.rect_fill(x - 1 + util.round(look.x), y - 1 + util.round(look.y), 2, 2, gfx.COLOR_BLACK, alpha)
end

local HUNTER_EDGE = 1.4 -- how much wider than a Hunter its dark edge is

-- It sees all around, so its body never turns: only its eye says where it goes.
-- `edged` gives it a dark edge, to stand out from the plates of a Boss as red as it is.
local function draw_hunter(hunter, outline, edged)
  local x, y = px(hunter.x), py(hunter.y)
  if edged then draw_outline(outline, x, y, 0, gfx.COLOR_BLACK, 1, HUNTER_EDGE) end
  draw_outline(outline, x, y, 0, hunter.flash > 0 and TEXT or MONSTER_COLORS.hunter)
  draw_eye(x, y, 6, hunter.angle)
  local sign = MOOD_SIGNS[hunter.mood]
  if not sign then return end
  if edged then gfx.rect_fill(x - 4, y - 21, 7, 11, gfx.COLOR_BLACK) end -- just around the sign
  gfx.text(sign, x - 2, y - 21, hunter.mood == "angry" and DANGER or LOOT)
end

-- The line an aiming Dasher will take, as far as it will go.
local function draw_dash_line(dasher, round)
  if dasher.mood ~= "aiming" then return end
  local end_x, end_y = dasher:dash_end(round)
  local left, top = math.min(dasher.goal_x, end_x) - 0.5, math.min(dasher.goal_y, end_y) - 0.5
  local right, bottom = math.max(dasher.goal_x, end_x) + 0.5, math.max(dasher.goal_y, end_y) + 0.5
  local alpha = util.flash(dasher.wait, 10) and 0.45 or 0.25
  gfx.rect_fill(px(left), py(top), (right - left) * CELL, (bottom - top) * CELL, DANGER, alpha)
end

local GHOST_SIDE = 14 -- pixels, as all that follow
local ECHO_GAP = 6 -- between two of the copies it leaves behind
local ECHO_GROWTH = 8 -- how much wider a copy gets while it waits
local FAST_SLIDE = 4 -- from this slide on, one more copy follows it

-- A hollow square around (x, y).
local function draw_hollow(x, y, side, alpha)
  gfx.rect(util.round(x - side / 2), util.round(y - side / 2), side, side, TEXT, alpha)
end

-- Copies of the Ghost: they follow it while it slides, and spread from it while it waits.
local function draw_echoes(ghost, x, y, time)
  if ghost.mood == "pausing" then
    local gone = time * 1.6 % 1
    draw_hollow(x, y, util.round(GHOST_SIDE + gone * ECHO_GROWTH), 0.5 * (1 - gone))
    return
  end
  local back_x, back_y = px(ghost.from_x) - x, py(ghost.from_y) - y
  local covered = math.abs(back_x) + math.abs(back_y) -- one of them is 0
  for i = ghost.slides < FAST_SLIDE and 2 or 3, 1, -1 do
    local behind = i * ECHO_GAP
    if behind <= covered then
      local part = behind / covered
      draw_hollow(x + back_x * part, y + back_y * part, GHOST_SIDE - 2 * i, 0.7 - 0.18 * i)
    end
  end
end

-- What is left of a lost Dot: a hollow square, unlike any Monster. Its eye looks at
-- you while it pauses.
local function draw_ghost(round)
  local ghost, time = round.ghost, round.stats.time
  if not ghost then return end
  local x, y = px(ghost.x), py(ghost.y)
  local at_x, at_y = ghost.to_x, ghost.to_y
  if ghost.mood == "pausing" then
    local player = round:nearest_player(ghost.x, ghost.y)
    at_x, at_y = player.x - 0.5, player.y - 0.5
  end
  draw_echoes(ghost, x, y, time)
  local left, top = util.round(x - GHOST_SIDE / 2), util.round(y - GHOST_SIDE / 2)
  gfx.rect_fill(left - 1, top - 1, GHOST_SIDE + 2, GHOST_SIDE + 2, gfx.COLOR_BLACK, 0.7)
  gfx.rect(left, top, GHOST_SIDE, GHOST_SIDE, TEXT)
  gfx.rect(left + 1, top + 1, GHOST_SIDE - 2, GHOST_SIDE - 2, TEXT)
  local look = util.vec_from_angle(math.atan(at_y - ghost.y, at_x - ghost.x), 2)
  gfx.rect_fill(left + 5 + util.round(look.x), top + 5 + util.round(look.y), 4, 4, DANGER)
end

local TREMBLE_TIME = 0.35 -- the end of its warning

-- Resting, it is dim: it can't notice you.
local function draw_dasher(dasher, outline)
  local x, y, angle = px(dasher.x), py(dasher.y), dasher.angle
  if dasher.mood == "aiming" and dasher.wait < TREMBLE_TIME and util.flash(dasher.wait, 10) then
    x, y = x + math.abs(dasher.dy), y + math.abs(dasher.dx)
  end
  local alpha = dasher.mood == "resting" and 0.5 or 1
  draw_outline(outline, x, y, angle, dasher.flash > 0 and TEXT or MONSTER_COLORS.dasher, alpha)
  draw_eye(x - dasher.dx, y - dasher.dy, 4, angle, alpha)
  local sign = dasher.mood == "lining_up" and "?" or dasher.mood == "aiming" and "!"
  if sign then gfx.text(sign, x - 2, y - 21, sign == "!" and DANGER or LOOT) end
end

-- Dropped Dashers slide out over the pit, spinning, and shrink to nothing.
local function draw_falls(falls)
  for _, fall in ipairs(falls) do
    local left = fall.left / fall.duration
    local gone = 1 - left
    -- Out first, down after: it is over the pit before it gets small.
    local slid, scale = 1 - left * left, 1 - gone * gone
    local x, y, angle = px(fall.x + fall.dx * slid), py(fall.y + fall.dy * slid), fall.angle + 2 * math.pi * gone
    draw_outline(Outlines.at_rest("dasher"), x, y, angle, MONSTER_COLORS.dasher, 1, scale)
    if scale > 0.5 then draw_eye(x, y, 4, angle) end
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

-- The cells the Stomper is about to land on, under its shadow. Those that aren't yours
-- yet glow: filling them hurts it, or saves the others if its armor is closed.
local function draw_stomp_zone(round)
  local boss = round.boss
  if not boss or boss.mood ~= "aloft" then return end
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

local function fill_cell(x, y, color, alpha)
  gfx.rect_fill(px(x - 1), py(y - 1), CELL, CELL, color, alpha)
end

local PATH_GAP, PATH_SPEED = 6, 8 -- cells between two lights that run along a path, and cells per second

-- Where the Shockwave will go, under its shadow: gone once you have filled all of it.
local function draw_wave_paths(round)
  local boss = round.boss
  if not boss or boss.mood ~= "aloft" or round.board:owns_all(boss:cells()) then return end
  local alpha = boss.wait < 0.8 and util.flash(boss.wait, 12) and 0.32 or 0.14
  local light = math.floor(round.stats.time * PATH_SPEED) % PATH_GAP
  for _, lane in ipairs(Shockwave.lanes_from(boss)) do
    for step = 1, lane.length do
      local lit = step % PATH_GAP == light
      fill_cell(lane.x + lane.dx * step, lane.y + lane.dy * step, DANGER, lit and alpha + 0.14 or alpha)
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
      fill_cell(x, y, DANGER, 1 - (wave.front - step) / (Shockwave.TAIL + 1))
      if step == wave.front then
        local left = px(x - 1) + (lane.dx > 0 and CELL - FRONT_WIDTH or 0)
        local top = py(y - 1) + (lane.dy > 0 and CELL - FRONT_WIDTH or 0)
        gfx.rect_fill(left, top, lane.dx ~= 0 and FRONT_WIDTH or CELL, lane.dy ~= 0 and FRONT_WIDTH or CELL, TEXT)
      end
    end
  end
end

local function draw_plate(x, y, size, color, edge)
  local half = size // 2
  gfx.rect_fill(x - half, y - half, size, size, color)
  gfx.rect_fill(x - half, y - half + size - 2, size, 2, edge)
end

local EYE, PUPIL = 14, 6 -- pixels

-- Its eye looks where it heard you, or else where it is going.
local function draw_stomper_eye(boss, x, y)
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

local function draw_stomper(boss, time, opened)
  local mx, my = boss:cells_centre()
  local x, y = px(mx), py(my)
  local plates = Plates.of(boss, time)
  local eye_x, eye_y, holders = 0, 0, 0
  -- On the way down draw_stomp_zone has drawn them, under you.
  if boss.mood ~= "aloft" then draw_plate_shadows(boss, time, BOSS_EDGE, 0.6) end
  for _, plate in ipairs(plates) do
    local left, top = x + util.round(plate.x), y + util.round(plate.y - plate.up)
    local color, edge = plate_colors(boss, plate, opened)
    draw_plate(left, top, util.round(plate.size), color, edge)
    if Plates.holds_eye(plate.column, plate.row) then
      eye_x, eye_y, holders = eye_x + left, eye_y + top, holders + 1
    end
  end
  -- Across the plates in its middle, wherever those are right now.
  if holders > 0 then draw_stomper_eye(boss, util.round(eye_x / holders), util.round(eye_y / holders)) end
end

local PLATE_OUTLINE = { { 7, 7 }, { -7, 7 }, { -7, -7 }, { 7, -7 } }

-- Plates that broke off, spinning away.
local function draw_debris(debris)
  for _, piece in ipairs(debris) do
    local gone = 1 - piece.left / piece.duration
    local x, y = px(piece.x + piece.dx * gone), py(piece.y + piece.dy * gone)
    draw_outline(PLATE_OUTLINE, x, y, piece.spin * gone, BOSS, math.min(1, 2 * (1 - gone)), 1 - 0.4 * gone)
    if piece.eye then draw_eye(x, y, 8, piece.spin * gone) end
  end
end

local DRAW_MONSTER = { hunter = draw_hunter, dasher = draw_dasher }

local function draw_shots(shots)
  for _, shot in ipairs(shots) do
    local x, y = px(shot.x), py(shot.y)
    gfx.line_ex(x, y, x - shot.dx * 6, y - shot.dy * 6, 2, BODY_CORE)
  end
end

local function draw_floats(floats)
  for _, float in ipairs(floats) do
    local rise = (1 - float.left / float.duration) * 10
    local half = neko.measure_text(float.text) / 2
    -- Inside the board, clear of the Lives in the margin.
    local x = util.clamp(px(float.x), BOARD_X + half + 1, BOARD_X + BOARD_W - half - 1)
    local y = math.max(18, util.round(py(float.y) - 12 - rise))
    -- A black outline keeps it readable over anything.
    for dy = -1, 1 do
      for dx = -1, 1 do
        if dx ~= 0 or dy ~= 0 then text_centred(float.text, x + dx, y + dy, gfx.COLOR_BLACK) end
      end
    end
    text_centred(float.text, x, y, float.color)
  end
end

local function draw_slot_sign(slot, x, y, color)
  for row, pixels in ipairs(SLOT_SIGNS[slot]) do
    for first, run in pixels:gmatch("()(#+)") do
      gfx.rect_fill(x + first - 1, y + row - 1, #run, 1, color)
    end
  end
end

-- How much of a slot you have, and the most you could have now.
local function slot_fill(player, slot)
  if slot == "piece" then return player.size - Forms.DOT, Forms.SQUARE - Forms.DOT end
  if slot == "shield" then return player.shields, player:most_shields() end
  return player:rank(slot), Tuning.max_rank
end

-- The two shapes of a slot, in pixels: with its pips beside its sign for a bar that lies
-- in the strip, or below it for one that stands in a margin.
local LYING = { w = 24, h = 15, sign_y = 3, pip_x = 14, pip_w = 7 }
local UPRIGHT = { w = 14, h = 30, sign_y = 4, pip_x = 3, pip_w = 8 }

-- Each slot is a box with its sign and a pip for each thing bought. The lit one
-- is filled, or only outlined when it is maxed and can't be bought.
local function draw_slot(player, place, x, y, shape)
  local slot = PowerBar.SLOTS[place]
  local lit, maxed = player.bar.lit == place, player:is_maxed(slot)
  local filled = lit and not maxed
  if filled then gfx.rect_fill(x, y, shape.w, shape.h, LOOT) end
  gfx.rect(x, y, shape.w, shape.h, lit and LOOT or gfx.COLOR_DARK_GRAY)
  local have, most = slot_fill(player, slot)
  local ink = filled and gfx.COLOR_BLACK or maxed and gfx.COLOR_DARK_GRAY or have > 0 and LOOT or DIM
  draw_slot_sign(slot, x + 4, y + shape.sign_y, ink)
  for pip = 1, most do
    local pip_y = y + shape.h - 1 - pip * 3
    local color = filled and (pip <= have and gfx.COLOR_BLACK or gfx.COLOR_ORANGE) or pip <= have and LOOT or DIM
    gfx.rect_fill(x + shape.pip_x, pip_y, shape.pip_w, 2, color, pip <= have and 1 or 0.6)
  end
end

local BAR_X = 142

-- For someone who plays alone, in the strip.
local function draw_power_bar(player)
  for place in ipairs(PowerBar.SLOTS) do draw_slot(player, place, BAR_X + (place - 1) * (LYING.w + 1), 2, LYING) end
end

local MARGIN_W = BOARD_X - 1 -- up to the line around the board
local MARGIN_BARS = { 0, neko.GAME_W - UPRIGHT.w } -- the left side of each player's bar

-- For each of two players, in the margin on their side and under a line in their color.
local function draw_margins(players)
  local top = BOARD_Y - 1
  for number, player in ipairs(players) do
    local x = MARGIN_BARS[number]
    -- Over the part of the noise ring that spills onto it.
    gfx.rect_fill(number == 1 and 0 or neko.GAME_W - MARGIN_W, top, MARGIN_W, neko.GAME_H - top, gfx.COLOR_BLACK)
    gfx.rect_fill(x, top, UPRIGHT.w, 3, BODY_COLORS[number])
    for place in ipairs(PowerBar.SLOTS) do
      draw_slot(player, place, x, top + 5 + (place - 1) * (UPRIGHT.h + 1), UPRIGHT)
    end
  end
end

-- Your ground: the bar is full at the goal.
local function draw_share(board)
  local share, goal = board:share(), board.goal
  gfx.rect(16, 5, 82, 8, DIM)
  gfx.rect_fill(17, 6, util.round(80 * math.min(1, share / goal)), 6, BODY)
  gfx.text(("%d/%d%%"):format(math.floor(share * 100 + 1e-6), util.round(goal * 100)), 102, 3, TEXT)
end

-- One plate for each Stomp the Boss can still take, over your share. The line in the
-- middle of the bar is where its armor opens.
local function draw_boss_state(round)
  local armored = round:is_boss_armored()
  for i = 1, Tuning.stomper_toughness do
    local left = 16 + (i - 1) * 17
    if i <= round.boss.toughness then
      gfx.rect_fill(left, 2, 14, 6, armored and ARMOR or BOSS)
      gfx.rect_fill(left, 7, 14, 1, armored and ARMOR_EDGE or BOSS_EDGE)
    else
      gfx.rect(left, 2, 14, 6, gfx.COLOR_DARK_GRAY)
    end
  end
  local share, armor = round.board:share(), round.board.armor
  gfx.rect(16, 10, 82, 7, DIM)
  gfx.rect_fill(17, 11, util.round(80 * math.min(1, share / (2 * armor))), 5, BODY)
  gfx.rect_fill(57, 9, 1, 9, TEXT)
  local label = ("%d/%d%%"):format(math.floor(share * 100 + 1e-6), util.round(armor * 100))
  gfx.text(label, 102, 7, armored and TEXT or LOOT)
end

-- After the Goal there is only the Door to say something about, and how much of the
-- board you own.
local function draw_door_state(board)
  gfx.text(board:is_door_found() and "HOLD TO LEAVE" or "FIND THE DOOR", 16, 3, DOOR)
  gfx.text(("%d%%"):format(math.floor(board:share() * 100 + 1e-6)), 112, 3, TEXT)
end

local function draw_hurry(hurry)
  if not hurry or not util.flash(hurry, 4) then return end
  local y = BOARD_Y + BOARD_H // 2 - 10
  gfx.rect_fill(90, y - 3, 140, 24, gfx.COLOR_BLACK, 0.65)
  text_centred("HURRY UP", 160, y - 5, DANGER, 2)
end

local NAME_TIME, NAME_FADE = 2.8, 0.4 -- seconds, over before the Boss's first shadow

-- The Boss's name and a warning, as its board begins.
local function draw_boss_name(round)
  local left = NAME_TIME - round.stats.time
  if not round.boss or left <= 0 then return end
  local alpha = math.min(1, left / NAME_FADE)
  local y = BOARD_Y + BOARD_H // 2 - 22
  gfx.rect_fill(BOARD_X, y, BOARD_W, 44, gfx.COLOR_BLACK, 0.65 * alpha)
  gfx.rect_fill(BOARD_X, y, BOARD_W, 1, BOSS, alpha)
  gfx.rect_fill(BOARD_X, y + 43, BOARD_W, 1, BOSS, alpha)
  text_centred(round.board.boss:upper(), 160, y + 1, BOSS, 3, alpha)
  gfx.rect_fill(BOARD_X, y + 44, BOARD_W, 16, gfx.COLOR_BLACK, 0.65 * alpha)
  text_centred("ONE TOUCH AND YOU LOSE A LIFE!", 160, y + 46, LOOT, 1, alpha)
end

local TYPING_SPEED = 30 -- letters per second

-- Where a line of the tutorial can go: at the edge of these rows, or between the two in
-- the middle.
local HINT_PLACES = {
  { row = 1, y = BOARD_Y + 3 },
  { row = Board.ROWS, y = BOARD_Y + BOARD_H - 15 },
  { row = (1 + Board.ROWS) / 2, y = BOARD_Y + BOARD_H // 2 - 6 },
}

-- The place farthest from everybody. For one player that is never the middle.
local function hint_y(players)
  local farthest, best = -1, nil
  for _, place in ipairs(HINT_PLACES) do
    local nearest = math.huge
    for _, player in ipairs(players) do nearest = math.min(nearest, math.abs(player.y - place.row)) end
    if nearest > farthest then farthest, best = nearest, place.y end
  end
  return best
end

-- A line of the tutorial, typed out letter by letter. It keeps away from every body.
local function draw_hint(hint, round)
  if not hint then return end
  local typed = math.floor((hint.duration - hint.left) * TYPING_SPEED)
  local width = neko.measure_text(hint.text) + 12
  local left = 160 - width // 2
  local y = hint_y(round:players_inside())
  gfx.rect_fill(left, y, width, 12, gfx.COLOR_BLACK, 0.65)
  gfx.text(hint.text:sub(1, typed), left + 4, y + 1, LOOT)
  if typed < #hint.text then gfx.rect_fill(left + 4 + neko.measure_text(hint.text:sub(1, typed)) + 1, y + 3, 4, 7, LOOT) end
end

local SCORE_RIGHT = 318
local MULTIPLIER_X, TIMER_X, TIMER_W = 271, 287, 31

-- Your Score, over the Multiplier and the time it has left during a Spree.
local function draw_score(score, spree)
  gfx.text(tostring(score), SCORE_RIGHT - neko.measure_text(tostring(score)), -1, TEXT)
  if spree.multiplier == 1 then return end
  gfx.text("x" .. spree.multiplier, MULTIPLIER_X, 6, SPREE)
  gfx.rect(TIMER_X, 11, TIMER_W, 6, DIM)
  gfx.rect_fill(TIMER_X + 1, 12, math.ceil((TIMER_W - 2) * spree.left / Tuning.spree_time), 4, SPREE)
end

-- One under the other, in the margin left of the board.
local function draw_lives(lives)
  for life = 1, lives do gfx.rect_fill(4, BOARD_Y - 9 + life * 11, 8, 8, BODY) end
end

-- The Lives of two players, in the color of neither, where the Power Bar is for one.
local function draw_shared_lives(lives)
  for life = 1, lives do gfx.rect_fill(BAR_X + (life - 1) * 11, 5, 8, 8, TEXT) end
end

local function draw_strip(round, score)
  if round.board.door then
    draw_door_state(round.board)
  elseif round.boss then
    draw_boss_state(round)
  else
    draw_share(round.board)
  end
  if #round.players == 1 then draw_power_bar(round.players[1]) else draw_shared_lives(round.lives) end
  draw_score(score, round.spree)
end

-- The Monsters that fly, or those that walk. A Boss is drawn between the two.
local function draw_monsters(round, juice, flying)
  local edged = flying and round.boss ~= nil
  for _, monster in ipairs(round.monsters) do
    if (monster.flies or false) == flying then
      DRAW_MONSTER[monster.kind](monster, juice.outlines[monster], edged)
    end
  end
end

-- `score` is the Run's: the round only knows the Points of its own board.
function View.draw(round, juice, score)
  gfx.clear(gfx.COLOR_BLACK)
  draw_floor(round.board, round.collapse)
  draw_crater(round)
  draw_glint(juice.glint)
  for _, player in ipairs(round:players_inside()) do draw_noise(player, round.stats.time) end
  draw_flashes(juice.flashes)
  draw_drops(round.drops, round.stats.time)
  draw_warnings(round.warnings)
  draw_stomp_zone(round)
  for _, monster in ipairs(round.monsters) do
    if monster.kind == "dasher" then draw_dash_line(monster, round) end
  end
  draw_wave_paths(round)
  draw_wave(round.wave)
  for _, player in ipairs(round:players_inside()) do draw_player(player, round.board) end
  draw_collapse(round.collapse)
  draw_door(round)
  draw_shots(round.shots)
  draw_falls(juice.falls)
  draw_monsters(round, juice, false)
  if round.boss then draw_stomper(round.boss, round.stats.time, juice.opened) end
  draw_monsters(round, juice, true)
  draw_ghost(round)
  draw_debris(juice.debris)
  draw_hurry(juice.hurry)
  draw_boss_name(round)
  draw_hint(juice.hint, round)
  draw_floats(juice.floats)
  -- The strip goes last, over the part of the noise ring that spills onto it.
  gfx.rect_fill(0, 0, neko.GAME_W, BOARD_Y - 1, gfx.COLOR_BLACK)
  draw_strip(round, score)
  if #round.players == 1 then draw_lives(round.lives) else draw_margins(round.players) end
end

-- A Monster with its middle at (x, y) in pixels, outside of any round.
function View.draw_monster_at(monster, outline, x, y)
  monster.x, monster.y = (x - BOARD_X) / CELL, (y - BOARD_Y) / CELL
  DRAW_MONSTER[monster.kind](monster, outline)
end

-- The body's cells with their top left at (0, 0), and how many it spans each way.
local function body_box(player)
  local cells = Forms.cells(player.size, player.rotation, 0, 0)
  local left, top, right, bottom = 0, 0, 0, 0
  for _, cell in ipairs(cells) do
    left, right = math.min(left, cell.x), math.max(right, cell.x)
    top, bottom = math.min(top, cell.y), math.max(bottom, cell.y)
  end
  for _, cell in ipairs(cells) do cell.x, cell.y = cell.x - left, cell.y - top end
  return cells, right - left + 1, bottom - top + 1
end

function View.body_width(player)
  local _, width = body_box(player)
  return width * CELL
end

-- The player's body on its own, in pixels: its left side is at `left` and its middle at
-- `middle_y`. With an `alpha` it is only a shade, without an outline.
function View.draw_body_at(player, left, middle_y, alpha)
  local cells, _, height = body_box(player)
  local body = {}
  for _, cell in ipairs(cells) do body[cell.x .. "," .. cell.y] = true end
  local tx, ty = 1 + (left - BOARD_X) / CELL, 1 + (middle_y - height * CELL / 2 - BOARD_Y) / CELL
  for _, cell in ipairs(cells) do
    if alpha then
      gfx.rect_fill(px(cell.x - 1 + tx), py(cell.y - 1 + ty), CELL, CELL, BODY, alpha)
    else
      draw_body_cell(cell, body, tx, ty, BODY, BODY_CORE, 1)
    end
  end
end

-- A Dot of that player, `size` pixels wide, or only the place for one if there `is_empty`.
function View.draw_dot(number, x, y, size, is_empty)
  local color = BODY_COLORS[number]
  if is_empty then
    gfx.rect(x, y, size, size, color, 0.5)
    return
  end
  gfx.rect_fill(x, y, size, size, color)
  gfx.rect(x, y, size, size, BODY_CORE)
  gfx.rect_fill(x + 3 * size // 8, y + 3 * size // 8, size // 4, size // 4, BODY_CORE)
end

-- A form on its own, for the page that explains the game: `x, y` is the top left of its pivot cell.
function View.draw_form(size, x, y, cell_size)
  for _, cell in ipairs(Forms.cells(size, 0, 0, 0)) do
    gfx.rect_fill(x + cell.x * cell_size, y + cell.y * cell_size, cell_size - 1, cell_size - 1, BODY)
  end
end

return View
