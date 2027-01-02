-- Draws a round. The board fills the 320x180 screen under a score strip:
-- 18 x 10 cells of 16 pixels. One hue means one thing: blue is you and your
-- ground, orange is your Partner, purple is Blight and what leaves it, red, pink and orange
-- are monsters, yellow is loot. Whatever is about to hurt you is red, whichever monster it
-- comes from.
-- Orange has two more meanings. Your Partner never meets the Exploder, which isn't on the only
-- Board for two. And next to yellow it is loot too: it outlines the Shards on the floor and
-- fills what is left to buy in the lit Slot.

local Board = require("src.board")
local Canvas = require("src.canvas")
local Forms = require("src.forms")
local Outlines = require("src.outlines")
local PowerBar = require("src.power_bar")
local Tuning = require("src.tuning")

local View = {}

-- How each Boss is drawn. boss.lua says what these modules have.
local BOSS_VIEWS = { stomper = require("src.stomper_view"), gatekeeper = require("src.gatekeeper_view"), rival = require("src.rival_view") }

local CELL = Canvas.CELL
local BOARD_X, BOARD_Y = Canvas.BOARD_X, Canvas.BOARD_Y
local BOARD_W, BOARD_H = Canvas.BOARD_W, Canvas.BOARD_H
local px, py = Canvas.px, Canvas.py
local draw_outline, draw_eye, draw_body_cell = Canvas.draw_outline, Canvas.draw_eye, Canvas.draw_body_cell

local FLOOR, GRID = gfx.COLOR_BLACK, gfx.COLOR_DARK_GRAY
local PIT_RIM, PIT_SHADE = gfx.COLOR_LIGHT_GRAY, gfx.COLOR_DARK_GRAY
local GROUND, GROUND_GRID = gfx.COLOR_DARK_BLUE, gfx.COLOR_BLUE
local BODY, BODY_CORE = gfx.COLOR_BLUE, gfx.COLOR_WHITE
local BODY_COLORS = { BODY, gfx.COLOR_ORANGE } -- of each player
local MONSTER_COLORS = Canvas.MONSTER_COLORS
local ARMOR, ARMOR_EDGE = Canvas.ARMOR, Canvas.ARMOR_EDGE
local CRACKED = gfx.COLOR_RED
-- The palette's purple is close to red, so Blight has the color of your ground over it.
local BLIGHT, BLIGHT_TINT, BLIGHT_SPECK = gfx.COLOR_DARK_PURPLE, GROUND, gfx.COLOR_INDIGO
local HEART = gfx.COLOR_WHITE
local BOSS, BOSS_EDGE = Canvas.BOSS, Canvas.BOSS_EDGE
local FOOT = gfx.COLOR_BROWN
local DANGER, LOOT = Canvas.DANGER, gfx.COLOR_YELLOW
local SHIELD_ALPHA = 0.85 -- much lower and the blue underneath turns it green
-- Which cell of the Square each shield lights: its corners, clockwise from the top
-- left. The other forms light their cells in order.
local SQUARE_SHIELDS = { 1, 3, 9, 7 }
local DOOR = Canvas.DOOR
local SPREE = gfx.COLOR_GREEN
local TEXT, DIM = Canvas.TEXT, gfx.COLOR_INDIGO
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

-- Where the specks of a cell of Blight are, in pixels from its top left.
local SPECKS = { { 3, 4 }, { 10, 2 }, { 7, 9 }, { 12, 12 }, { 2, 12 } }

