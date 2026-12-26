-- The plates of the Stomper, one per cell, and how each moves with its mood. They never move
-- as one: whatever it does runs through them as a wave, starting with the plates on
-- the side it is heading for.

local Tuning = require("src.tuning")

local Plates = {}

Plates.SIZE = 14 -- pixels, in a cell of 16
local CELL = 16
local OFF_SCREEN = 210 -- pixels up

-- `column` and `row` say where a plate belongs: how many cells right of and below the
-- middle of the Stomper. With an even number of plates to a side they are halves.
local REACH = (Tuning.stomper_side - 1) / 2 -- those of the outermost plates

-- The corners it loses, one with each Stomp that hurts it.
Plates.CORNERS = { { -REACH, -REACH }, { REACH, REACH }, { REACH, -REACH }, { -REACH, REACH } }

function Plates.is_corner(column, row)
  return math.abs(column) == REACH and math.abs(row) == REACH
end

-- Call `visit(column, row)` for every place of a plate, in drawing order.
function Plates.each(visit)
  for row = -REACH, REACH do
    for column = -REACH, REACH do visit(column, row) end
  end
end

-- Is the plate one of those in the middle, which carry the eye?
function Plates.holds_eye(column, row)
  return math.abs(column) < 1 and math.abs(row) < 1
end

local FALL_TIME = 0.7 -- the end of its time aloft, when the plates come down
local HOVER_SHRINK = 0.5 -- how much closer to the floor it gets before that

local function is_lost(stomper, column, row)
  for i = 1, Tuning.stomper_toughness - stomper.toughness do
    local corner = Plates.CORNERS[i]
    if corner and corner[1] == column and corner[2] == row then return true end
  end
  return false
end

-- How far along a wave a plate is: 0 before it reaches the plate, 1 after. `spread`
-- is the part of the time `t` it takes to get from the first plates to the last.
local function wave(stomper, column, row, t, spread)
  local dx, dy = stomper.dx, stomper.dy
  if dx == 0 and dy == 0 then dy = 1 end
  local ahead = (column * dx + row * dy) / (math.abs(dx) + math.abs(dy)) / REACH -- 1 for the first plates, -1 for the last
  return util.clamp((t - spread * (1 - ahead) / 2) / (1 - spread), 0, 1)
end

local function gone_by(stomper) return 1 - stomper.wait / stomper.wait_time end

-- Each mood moves a plate from its place: right, down and up from the floor, in
-- pixels. A fourth value makes it bigger, as if closer to you.
local MOVES = {
  roaming = function(stomper, column, row, time)
    if stomper.glide >= 1 then
      -- Idle: a ripple.
      local ahead = column * stomper.dx + row * stomper.dy
      return 0, 0, math.max(0, math.sin(time * 9 + ahead * 1.3)) * 2
    end
    local t = wave(stomper, column, row, stomper.glide, 0.5)
    local behind = (1 - util.ease.sine_in_out(t)) * CELL
    return -behind * stomper.dx, -behind * stomper.dy, math.sin(math.pi * t) * 6
  end,
  leaping = function(stomper, column, row)
    local t = wave(stomper, column, row, gone_by(stomper), 0.45)
    if t < 0.3 then return 0, 0, -3 * math.sin(math.pi * t / 0.3) end -- it crouches
    local up = ((t - 0.3) / 0.7) ^ 2
    return 0, 0, up * OFF_SCREEN, up * 6
  end,
  aloft = function(stomper, column, row)
    -- The leap backwards, but falling: slow at the top and fastest at the floor.
    local t = wave(stomper, column, row, 1 - stomper.wait / FALL_TIME, 0.35)
    local up = 1 - t * t
    return 0, 0, up * OFF_SCREEN, up * 6
  end,
  -- The shock runs outwards from the middle.
  landing = function(stomper, column, row)
    local ring = math.max(math.abs(column), math.abs(row)) / REACH
    local t = util.clamp(gone_by(stomper) * 1.6 - ring * 0.3, 0, 1)
    local shock = math.sin(math.pi * t)
    return column * shock * 3, row * shock * 3, shock * 5 * ring
  end,
  -- Knocked loose, each plate sways on its own.
  stunned = function(stomper, column, row, time)
    local own = column * 2.1 + row * 3.7
    local sway = math.min(1, (stomper.wait_time - stomper.wait) * 8, stomper.wait * 5)
    return sway * (column * 2 + math.sin(time * 5 + own) * 1.5), sway * (row * 2 + math.cos(time * 4 + own) * 1.5), 0
  end,
}

-- The plates it has left, in drawing order: { column, row, x, y, up, size }, where
-- (x, y) is the middle of the plate in pixels from the middle of the Stomper's
-- cells, and `up` is how high it is. None while it isn't to be seen.
function Plates.of(stomper, time)
  local move, plates = MOVES[stomper.mood], {}
  if not move then return plates end
  Plates.each(function(column, row)
    if is_lost(stomper, column, row) then return end
    local x, y, up, bigger = move(stomper, column, row, time)
    table.insert(plates, {
      column = column, row = row,
      x = column * CELL + x, y = row * CELL + y, up = up,
      size = Plates.SIZE + (bigger or 0),
    })
  end)
  return plates
end

-- When the change of its armor reaches a plate, from 0 to 1: it starts at a corner.
function Plates.armor_turn(column, row)
  return (column + row + 2 * REACH) / (5 * REACH)
end

-- The shadows of its plates on the floor: { x, y, size, dark }, with (x, y) as above
-- and `dark` from 0 to 1. The higher a plate, the smaller and fainter its shadow and
-- the nearer to the middle, so they spread out as it comes down.
function Plates.shadows(stomper, time)
  local shadows = {}
  local hover = 0
  if stomper.mood == "aloft" then
    hover = HOVER_SHRINK * util.clamp((stomper.wait_time - stomper.wait) / (stomper.wait_time - FALL_TIME), 0, 1)
  end
  for _, plate in ipairs(Plates.of(stomper, time)) do
    local height = util.clamp(plate.up / OFF_SCREEN, 0, 1) * (1 - hover)
    local scale = 1 - 0.7 * height
    table.insert(shadows, {
      x = plate.column * CELL * scale + (plate.x - plate.column * CELL),
      y = plate.row * CELL * scale + (plate.y - plate.row * CELL),
      size = Plates.SIZE * scale,
      dark = 1 - height,
    })
  end
  return shadows
end

return Plates
