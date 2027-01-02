-- The title screen. The game's name is ground on a floor of small cells. It is
-- captured letter by letter, and then one letter after another is captured again
-- while Monsters come for the noise. `Title.new` holds all that moves, as plain data.

local Outlines = require("src.outlines")
local View = require("src.view")

local Title = {}

local NAME = "GEOARENA"
local LETTERS = {
  A = { ".##.", "#..#", "####", "#..#", "#..#" },
  E = { "####", "#...", "###.", "#...", "####" },
  G = { ".###", "#...", "#.##", "#..#", ".###" },
  N = { "#..#", "##.#", "#.##", "#..#", "#..#" },
  O = { ".##.", "#..#", "#..#", "#..#", ".##." },
  R = { "###.", "#..#", "###.", "#.#.", "#..#" },
}
local ROWS, STRIDE = 5, 5 -- cells: the height of a letter, and from one letter to the next

local CELL = 8 -- pixels, as all that follow
local LEFT, TOP = 4, 42
local GRID_TOP = TOP % CELL
local LETTER_W, LETTER_H = 4 * CELL, ROWS * CELL

-- Seconds
local LETTER_TIME = 0.22 -- between two letters at the start
local INTRO = LETTER_TIME * #NAME
local HOLD, REST = 2.4, 1.6 -- a capture, and the quiet after it
local FLASH = 0.35

local ORDER = { 8, 3, 6, 1, 5, 2, 7, 4 } -- the letters captured again, by place in the name

-- What happens at that time: `written` letters are there, and `letter` is the place of
-- the one being captured, by `progress` from 0 to 1. After it comes a `flash`, from 1 to 0.
function Title.moment(time)
  if time < INTRO then
    return { written = math.floor(time / LETTER_TIME), progress = 0, flash = 0, is_loud = false }
  end
  local since = time - INTRO
  local round, inside = since // (HOLD + REST), since % (HOLD + REST)
  return {
    written = #NAME,
    letter = ORDER[round % #ORDER // 1 + 1],
    progress = math.min(1, inside / HOLD),
    flash = inside < HOLD and 0 or math.max(0, 1 - (inside - HOLD) / FLASH),
    is_loud = inside < HOLD,
  }
end

local function letter_middle(place)
  return LEFT + (place - 1) * STRIDE * CELL + LETTER_W / 2
end

-- Each Monster stays in its own row, `row` pixels down, and comes to `beside` pixels
-- from the middle of the letter.
local MONSTERS = {
  { kind = "hunter", start = 60, row = 106, beside = -24, speed = 70 },
  { kind = "dasher", start = 250, row = 24, beside = 0, speed = 95 },
  { kind = "dasher", start = 130, row = 122, beside = 12, speed = 80 },
}

function Title.new()
  local title = { time = 0, monsters = {}, outlines = {} }
  for i, kind in ipairs(MONSTERS) do
    title.monsters[i] = { kind = kind.kind, mood = "roaming", at = kind.start, angle = 0, dx = 1, dy = 0, flash = 0, wait = 0 }
  end
  return title
end

local function update_monster(monster, how, moment, dt)
  local middle = moment.letter and letter_middle(moment.letter)
  -- Between two captures they drift back to the other side.
  local goal = not middle and how.start or moment.is_loud and middle + how.beside or 320 - middle
  goal = util.clamp(goal, 14, 306)
  local speed = moment.is_loud and how.speed or how.speed / 2
  local gap = goal - monster.at
  monster.at = monster.at + util.clamp(gap, -speed * dt, speed * dt)
  if math.abs(gap) > 1 then
    monster.dx, monster.dy = gap > 0 and 1 or -1, 0
  elseif moment.is_loud then
    monster.dx, monster.dy = 0, how.row < TOP and 1 or -1
  end
  monster.angle = math.atan(monster.dy, monster.dx)
  if monster.kind == "hunter" then
    monster.mood = moment.is_loud and "angry" or "roaming"
    if moment.is_loud then monster.angle = math.atan(TOP + LETTER_H / 2 - how.row, middle - monster.at) end
  else
    monster.mood = moment.is_loud and "lining_up" or "roaming"
  end
end

function Title.update(title, dt)
  title.time = title.time + dt
  local moment = Title.moment(title.time)
  for i, monster in ipairs(title.monsters) do update_monster(monster, MONSTERS[i], moment, dt) end
  title.outlines = Outlines.update(title.outlines, title.monsters, dt)
end

local function draw_grid()
  for x = LEFT % CELL, neko.GAME_W, CELL do gfx.rect_fill(x, 0, 1, neko.GAME_H, gfx.COLOR_DARK_GRAY, 0.2) end
  for y = GRID_TOP, neko.GAME_H, CELL do gfx.rect_fill(0, y, neko.GAME_W, 1, gfx.COLOR_DARK_GRAY, 0.2) end
end

-- Calls `draw(x, y)` with the top left of each cell of that letter.
local function each_cell(place, draw)
  for row, cells in ipairs(LETTERS[NAME:sub(place, place)]) do
    for column in cells:gmatch("()#") do
      draw(LEFT + ((place - 1) * STRIDE + column - 1) * CELL, TOP + (row - 1) * CELL)
    end
  end
end

local function draw_letter(place, moment)
  local is_body = place == moment.letter and moment.is_loud
  local level = TOP + LETTER_H - util.round(LETTER_H * moment.progress) -- the capture fills from the bottom
  each_cell(place, function(x, y)
    if is_body then
      gfx.rect_fill(x, y, CELL, CELL, gfx.COLOR_BLUE)
      local top = math.max(y, level)
      if top < y + CELL then gfx.rect_fill(x, top, CELL, y + CELL - top, gfx.COLOR_WHITE, 0.6) end
      return
    end
    gfx.rect_fill(x, y, CELL, CELL, gfx.COLOR_DARK_BLUE)
    gfx.rect(x, y, CELL, CELL, gfx.COLOR_BLUE)
    if place == moment.letter and moment.flash > 0 then
      gfx.rect_fill(x, y, CELL, CELL, gfx.COLOR_WHITE, moment.flash)
    end
  end)
end

local NOISE = 46

local function draw_noise(moment, time)
  if not moment.is_loud then return end
  local x, y, wave = letter_middle(moment.letter), TOP + LETTER_H / 2, time * 1.2 % 1
  gfx.circ(x, y, NOISE, gfx.COLOR_YELLOW, 0.4)
  gfx.circ(x, y, NOISE * wave, gfx.COLOR_YELLOW, 0.4 * (1 - wave))
end

-- `start`, `pair` and `help` name the buttons that start the game, let two people join, and
-- explain it.
function Title.draw(title, start, pair, help, best)
  local moment = Title.moment(title.time)
  gfx.clear(gfx.COLOR_BLACK)
  draw_grid()
  for place = 1, moment.written do draw_letter(place, moment) end
  draw_noise(moment, title.time)
  for i, monster in ipairs(title.monsters) do
    View.draw_monster_at(monster, title.outlines[monster] or Outlines.at_rest(monster.kind), monster.at, MONSTERS[i].row)
  end
  local middle = neko.GAME_W / 2
  if util.flash(title.time, 1.5) then
    View.text_centred(("Press %s to start"):format(start), middle, 137, gfx.COLOR_YELLOW)
  end
  View.text_centred(pair .. ": 2 players", middle, 151, gfx.COLOR_INDIGO)
  local line = help .. ": how to play"
  if best > 0 then line = line .. "     Best " .. best end
  View.text_centred(line, middle, 164, gfx.COLOR_INDIGO)
end

return Title
