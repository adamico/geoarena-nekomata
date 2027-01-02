-- Draws the Gatekeeper, the pull of its gate and the way it is going, in the layers that
-- boss.lua lists. What it plays over time, like the leaves that slide, is in `juice.gate`:
-- see gatekeeper_feedback.lua.
--
-- The body is drawn as if it walked to the right, in pixels around its middle: a guard along
-- the top, one along the bottom, and the two leaves of the gate between them. A `pen` then
-- turns that the way it walks, and makes it smaller while it falls.

local Canvas = require("src.canvas")
local Gatekeeper = require("src.gatekeeper")
local Outlines = require("src.outlines")
local Patch = require("src.patch")
local Tuning = require("src.tuning")

local GatekeeperView = {}

local CELL, px, py = Canvas.CELL, Canvas.px, Canvas.py
local DANGER, TEXT, YOU = Canvas.DANGER, Canvas.TEXT, gfx.COLOR_BLUE
local BLACK, HOLE = gfx.COLOR_BLACK, gfx.COLOR_DARK_PURPLE
local BOLT, BOLT_EDGE = gfx.COLOR_LIGHT_GRAY, gfx.COLOR_DARK_GRAY

local HALF, GUARD = Gatekeeper.side * CELL // 2, 11 -- half of its side, and how thick a guard is
local LEAF = HALF - GUARD -- how far a leaf reaches from its guard to the seam
local LEAF_X = 22 -- half of how wide the gate is
local DARK = 0.55 -- of a leaf between its bars

local OPEN = { body = Canvas.BOSS, edge = Canvas.BOSS_EDGE }
local CLOSED = { body = Canvas.ARMOR, edge = Canvas.ARMOR_EDGE }
local STUNNED = { body = Canvas.BOSS_EDGE, edge = gfx.COLOR_INDIGO }
local TURNING = { body = TEXT, edge = TEXT }

-- When each part shows its armor open or closed, from top to bottom.
local ARMOR_TURNS = { top = 0.15, [0] = 0.4, [1] = 0.6, bottom = 0.85 }

local NO_GATE = { open = 0, bolt = 0, gone = {} }

local function ease(t)
  t = util.clamp(t, 0, 1)
  return t * t * (3 - 2 * t)
end

-- From (x0, y0) up to, but not with, (x1, y1).
local function box(pen, x0, y0, x1, y1, color, alpha)
  if pen.turn == 1 then
    x0, y0, x1, y1 = -y1, x0, -y0, x1
  elseif pen.turn == 2 then
    x0, y0, x1, y1 = -x1, -y1, -x0, -y0
  elseif pen.turn == 3 then
    x0, y0, x1, y1 = y0, -x1, y1, -x0
  end
  local left, top = util.round(x0 * pen.scale), util.round(y0 * pen.scale)
  local w, h = util.round(x1 * pen.scale) - left, util.round(y1 * pen.scale) - top
  if w > 0 and h > 0 then gfx.rect_fill(pen.x + left, pen.y + top, w, h, color, alpha) end
end

local function edged_box(pen, x0, y0, x1, y1, ink)
  box(pen, x0, y0, x1, y1, ink.edge)
  box(pen, x0 + 1, y0 + 1, x1 - 1, y1 - 1, ink.body)
end

local function outline_box(pen, x0, y0, x1, y1, color)
  box(pen, x0, y0, x1, y0 + 1, color)
  box(pen, x0, y1 - 1, x1, y1, color)
  box(pen, x0, y0 + 1, x0 + 1, y1 - 1, color)
  box(pen, x1 - 1, y0 + 1, x1, y1 - 1, color)
end

-- The guards ------------------------------------------------------------------------------

local CRACK = { 0, 1, 1, 2, 1, 0, 1, 2, 3 } -- how far right it is on each row
local CHIP_W, CHIP_H = 6, 4