-- Its specks crawl while it is fresh. Set, they are still and dim.
local function draw_blight_cell(board, x, y, time)
  local left, top = px(x - 1), py(y - 1)
  local is_fresh = board:is_fresh_blight(x, y)
  gfx.rect_fill(left, top, CELL, CELL, BLIGHT, is_fresh and 1 or 0.6)
  gfx.rect_fill(left, top, CELL, CELL, BLIGHT_TINT, 0.45)
  gfx.rect(left, top, CELL, CELL, gfx.COLOR_BLACK, 0.4)
  for i, speck in ipairs(SPECKS) do
    local dx, dy = 0, 0
    if is_fresh then
      local phase = time * 5 + i * 1.7 + x * 2.3 + y * 3.1
      dx, dy = util.round(1.6 * math.cos(phase)), util.round(1.6 * math.sin(phase))
    end
    gfx.rect_fill(left + speck[1] + dx, top + speck[2] + dy, 2, 2, BLIGHT_SPECK, is_fresh and 1 or 0.35)
  end
end

local function draw_diamond(x, y, half, color, alpha)
  for row = -half, half do
    local reach = half - math.abs(row)
    gfx.rect_fill(x - reach, y + row, 2 * reach + 1, 1, color, alpha)
  end
end

-- It blinks where it is about to come. Then it beats, and gets smaller until it withers.
local function draw_heart(blight)
  local heart = blight and blight.heart
  if not heart then return end
  local x, y = px(heart.x - 0.5), py(heart.y - 0.5)
  if heart.mood == "warning" then
    local alpha = util.flash(heart.left, heart.left < 1 and 10 or 4) and 1 or 0.5
    gfx.rect_fill(x - CELL / 2, y - CELL / 2, CELL, CELL, BLIGHT, alpha)
    gfx.rect(x - CELL / 2, y - CELL / 2, CELL, CELL, HEART, alpha)
    draw_diamond(x, y, 3, HEART, alpha)
    return
  end
  local half = 3 + math.ceil(3 * heart.left / Tuning.heart_time) + (heart.left * 2 % 1 > 0.7 and 1 or 0)
  draw_diamond(x, y, half + 1, gfx.COLOR_BLACK)
  draw_diamond(x, y, half, HEART)
  draw_diamond(x, y, half - 3, BLIGHT_SPECK)
end

local SOON = 1 -- the last second of a warning, when it flashes faster

-- How far a shaking cell is from its place, in pixels. Each cell goes its own way.
local function tremor(collapse, x, y)
  local fall = collapse and collapse:fall_at(x, y, "shaking")
  if not fall then return 0, 0 end
  local reach, phase = fall.left < SOON and 2 or 1, fall.left * 40 + x * 2.3 + y * 3.7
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
  local sunk = (Tuning.collapse_gone - collapse:fall_at(x, y, "gone").left) / SINK_TIME
  if sunk >= 1 then return end
  local side = util.round(CELL * (1 - sunk))
  local inset = (CELL - side) // 2
  gfx.rect_fill(left + inset, top + inset, side, side, is_yours and GROUND or GRID)
end

-- The frame of each patch: red while it shakes, and light just before it is back. Nothing else
-- that is red is only a frame.
local function draw_frame(fall)
  local is_shaking, is_soon = fall.mood == "shaking", fall.left < SOON
  if not is_shaking and not is_soon then return end
  local color = is_shaking and DANGER or PIT_RIM
  local alpha = util.flash(fall.left, is_soon and 10 or 4) and 1 or 0.5
  local patch = fall.patch
  local left, top, w, h = px(patch.x - 1), py(patch.y - 1), patch.w * CELL, patch.h * CELL
  gfx.rect(left, top, w, h, color, alpha)
  gfx.rect(left + 1, top + 1, w - 2, h - 2, color, alpha)
end

local function draw_collapse(collapse)
  if not collapse then return end
  for _, fall in ipairs(collapse:falls()) do draw_frame(fall) end
end

local function draw_floor(round)
  local board, collapse = round.board, round.collapse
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
        if board:is_blight(x, y) then draw_blight_cell(board, x, y, round.stats.time) end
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

