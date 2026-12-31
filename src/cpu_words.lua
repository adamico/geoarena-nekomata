-- What the CPU Partner says, in a few words beside its body. It looks for a place where it hides neither
-- body, no warning and not the Ghost, and says nothing while there is none. view.lua draws it, from `juice.words`.

local Canvas = require("src.canvas")
local Seats = require("src.seats")
local Tuning = require("src.tuning")

local CpuWords = {}

-- By what `cpu.says`.
local TEXTS = {
  lure = "I'LL LURE",
  capture = "I'LL CAPTURE",
  fast = "I'LL GO FAST", -- it builds speed and laser
  big = "I'LL GO BIG", -- it builds capture and Pieces
}

local HEIGHT = 11 -- pixels, as all that follow
local GAP = 2
local CELL = Canvas.CELL
local LEFT, TOP = Canvas.BOARD_X + 1, Canvas.BOARD_Y
local RIGHT, BOTTOM = LEFT + Canvas.BOARD_W - 2, TOP + Canvas.BOARD_H

-- The places to try, in this order: how many times its own size it is off to the side and down, and
-- how many cells farther. All start from beside the body.
local PLACES = {
  { 0, -1 }, { 0, 1 }, { 1, 0 }, { -1, 0 },
  { 0, -1, 1 }, { 0, 1, 1 }, { 1, 0, 1 }, { -1, 0, 1 }, { 0, -1, 2 }, { 0, 1, 2 },
}

-- A box in pixels around the cells from (left, top) to (right, bottom), measured from the Board's corner.
local function box(left, top, right, bottom)
  return { x = Canvas.px(left), y = Canvas.py(top), w = (right - left) * CELL, h = (bottom - top) * CELL }
end

local function box_around(player)
  local tx, ty = player:trail()
  local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
  for _, cell in ipairs(player:cells()) do
    left, right = math.min(left, cell.x - 1 + tx), math.max(right, cell.x + tx)
    top, bottom = math.min(top, cell.y - 1 + ty), math.max(bottom, cell.y + ty)
  end
  return box(left, top, right, bottom)
end

-- Around the way from (x, y) to (to_x, to_y), half a cell wide on each side.
local function box_along(x, y, to_x, to_y)
  return box(math.min(x, to_x) - 0.5, math.min(y, to_y) - 0.5, math.max(x, to_x) + 0.5, math.max(y, to_y) + 0.5)
end

-- What the words must never hide: both bodies, where a Monster will appear, the line of a Dasher, and the Ghost
-- with the rest of its slide.
local function kept_clear(round)
  local boxes = {}
  for _, player in ipairs(round:players_inside()) do table.insert(boxes, box_around(player)) end
  for _, warning in ipairs(round.warnings) do
    table.insert(boxes, box(warning.x - 0.75, warning.y - 0.75, warning.x + 0.75, warning.y + 0.75))
  end
  for _, monster in ipairs(round.monsters) do
    if monster.mood == "aiming" then
      table.insert(boxes, box_along(monster.goal_x, monster.goal_y, monster:dash_end(round)))
    end
  end
  local ghost = round.ghost
  if ghost then table.insert(boxes, box_along(ghost.x, ghost.y, ghost.to_x, ghost.to_y)) end
  return boxes
end

-- What they had better not hide: Monsters, and what else is written there.
local function better_clear(round, floats)
  local boxes = {}
  for _, monster in ipairs(round.monsters) do
    table.insert(boxes, box(monster.x - 0.5, monster.y - 0.5, monster.x + 0.5, monster.y + 0.5))
  end
  for _, float in ipairs(floats) do
    local width = neko.measure_text(float.text)
    table.insert(boxes, { x = Canvas.px(float.x) - width / 2, y = Canvas.py(float.y) - 22, w = width, h = 22 })
  end
  return boxes
end

local function is_clear(place, boxes)
  for _, other in ipairs(boxes) do
    if util.rect_overlap(place, other) then return false end
  end
  return true
end

-- Where the words go for that place beside the `body`, or nil if it isn't on the Board.
local function beside(body, place, width)
  local far = (place[3] or 0) * CELL
  local x = body.x + body.w / 2 + place[1] * ((body.w + width) / 2 + GAP + far) - width / 2
  local y = body.y + body.h / 2 + place[2] * ((body.h + HEIGHT) / 2 + GAP + far) - HEIGHT / 2
  if place[1] == 0 then x = util.clamp(x, LEFT, RIGHT - width) end
  if x < LEFT or x + width > RIGHT or y < TOP or y + HEIGHT > BOTTOM then return nil end
  return { x = util.round(x), y = util.round(y), w = width, h = HEIGHT }
end

-- They stay on the same side of the body for as long as they can.
local function find_place(words, round, floats)
  local body, width = box_around(round.players[Seats.CPU]), neko.measure_text(words.text)
  local never, rather_not = kept_clear(round), better_clear(round, floats)
  local second
  for i = 0, #PLACES do
    local place = i == 0 and words.place or PLACES[math.max(1, i)]
    local spot = beside(body, place, width)
    if spot and is_clear(spot, never) then
      if is_clear(spot, rather_not) then return spot, place end
      second = second or { spot, place }
    end
  end
  if second then return second[1], second[2] end
  return nil, words.place
end

-- `says` is what the CPU says just now, or nil.
function CpuWords.update(juice, round, says, dt)
  if says then juice.words = { text = TEXTS[says], left = Tuning.cpu_words_time } end
  local words = juice.words
  if not words then return end
  words.left = words.left - dt
  if words.left <= 0 or round.players[Seats.CPU].is_out then
    juice.words = nil
    return
  end
  words.at, words.place = find_place(words, round, juice.floats)
end

return CpuWords