-- `side` is -1 for the guard at the top and 1 for the one at the bottom, whose outer edge is
-- `out` pixels further out than usual. `at` is how far ahead it is.
local function draw_guard(pen, side, at, out, ink, how)
  local top = side < 0 and -HALF - out or HALF + out - GUARD
  local bottom = top + GUARD
  local lift = how.lifts and 1 or 0
  if how.is_hurt then
    -- A corner is chipped off: at the back of one, at the front of the other.
    local left, right = at - HALF, at + HALF
    if side < 0 then
      edged_box(pen, left, top + CHIP_H, right, bottom, ink)
      edged_box(pen, left + CHIP_W, top, right, top + CHIP_H + 2, ink)
      box(pen, left + CHIP_W + 1, top + CHIP_H, right - 1, top + CHIP_H + 2, ink.body)
    else
      edged_box(pen, left, top, right, bottom - CHIP_H, ink)
      edged_box(pen, left, bottom - CHIP_H - 2, right - CHIP_W, bottom, ink)
      box(pen, left + 1, bottom - CHIP_H - 2, right - CHIP_W - 1, bottom - CHIP_H, ink.body)
    end
  else
    edged_box(pen, at - HALF - lift, top, at + HALF + lift, bottom, ink)
  end
  edged_box(pen, at - 8, top - lift, at + 8, bottom + lift, ink)
  -- The eye, half closed once it is hurt.
  box(pen, at - 4, top + (how.is_hurt and 5 or 2), at + 6, bottom - 2, TEXT)
  if how.is_stunned then
    for i = 0, 3 do
      box(pen, at - 1 + i, top + 4 + i, at + i, top + 5 + i, BLACK)
      box(pen, at + 2 - i, top + 4 + i, at + 3 - i, top + 5 + i, BLACK)
    end
  elseif how.looks_at_gate then
    local eye_y = how.is_hurt and top + 5 or side < 0 and bottom - 6 or top + 3
    box(pen, at - 1, eye_y, at + 2, eye_y + 3, BLACK)
  else
    local eye_y = top + (how.is_hurt and 5 or 4)
    box(pen, at + 2, eye_y, at + 5, eye_y + 3, BLACK)
  end
  if how.is_hurt then
    local crack_x = at + (side < 0 and 14 or -16)
    for row, x in ipairs(CRACK) do box(pen, crack_x + x, top + row, crack_x + x + 1, top + row + 1, BLACK) end
  end
  local hand_y = side < 0 and bottom - 2 or top - 2
  for hand = 1, how.hands do
    local x = at + (hand == 1 and -17 or 14)
    box(pen, x, hand_y, x + 4, hand_y + 4, TEXT)
  end
end

-- The gate --------------------------------------------------------------------------------

-- What the first fall tears out of each leaf: from column to column, and from one distance
-- from its guard to another.
local HOLES = {
  [0] = { { -16, -5, 4, 13 }, { 5, 17, 2, 13 } },
  [1] = { { -23, -13, 5, 13 }, { -3, 9, 3, 13 } },
}
local STUMPS = { 5, 2, 4, 6, 3, 4 } -- what the second fall leaves of the bars of the first leaf

local function is_bar(x) return (x + LEAF_X) % 8 == 3 or (x + LEAF_X) % 8 == 4 end