local function draw_player(player, round)
  local board = round.board
  if player.invulnerable > 0 and util.flash(player.invulnerable, 12) then return end
  local cells, body = player:cells(), {}
  for _, cell in ipairs(cells) do body[cell.x .. "," .. cell.y] = true end
  local tx, ty = player:trail()
  local color = BODY_COLORS[player.number]
  -- A white outline means you can be hurt. Hidden, the body is see-through too.
  -- Red, a Boss may push you where you are.
  local is_threatened = round.boss ~= nil and round.boss:threatens(round, player)
  local outline = player:is_safe(board) and color or is_threatened and DANGER or BODY_CORE
  local alpha = player:is_hidden(board) and 0.3 or 1
  local shielded = {}
  for shield = 1, player.shields do
    shielded[player.size == Forms.SQUARE and SQUARE_SHIELDS[shield] or shield] = true
  end
  for i, cell in ipairs(cells) do
    draw_body_cell(cell, body, tx, ty, color, outline, alpha, is_threatened and 2 or 1)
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

local SHELL_GAP, SHELL_WIDTH = 1, 2 -- in pixels around a Carrier: the dark gap, and how far its shell reaches
local WORN = gfx.COLOR_BROWN -- its shell after the first shot
local DARK_EDGE = 1 -- around a Hunter or its shell, over a Boss

-- How far the shell of a Monster reaches, in pixels, if it has one.
local function shell_width(monster) return (monster.shell or 0) > 0 and SHELL_WIDTH or 0 end

-- The shell, in the shape of its Carrier. Draw the Monster over it.
local function draw_shell(monster, outline, x, y, angle)
  local width = shell_width(monster)
  if width == 0 then return end
  local color = monster.flash > 0 and TEXT or monster.shell < Tuning.carrier_shell and WORN or LOOT
  Canvas.draw_edge(outline, x, y, angle, color, width)
  Canvas.draw_edge(outline, x, y, angle, gfx.COLOR_BLACK, SHELL_GAP)
end

-- A Carrier's eye is gold, also once its shell is broken.
local function eye_color(monster) return monster.has_shard and LOOT or nil end

-- It sees all around, so its body never turns: only its eye says where it goes.
-- `edged` gives it a dark edge, to stand out from the plates of a Boss as red as it is.
local function draw_hunter(hunter, outline, edged)
  local x, y = px(hunter.x), py(hunter.y)
  if edged then
    Canvas.draw_edge(outline, x, y, 0, gfx.COLOR_BLACK, shell_width(hunter) + DARK_EDGE)
  end
  draw_shell(hunter, outline, x, y, 0)
  draw_outline(outline, x, y, 0, hunter.flash > 0 and TEXT or MONSTER_COLORS.hunter)
  draw_eye(x, y, 6, hunter.angle, 1, eye_color(hunter))
  local sign = MOOD_SIGNS[hunter.mood]
  if not sign then return end
  local top = y - 21 - shell_width(hunter)
  if edged then gfx.rect_fill(x - 4, top, 7, 11, gfx.COLOR_BLACK) end -- just around the sign
  gfx.text(sign, x - 2, top, hunter.mood == "angry" and DANGER or LOOT)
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
-- whom it is after while it pauses, and for two its inner edge has their color.
local function draw_ghost(ghost, round)
  local time = round.stats.time
  local x, y = px(ghost.x), py(ghost.y)
  local at_x, at_y = ghost.to_x, ghost.to_y
  if ghost.mood == "pausing" then
    at_x, at_y = ghost.player.x - 0.5, ghost.player.y - 0.5
  end
  draw_echoes(ghost, x, y, time)
  local left, top = util.round(x - GHOST_SIDE / 2), util.round(y - GHOST_SIDE / 2)
  gfx.rect_fill(left - 1, top - 1, GHOST_SIDE + 2, GHOST_SIDE + 2, gfx.COLOR_BLACK, 0.7)
  gfx.rect(left, top, GHOST_SIDE, GHOST_SIDE, TEXT)
  local inner = #round.players > 1 and BODY_COLORS[ghost.player.number] or TEXT
  gfx.rect(left + 1, top + 1, GHOST_SIDE - 2, GHOST_SIDE - 2, inner)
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
  draw_shell(dasher, outline, x, y, angle)
  draw_outline(outline, x, y, angle, dasher.flash > 0 and TEXT or MONSTER_COLORS.dasher, alpha)
  draw_eye(x - dasher.dx, y - dasher.dy, 4, angle, alpha, eye_color(dasher))
  local sign = dasher.mood == "lining_up" and "?" or dasher.mood == "aiming" and "!"
  if sign then gfx.text(sign, x - 2, y - 21 - shell_width(dasher), sign == "!" and DANGER or LOOT) end