-- What is at that place of a leaf: "bar", "plate", or nil where it is broken.
local function leaf_at(falls, leaf, x, depth, length)
  if falls > 1 and leaf == 0 and not (is_bar(x) and depth < STUMPS[(x + LEAF_X) // 8 + 1]) then return nil end
  for _, hole in ipairs(falls > 0 and HOLES[leaf] or {}) do
    local inside = x >= hole[1] and x <= hole[2] and depth >= hole[3] and depth < hole[4]
    if inside and not (is_bar(x) and (depth < 4 or depth > length - 3)) then return nil end
  end
  return is_bar(x) and "bar" or "plate"
end

-- The stretches of one color on each row of a leaf, from its guard to the seam.
local function rows_of(falls, leaf, length)
  local rows = {}
  for depth = 0, length - 1 do
    local row, last = {}, nil
    for x = -LEAF_X, LEAF_X - 1 do
      local what = leaf_at(falls, leaf, x, depth, length)
      if what and (depth == length - 1 or x == -LEAF_X or x == LEAF_X - 1) then what = "edge" end
      if last and last.what == what and last.to == x then
        last.to = x + 1
      elseif what then
        last = { what = what, from = x, to = x + 1 }
        table.insert(row, last)
      end
    end
    rows[depth + 1] = row
  end
  return rows
end

-- The two leaves after each number of falls, by the length that the gap at the seam leaves them.
local WHOLE_GAP, TORN_GAPS = 0, { 2, 3 } -- pixels. A torn gate rattles between two
local LEAVES = {}
for falls = 0, Gatekeeper.full_toughness - 1 do
  LEAVES[falls] = { [0] = {}, [1] = {} }
  for leaf = 0, 1 do
    for _, gap in ipairs(falls == 0 and { WHOLE_GAP } or TORN_GAPS) do
      LEAVES[falls][leaf][LEAF - gap] = rows_of(falls, leaf, LEAF - gap)
    end
  end
end

-- `gate` says how far it is `open`, how many `falls` it has had, the `gap` at the seam, and
-- where the guards are: `top_at`, `bottom_at` and `out`. An open leaf has slid into its guard.
local function draw_leaf(pen, leaf, gate, ink)
  local length = LEAF - gate.gap
  local shown = util.round((length + gate.out) * (1 - gate.open))
  local rows = LEAVES[gate.falls][leaf][length]
  local span = 2 * (LEAF + gate.out)
  for row = 1, math.min(shown, length) do
    local along = (row - 0.5) / span
    if leaf == 1 then along = 1 - along end
    local shift = util.round(util.lerp(gate.top_at, gate.bottom_at, along))
    local y = leaf == 0 and -HALF - gate.out + GUARD + row - 1 or HALF + gate.out - GUARD - row
    for _, run in ipairs(rows[row + length - math.min(shown, length)]) do
      local x0, x1 = run.from + shift, run.to + shift
      if run.what == "plate" then
        box(pen, x0, y, x1, y + 1, BLACK)
        box(pen, x0, y, x1, y + 1, ink.body, DARK)
      else
        box(pen, x0, y, x1, y + 1, run.what == "edge" and ink.edge or ink.body)
      end
    end
  end
end

-- Frames that run into the depth behind it.
local function draw_depth(pen, middle, y, w, h, time, speed)
  for k = 0, 2 do
    local r = math.max(0.12, 1 - (time * speed + k / 3) % 1)
    outline_box(pen, middle - w * r, y - h * r, middle + w * r, y + h * r, HOLE)
  end
end

-- The bolt lies across the seam. Drawn back, it has slid towards one of the guards.
local function draw_bolt(pen, middle, drawn_back, ink)
  local y = -util.round(9 * drawn_back)
  box(pen, middle - 2, y - 8, middle + 1, y + 8, BOLT)
  box(pen, middle + 1, y - 8, middle + 2, y + 8, BOLT_EDGE)
  for _, bracket in ipairs({ -6, 3 }) do box(pen, middle - 4, bracket, middle + 4, bracket + 3, ink.edge) end
end

local function draw_gate(pen, gate, inks, time)
  local middle = util.round((gate.top_at + gate.bottom_at) / 2)
  local inner = LEAF + gate.out
  box(pen, middle - 20, -inner, middle + 20, inner, BLACK)
  if gate.open > 0.02 then
    draw_depth(pen, middle, 0, 20, inner, time, 1.6)
  elseif gate.falls > 0 then
    local glow = 0.7 + 0.5 * math.abs(math.sin(time * 7.5))
    local from = gate.falls == 1 and -gate.gap or 1
    box(pen, middle - 19, from, middle + 19, gate.gap, HOLE, math.min(1, glow))
    if glow > 1 then box(pen, middle - 19, from, middle + 19, gate.gap, TEXT, (glow - 1) / 2) end
    if gate.falls > 1 then draw_depth(pen, middle, -4, 19, 8, time, 0.8) end
  end
  draw_leaf(pen, 0, gate, inks[0])
  draw_leaf(pen, 1, gate, inks[1])
  if gate.falls == 0 and gate.open < 0.03 then draw_bolt(pen, middle, gate.bolt, inks[1]) end
end

-- The body -------------------------------------------------------------------------------

-- The colors of each part. `opened` goes from 0 to 1 while the armor opens.
local function inks_of(boss, opened)
  local inks = {}
  for part, turn in pairs(ARMOR_TURNS) do
    local since = opened - turn
    if boss.mood == "stunned" then
      inks[part] = STUNNED
    elseif opened > 0 and opened < 1 and math.abs(since) < 0.12 then
      inks[part] = TURNING
    else
      inks[part] = since > 0 and OPEN or CLOSED
    end
  end
  return inks
end

-- How far each guard is on its way to the next cell. They step in turn, and take turns to go
-- first, so the gate leans one way and then the other.
local function strides(boss)
  local first, second = ease(boss.glide * 2), ease(boss.glide * 2 - 1)
  if boss.step_count % 2 == 0 then return first, second end
  return second, first
end

local function gone_by(boss)
  return boss.wait_time and boss.wait_time > 0 and 1 - boss.wait / boss.wait_time or 1
end

-- How far it has climbed up, from 0 to 1, or nil if it isn't at it.
local function climbed(boss)
  if boss.mood == "climbing" then return gone_by(boss) end
  -- It arrives the way it comes back.
  local time = Tuning.gatekeeper_climb
  if boss.mood == "arriving" and boss.wait < time then return 1 - boss.wait / time end
end

-- How big it is drawn: it shrinks as it falls and grows as it climbs.
local function scale_of(boss)
  if boss.mood == "falling" then return 1 - ease(gone_by(boss)) end
  local up = climbed(boss)
  return up and util.lerp(0.3, 1, ease(up * 1.2 - 0.2)) or 1
end

local OFF_THE_FLOOR = { arriving = true, gone = true, destroyed = true }

function GatekeeperView.body(round, juice)
  local boss, time, state = round.boss, round.stats.time, juice.gate or NO_GATE
  if OFF_THE_FLOOR[boss.mood] and not climbed(boss) or state.burst_at then return end
  local falls = boss.full_toughness - boss.toughness
  local top, bottom = strides(boss)
  local tx, ty = boss.from_x - boss.x, boss.from_y - boss.y
  local left_to_go = 1 - (top + bottom) / 2
  local mx, my = boss:cells_centre()
  local walks_to = Canvas.turn_of(boss.dx, boss.dy)
  local turn = state.open > 0 and state.turn or walks_to -- it turns once its gate is shut
  local pen = { x = px(mx + tx * left_to_go), y = py(my + ty * left_to_go), turn = turn, scale = scale_of(boss) }
  if boss.mood == "trembling" then pen.x = pen.x + math.floor(time * 30) % 3 - 1 end
  local lean = turn ~= walks_to and 0 or (math.abs(tx) + math.abs(ty)) * (top - bottom) / 2 * CELL
  local rattles = falls > 0 and time * 5 % 3 < 1
  local gate = {
    falls = falls, open = state.open, bolt = state.bolt, out = util.round(2 * state.open),
    top_at = util.round(lean), bottom_at = util.round(-lean), gap = falls == 0 and WHOLE_GAP or TORN_GAPS[rattles and 2 or 1],
  }
  local inks = inks_of(boss, juice.opened)
  draw_gate(pen, gate, inks, time)
  local is_walking, is_hurt = boss.glide < 1, falls > 1
  for side = -1, 1, 2 do
    local at = side < 0 and gate.top_at or gate.bottom_at
    local steps = is_walking and (boss.glide < 0.5) == ((side < 0) == (boss.step_count % 2 == 0))
    draw_guard(pen, side, at, gate.out, side < 0 and inks.top or inks.bottom, {
      lifts = steps, is_hurt = is_hurt, is_stunned = boss.mood == "stunned",
      looks_at_gate = state.open > 0.03, hands = is_hurt and side > 0 and 1 or 2,
    })
  end
end

-- Where it is going ------------------------------------------------------------------------

local CHEVRON_GAP, CHEVRON_SPEED = 20, 24 -- pixels, and pixels per second

-- Arrows that run along the bridge it will take. Those of its cells that aren't yours glow
-- once its armor is open, as under the Stomper's shadow: with them, the bridge falls.
local function draw_bridge(round)
  local boss, bridge = round.boss, round.boss.bridge
  if not bridge or round.calm or not boss:is_on_floor() then return end
  local time = round.stats.time
  if not round:is_boss_armored() then
    for _, cell in ipairs(Patch.cells(bridge)) do
      if round.board:has_floor(cell.x, cell.y) and not round.board:owns(cell.x, cell.y) then
        Canvas.fill_cell(cell.x, cell.y, DANGER, util.flash(time, 4) and 0.4 or 0.28)
      end
    end
  end
  local mx = boss:cells_centre()
  local way = mx < bridge.x - 1 + bridge.w / 2 and 1 or -1
  if boss.crossing and boss.dx ~= 0 then way = boss.dx end
  local left, middle = px(bridge.x - 1), py(bridge.y - 1 + bridge.h / 2)
  local width = bridge.w * CELL
  for start = time * CHEVRON_SPEED % CHEVRON_GAP, width - 1, CHEVRON_GAP do
    for row = -9, 8 do
      local along = util.round(start) - math.abs(row + 0.5) // 1
      if along >= 0 and along + 3 <= width then
        local x = way > 0 and left + along or left + width - along - 3
        gfx.rect_fill(x, middle + row, 3, 1, DANGER, 0.9)
      end
    end
  end
end

local PULSE = 1.4 -- a second

-- The spot it is on its way to: where it heard you, or one that it picked itself.
local function draw_target(round)
  local boss = round.boss
  local target = boss.heard or boss.target
  if not target or boss.mood ~= "walking" then return end
  local x, y, wave = px(target.x), py(target.y), round.stats.time * PULSE % 1
  gfx.circ(x, y, 3 + 9 * (1 - wave), DANGER, 0.3 + 0.6 * wave)
  gfx.rect_fill(x - 1, y - 1, 3, 3, DANGER)
end

-- The bridge of its last fall, which hides the Door, as long as that isn't found.
function GatekeeperView.on_floor(round)
  if round.calm then Canvas.glow_over_door(round, Patch.cells(round.boss.fallen_bridge)) end
end

-- The shaft it comes up through, in cells that glow red before it is there.
local function draw_shaft(boss)
  local up = climbed(boss)
  if not up then return end
  for _, cell in ipairs(boss:cells()) do Canvas.fill_cell(cell.x, cell.y, DANGER, util.flash(boss.wait, 8) and 0.6 or 0.4) end
  local x, y = boss:cells_centre()
  local half = util.round(HALF * math.min(1, 0.4 + up))
  gfx.rect_fill(px(x) - half, py(y) - half, 2 * half, 2 * half, BOLT)
  gfx.rect_fill(px(x) - half + 1, py(y) - half + 1, 2 * half - 2, 2 * half - 2, BLACK)
end

function GatekeeperView.under_lines(round)
  draw_bridge(round)
  draw_shaft(round.boss)
end

-- The pull --------------------------------------------------------------------------------

local DASHES, DASH = 44, math.rad(4.8) -- of the circle
local CIRCLE_TURN = math.rad(30) -- a second

-- How far the gate reaches: dim while it is about to open, bright while it pulls.
local function draw_reach(boss, x, y, time)
  local is_pulling = boss.mood == "pulling"
  if not is_pulling and boss.mood ~= "trembling" then return end
  local alpha = is_pulling and 0.95 or util.flash(boss.wait, 8) and 1 or 0.6
  local radius = boss.reach * CELL
  for i = 1, DASHES do
    local from = util.vec_from_angle(i * 2 * math.pi / DASHES + time * CIRCLE_TURN, radius)
    local to = util.vec_from_angle(i * 2 * math.pi / DASHES + time * CIRCLE_TURN + DASH, radius)
    gfx.line_ex(x + from.x, y + from.y, x + to.x, y + to.y, is_pulling and 2 or 1, DANGER, alpha)
  end
end

-- Where each streak comes from, as an angle, and how far along it starts. The golden ratio
-- spreads them evenly without looking like a pattern.
local STREAKS = {}
for i = 1, 44 do STREAKS[i] = { angle = i * 2.39996, start = i * 0.7548777 % 1 } end

local function is_on_board(x, y)
  return x > Canvas.BOARD_X and x < Canvas.BOARD_X + Canvas.BOARD_W and y > Canvas.BOARD_Y and y < Canvas.BOARD_Y + Canvas.BOARD_H
end

-- What is drawn into the gate. Only a real pull has these.
local function draw_streaks(boss, x, y, time, strength)
  if strength <= 0.05 then return end
  for _, streak in ipairs(STREAKS) do
    local along = (time * 1.1 + streak.start) % 1
    local near = util.lerp(boss.reach, 1.5, along ^ 1.4)
    local far = math.min(boss.reach, near + util.lerp(0.25, 1.3, along) * strength)
    local angle = streak.angle + 0.6 * (1 - along)
    local from, to = util.vec_from_angle(angle, near * CELL), util.vec_from_angle(angle + 0.06, far * CELL)
    if is_on_board(x + from.x, y + from.y) and is_on_board(x + to.x, y + to.y) then
      gfx.line(x + from.x, y + from.y, x + to.x, y + to.y, along > 0.5 and TEXT or BOLT, util.lerp(0.25, 0.85, along) * strength)
    end
  end
end

-- Three short lines behind a player while it drags them.
local function draw_drag(player)
  if not player.dragged then return end
  local dx, dy = player.x - player.from_x, player.y - player.from_y
  if dx == 0 and dy == 0 then return end
  local tx, ty = player:trail()
  for _, cell in ipairs(player:cells()) do
    if not player:covers(cell.x - dx, cell.y - dy) then
      local x, y = px(cell.x - 0.5 + tx - dx * 0.6), py(cell.y - 0.5 + ty - dy * 0.6)
      for side = -5, 5, 5 do
        gfx.line(x - dy * side, y - dx * side, x - dy * side - dx * 6, y - dx * side - dy * 6, DANGER)
      end
    end
  end
end

function GatekeeperView.under_player(round, juice)
  local boss, time = round.boss, round.stats.time
  local mx, my = boss:centre()
  draw_target(round)
  draw_streaks(boss, px(mx), py(my), time, boss:is_on_floor() and (juice.gate or NO_GATE).open or 0)
  draw_reach(boss, px(mx), py(my), time)
  for _, player in ipairs(round:players_inside()) do draw_drag(player) end
end

-- What goes through it, and its end --------------------------------------------------------

local SQUARE = { { 7, 7 }, { -7, 7 }, { -7, -7 }, { 7, -7 } }

-- You, or a Monster, spinning away into the gate or down where the floor is missing.
local function draw_gone(gone, boss, time)
  local along = (time - gone.at) / gone.time
  if along < 0 or along >= 1 then return end
  local moved, scale, angle = ease(along * 1.3), 1 - along ^ 2, (gone.angle or 0) + 7 * along ^ 1.5
  local x, y = px(gone.x), py(gone.y)
  if gone.through then
    local mx, my = boss:centre()
    x, y = px(util.lerp(gone.x, mx, moved)), py(util.lerp(gone.y, my, moved))
  end
  if gone.kind then
    Canvas.draw_outline(Outlines.at_rest(gone.kind), x, y, angle, Canvas.MONSTER_COLORS[gone.kind], 1, scale)
    if scale > 0.5 then Canvas.draw_eye(x, y, 4, angle) end
    return
  end
  local cos, sin = math.cos(angle) * scale, math.sin(angle) * scale
  for _, cell in ipairs(gone.cells) do
    local cx, cy = (cell.x - 0.5 - gone.x) * CELL, (cell.y - 0.5 - gone.y) * CELL
    local at_x, at_y = x + cx * cos - cy * sin, y + cx * sin + cy * cos
    Canvas.draw_outline(SQUARE, at_x, at_y, angle, TEXT, 1, scale * 1.2)
    Canvas.draw_outline(SQUARE, at_x, at_y, angle, YOU, 1, scale)
  end
end

local BURST_FLASH, GUARDS_HOLD, GUARDS_FALL = 0.12, 0.35, 1.1 -- seconds
local BURST_TIME = GUARDS_HOLD + GUARDS_FALL

-- The gate bursts, and with nothing between them any more the guards drift apart and fall.
local function draw_burst(gate, time)
  local since = gate.burst_at and time - gate.burst_at
  if not since or since > BURST_TIME then return end
  local pen = { x = px(gate.burst_x), y = py(gate.burst_y), turn = gate.burst_turn, scale = 1 }
  if since < BURST_FLASH then
    box(pen, -HALF, -HALF, HALF, HALF, TEXT)
    return
  end
  local size = 1 - ease((since - GUARDS_HOLD) / GUARDS_FALL)
  if size < 0.04 then return end
  for side = -1, 1, 2 do
    local along, apart = side * 6 * since, side * (18 + 7 * math.min(since, 0.8))
    local guard = { turn = pen.turn, scale = size, x = pen.x, y = pen.y }
    local dx, dy = along, apart
    for _ = 1, pen.turn do dx, dy = -dy, dx end
    -- `draw_guard` puts it at its place beside the gate: take that off again.
    local own = side * (HALF - GUARD / 2) * size
    local own_x, own_y = 0, own
    for _ = 1, pen.turn do own_x, own_y = -own_y, own_x end
    guard.x, guard.y = util.round(guard.x + dx - own_x), util.round(guard.y + dy - own_y)
    draw_guard(guard, side, 0, 0, OPEN, { is_hurt = true, hands = 0 })
  end
end

-- Pieces of the gate that fly off with each fall, and all of it with the last.
local function draw_bits(gate, time)
  for _, bit in ipairs(gate.bits or {}) do
    local since = time - gate.bits_at
    local size = 1 - since
    if size > 0 and since >= 0 then
      local spread = 1.6 * since
      local x = gate.bits_x + util.round(bit.x * (1 + spread * 1.3))
      local y = gate.bits_y + util.round(bit.y * (1 + spread * 1.2) + bit.away * 8 * spread)
      local w, h = math.max(1, util.round(bit.w * size * 1.4)), math.max(1, util.round(bit.h * size * 1.4))
      if bit.is_dark then gfx.rect_fill(x - w // 2, y - h // 2, w, h, BLACK) end
      gfx.rect_fill(x - w // 2, y - h // 2, w, h, bit.color, bit.is_dark and DARK or 1)
    end
  end
end

function GatekeeperView.over_monsters(round, juice)
  local gate, time = juice.gate or NO_GATE, round.stats.time
  draw_bits(gate, time)
  draw_burst(gate, time)
  for _, gone in ipairs(gate.gone) do draw_gone(gone, round.boss, time) end
end

return GatekeeperView