end

local FOOT_STEPS = 6 -- a second, while it walks

-- A ball on two feet. It flashes faster and faster while it swells.
local function draw_exploder(exploder, outline)
  local x, y = px(exploder.x), py(exploder.y)
  local is_swelling = exploder.mood == "swelling"
  local alpha = exploder.mood == "resting" and 0.5 or 1
  local is_burning = exploder.mood == "coming"
  local is_lit = exploder.flash > 0 or is_swelling and util.flash(exploder.fall.left, 14)
    or is_burning and util.flash(exploder.wait, exploder.wait < 1 and 7 or 3.5)
  draw_shell(exploder, outline, x, y, 0)
  local bottom, walked = outline[3][2], (exploder.x + exploder.y) * FOOT_STEPS
  for side = -1, 1, 2 do
    local lift = not is_swelling and math.sin(walked * math.pi) * side > 0.3 and 1 or 0
    gfx.rect_fill(x + side * 4 - 2, util.round(y + bottom) - 1 - lift, 4, 3, FOOT, alpha)
  end
  draw_outline(outline, x, y, 0, is_lit and TEXT or MONSTER_COLORS.exploder, alpha)
  draw_eye(x, y - 1, 6, exploder.angle, alpha, eye_color(exploder))
  -- While it burns, the seconds its fuse has left.
  local sign = is_burning and tostring(math.max(1, math.ceil(exploder.wait))) or is_swelling and "!"
  if sign then gfx.text(sign, x - 2, y - (is_swelling and 25 or 21) - shell_width(exploder), is_swelling and DANGER or LOOT) end
end

local BLIGHTER_EDGE, BLIGHTER_HOLE = 1.2, 0.68 -- how wide its dark edge and its inside are

-- A hollow square. While it runs, its eye looks back at the nearest of you.
local function draw_blighter(blighter, outline, _, round)
  local x, y, angle = px(blighter.x), py(blighter.y), blighter.angle
  if shell_width(blighter) > 0 then
    draw_shell(blighter, outline, x, y, angle)
  else
    draw_outline(outline, x, y, angle, gfx.COLOR_BLACK, 0.7, BLIGHTER_EDGE)
  end
  draw_outline(outline, x, y, angle, blighter.flash > 0 and TEXT or MONSTER_COLORS.blighter)
  draw_outline(outline, x, y, angle, gfx.COLOR_BLACK, 1, BLIGHTER_HOLE)
  if blighter.mood == "fleeing" and round then
    local at_x, at_y = round:nearest_player(blighter.x, blighter.y):centre()
    angle = math.atan(at_y - blighter.y, at_x - blighter.x)
  end
  draw_eye(x, y, 6, angle, 1, eye_color(blighter))
end

local HATCHING = 1.5 -- the last seconds of an egg, when it flashes red

local function draw_egg(egg, outline)
  local x, y = px(egg.x), py(egg.y)
  local is_soon = egg.left < HATCHING
  local swell = is_soon and util.flash(egg.left, 7) and 1.25 or 1
  draw_outline(outline, x, y, 0, gfx.COLOR_BLACK, 0.7, 1.4 * swell)
  draw_outline(outline, x, y, 0, swell > 1 and DANGER or MONSTER_COLORS.egg, 1, swell)
  gfx.rect_fill(x - 2, y - 2, 2, 2, TEXT)
end

local WRIGGLES = 3 -- in each cell it crawls

-- It wriggles as it comes. Its eye is red, as it is always after you.
local function draw_larva(larva, outline)
  local wriggle = 0.35 * math.sin((larva.x + larva.y) * WRIGGLES * 2 * math.pi)
  local x, y, angle = px(larva.x), py(larva.y), larva.angle + wriggle
  draw_outline(outline, x, y, angle, gfx.COLOR_BLACK, 0.7, 1.4)
  draw_outline(outline, x, y, angle, larva.flash > 0 and TEXT or MONSTER_COLORS.larva)
  local head = util.vec_from_angle(angle, 2)
  gfx.rect_fill(x - 1 + util.round(head.x), y - 1 + util.round(head.y), 2, 2, DANGER)
end

-- Dropped Monsters slide out over the pit, spinning, and shrink to nothing.
local function draw_falls(falls)
  for _, fall in ipairs(falls) do
    local left = fall.left / fall.duration
    local gone = 1 - left
    -- Out first, down after: it is over the pit before it gets small.
    local slid, scale = 1 - left * left, 1 - gone * gone
    local x, y, angle = px(fall.x + fall.dx * slid), py(fall.y + fall.dy * slid), fall.angle + 2 * math.pi * gone
    draw_outline(Outlines.at_rest(fall.kind), x, y, angle, MONSTER_COLORS[fall.kind], 1, scale)
    if scale > 0.5 then draw_eye(x, y, 4, angle) end
  end
end

local HALF = CELL / 2
local FALLING_CELL = { { -HALF, -HALF }, { HALF, -HALF }, { HALF, HALF }, { -HALF, HALF } }
local FALLING_EDGE = { { -HALF - 1, -HALF - 1 }, { HALF + 1, -HALF - 1 }, { HALF + 1, HALF + 1 }, { -HALF - 1, HALF + 1 } }
local PIVOT_MARK = { { -2, -2 }, { 2, -2 }, { 2, 2 }, { -2, 2 } }
local FALL_TURNS = 1.25

-- You, after a Shove into a Pit: around its middle and down, turning and shrinking to nothing.
local function draw_your_fall(fall, color)
  local gone = 1 - fall.left / fall.duration
  local angle, scale = 2 * math.pi * FALL_TURNS * gone, 1 - gone * gone
  local cos, sin = math.cos(angle), math.sin(angle)
  local near = (1 - gone) ^ 2 -- faster than you shrink, or you would circle over the floor
  local dx, dy = (fall.x - fall.hole.x) * near, (fall.y - fall.hole.y) * near
  local x, y = px(fall.hole.x + dx * cos - dy * sin), py(fall.hole.y + dx * sin + dy * cos)
  local function draw_cells(shape, color)
    for _, cell in ipairs(fall.cells) do
      local cx, cy = cell.x * CELL * scale, cell.y * CELL * scale
      draw_outline(shape, x + cx * cos - cy * sin, y + cx * sin + cy * cos, angle, color, 1, scale)
    end
  end
  draw_cells(FALLING_EDGE, BODY_CORE)
  draw_cells(FALLING_CELL, color)
  draw_outline(PIVOT_MARK, x, y, angle, BODY_CORE, 1, scale)
end

local function draw_lost_body(body)
  local color = BODY_COLORS[body.player]
  if body.hole then draw_your_fall(body, color) else Canvas.draw_crush(body, 1 - body.left / body.duration, color, BODY_CORE) end
end

local DRAW_MONSTER = {
  hunter = draw_hunter, dasher = draw_dasher, exploder = draw_exploder, blighter = draw_blighter,
  egg = draw_egg, larva = draw_larva,
}

local function draw_shots(shots)
  for _, shot in ipairs(shots) do
    local x, y = px(shot.x), py(shot.y)
    gfx.line_ex(x, y, x - shot.dx * 6, y - shot.dy * 6, 2, BODY_CORE)
  end
end

-- A black outline keeps it readable over anything.
local function text_outlined(text, x, y, color)
  for dy = -1, 1 do
    for dx = -1, 1 do
      if dx ~= 0 or dy ~= 0 then text_centred(text, x + dx, y + dy, gfx.COLOR_BLACK) end
    end
  end
  text_centred(text, x, y, color)
end

-- What the CPU Partner says, in the color of its body: see cpu_words.lua.
local function draw_words(words)
  if not words or not words.at then return end
  text_outlined(words.text, words.at.x + words.at.w / 2, words.at.y - 1, BODY_COLORS[2])
end

-- The seconds the Heart has left, right above it and over every body. The last ones blink.
local function draw_heart_time(round)
  local left = round:heart_time_left()
  if not left or left <= Tuning.heart_ends and not util.flash(left, 5) then return end
  local heart = round.blight.heart
  local y = heart.y > 1 and py(heart.y - 1) - 10 or py(heart.y) + 1
  text_outlined(tostring(math.ceil(left)), px(heart.x - 0.5), y, HEART)
end

local function draw_floats(floats)
  for _, float in ipairs(floats) do
    local rise = (1 - float.left / float.duration) * 10
    local half = neko.measure_text(float.text) / 2
    -- Inside the board, clear of the Lives in the margin.
    local x = util.clamp(px(float.x), BOARD_X + half + 1, BOARD_X + BOARD_W - half - 1)
    local y = math.max(18, util.round(py(float.y) - 12 - rise))
    text_outlined(float.text, x, y, float.color)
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

-- Your share against a Boss that loses a Form at each mark on it. A line is yellow while it does.
local function draw_marks(round)
  local boss, share = round.boss, round.board:share()
  local full, next_mark = boss.marks[#boss.marks] / 0.8, nil
  gfx.rect(16, 10, 82, 7, DIM)
  gfx.rect_fill(17, 11, util.round(80 * math.min(1, share / full)), 5, BODY)
  for i, mark in ipairs(boss.marks) do
    gfx.rect_fill(17 + util.round(80 * mark / full), 9, 1, 9, boss.passed[i] and LOOT or TEXT)
    if share < mark then next_mark = next_mark or mark end
  end
  local label = ("%d%%"):format(math.floor(share * 100 + 1e-6))
  if next_mark then label = ("%d/%d%%"):format(math.floor(share * 100 + 1e-6), util.round(next_mark * 100)) end
  gfx.text(label, 102, 7, next_mark and TEXT or LOOT)
end

-- One plate for each blow the Boss can still take, over your share. The line in the
-- middle of the bar is where its armor opens.
local function draw_boss_state(round)
  local armored = round:is_boss_armored()
  local colors = BOSS_VIEWS[round.boss.kind].colors or { fill = BOSS, edge = BOSS_EDGE }
  for i = 1, round.boss.full_toughness do
    local left = 16 + (i - 1) * 17
    if i <= round.boss.toughness then
      gfx.rect_fill(left, 2, 14, 6, armored and ARMOR or colors.fill)
      gfx.rect_fill(left, 7, 14, 1, armored and ARMOR_EDGE or colors.edge)
    else
      gfx.rect(left, 2, 14, 6, gfx.COLOR_DARK_GRAY)
    end
  end
  if round.boss.marks then
    draw_marks(round)
    return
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

local BOSS_TIME = 2.8 -- seconds, over before the Boss's first shadow
local BOARD_TIME = 2 -- over before the first Monster
local NAME_FADE = 0.4

-- A band across the board, `height` pixels high, between two lines.
local function draw_band(y, height, color, alpha)
  gfx.rect_fill(BOARD_X, y, BOARD_W, height, gfx.COLOR_BLACK, 0.65 * alpha)
  gfx.rect_fill(BOARD_X, y, BOARD_W, 1, color, alpha)
  gfx.rect_fill(BOARD_X, y + height - 1, BOARD_W, 1, color, alpha)
end

-- Where you are, as a board begins. A Boss has its name and a warning there too.
local function draw_announcement(run)
  local round = run.round
  local left = (round.boss and BOSS_TIME or BOARD_TIME) - round.stats.time
  if left <= 0 then return end
  local alpha = math.min(1, left / NAME_FADE)
  local where = ("WORLD %d - BOARD %d"):format(run.world, run.place)
  local middle = BOARD_Y + BOARD_H // 2
  if not round.boss then
    draw_band(middle - 15, 30, BODY, alpha)
    text_centred(where, 160, middle - 13, TEXT, 2, alpha)
    return
  end
  local y = middle - 22
  gfx.rect_fill(BOARD_X, y - 16, BOARD_W, 16, gfx.COLOR_BLACK, 0.65 * alpha)
  text_centred(where, 160, y - 14, TEXT, 1, alpha)
  local view = BOSS_VIEWS[round.boss.kind]
  local color = view.colors and view.colors.fill or BOSS
  draw_band(y, 44, color, alpha)
  text_centred(round.board.boss:upper(), 160, y + 1, color, 3, alpha)
  gfx.rect_fill(BOARD_X, y + 44, BOARD_W, 16, gfx.COLOR_BLACK, 0.65 * alpha)
  text_centred(view.warning or "ONE TOUCH AND YOU LOSE A LIFE!", 160, y + 46, LOOT, 1, alpha)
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

-- World and Board, at the bottom of the same margin as your Lives. The font's own dash is too
-- wide for it.
local function draw_place(run)
  local y = BOARD_Y + BOARD_H - 13
  gfx.text(tostring(run.world), 0, y, gfx.COLOR_LIGHT_GRAY)
  gfx.rect_fill(6, y + 6, 2, 1, gfx.COLOR_LIGHT_GRAY)
  gfx.text(tostring(run.place), 9, y, gfx.COLOR_LIGHT_GRAY)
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
      DRAW_MONSTER[monster.kind](monster, juice.outlines[monster], edged, round)
    end
  end
end

-- What the Boss has to draw in that layer, if anything.
local function draw_boss(round, juice, layer)
  local draw = round.boss and BOSS_VIEWS[round.boss.kind][layer]
  if draw then draw(round, juice) end
end

function View.draw(run, juice)
  local round = run.round
  gfx.clear(gfx.COLOR_BLACK)
  draw_floor(round)
  draw_heart(round.blight)
  draw_boss(round, juice, "on_floor")
  for _, glint in ipairs(round.glints.cells) do draw_glint(glint) end
  for _, player in ipairs(round:players_inside()) do draw_noise(player, round.stats.time) end
  draw_flashes(juice.flashes)
  draw_drops(round.drops, round.stats.time)
  draw_warnings(round.warnings)
  draw_boss(round, juice, "under_lines")
  for _, monster in ipairs(round.monsters) do
    if monster.kind == "dasher" then draw_dash_line(monster, round) end
  end
  draw_boss(round, juice, "under_player")
  for _, player in ipairs(round:players_inside()) do
    if not juice.lost_body or juice.lost_body.player ~= player.number then draw_player(player, round) end
  end
  if juice.lost_body then draw_lost_body(juice.lost_body) end
  draw_collapse(round.collapse)
  draw_door(round)
  draw_shots(round.shots)
  draw_falls(juice.falls)
  draw_monsters(round, juice, false)
  draw_boss(round, juice, "body")
  draw_monsters(round, juice, true)
  for _, ghost in ipairs(round.ghosts) do draw_ghost(ghost, round) end
  draw_boss(round, juice, "over_monsters")
  draw_heart_time(round)
  draw_hurry(juice.hurry)
  draw_announcement(run)
  draw_hint(juice.hint, round)
  draw_words(juice.words)
  draw_floats(juice.floats)
  -- The strip goes last, over the part of the noise ring that spills onto it.
  gfx.rect_fill(0, 0, neko.GAME_W, BOARD_Y - 1, gfx.COLOR_BLACK)
  draw_strip(round, run:score())
  if #round.players == 2 then
    draw_margins(round.players)
  else
    draw_lives(round.lives)
    draw_place(run)
  end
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
