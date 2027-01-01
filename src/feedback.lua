-- Turns what happened in a round into sound, screen effects and floating text.
-- Its own state lives in the `juice` table the caller keeps in `State`.

local Board = require("src.board")
local Juice = require("src.juice")
local Outlines = require("src.outlines")
local Tuning = require("src.tuning")

local Feedback = {}

-- How each Boss is heard and felt. boss.lua says what these modules have.
local BOSS_FEEDBACK = { stomper = require("src.stomper_feedback"), gatekeeper = require("src.gatekeeper_feedback"), rival = require("src.rival_feedback") }

local blip, noise, float = Juice.blip, Juice.noise, Juice.float

-- Every sound that has a pitch stays in A, like the music: on A, B, C#, D, E, F# or G.

-- A capture lands on a note; more cells add the next ones of a chord. Its C# is the note
-- that the music of the Boards leaves out.
local CHORD = { 440, 554.37, 659.25, 880 }

-- A capture starts with one short rising note, deeper for a bigger body.
local CHARGE_FREQ = { 294, 247, 220, 185, 147 }

-- Each slot of the Power Bar lights with its own note, so you can hear where you are.
local SLOT_FREQ = { piece = 659, speed = 784, capture = 880, laser = 988, shield = 1175 }

local ARMOR_TIME = 0.5 -- how long the Boss's armor takes to open or close
local FALL_TIME = 0.4 -- how long a dropped Monster takes to vanish

function Feedback.new()
  return { flashes = {}, floats = {}, falls = {}, debris = {}, opened = 0, hinted = {}, outlines = {}, glint_wait = Tuning.glint_interval }
end

-- A spot for the text of a Capture or a kill, clear of what else shows there: above
-- `top`, or below `bottom` where the strip is in the way.
local function clear_of(x, top, bottom)
  return { x = x, y = top > 1.2 and top - 0.2 or bottom + 1.6 }
end

local function above_cells(x, cells)
  local top, bottom = math.huge, 0
  for _, cell in ipairs(cells) do
    top, bottom = math.min(top, cell.y - 1), math.max(bottom, cell.y)
  end
  return clear_of(x, top, bottom)
end

-- Where a second text about the same cells goes: on their other side, or over the first
-- if there is no room below them.
local function beside_cells(x, cells)
  local first, bottom = above_cells(x, cells), 0
  for _, cell in ipairs(cells) do bottom = math.max(bottom, cell.y) end
  local over = first.y < bottom -- is the first text above them?
  if not over then return { x = x, y = first.y + 0.8 } end
  return { x = x, y = bottom < Board.ROWS - 1 and bottom + 1.6 or first.y - 0.8 }
end

-- Each step of the Multiplier has its own note.
local STEP_FREQ = { [2] = 554, [3] = 659, [4] = 740, [5] = 880 }

-- The tutorial: each line shows once a Round, when it first makes sense. This state is
-- as old as the Round.
local HINTS = {
  door = "THERE IS A HIDDEN DOOR, CAPTURE TO FIND IT!",
  shaking = "THE FLOOR WILL FALL, LEAVE THE RED FRAME!",
  carrier = "A GOLD SHELL! THAT MONSTER HOLDS A SHARD!",
  exploder = "ITS FUSE IS LIT! SHOOT IT OR OUTRUN IT!",
  heart = "A HEART! CAPTURE IT BEFORE IT TAKES YOUR GROUND!",
  blighter = "A BLIGHTER! SHOOT IT OR TRAP IT AT AN EDGE!",
  egg = "IT LAID AN EGG! STEP ON IT BEFORE IT HATCHES!",
  given_away = "ON BLIGHT, EVERY MONSTER KNOWS WHERE YOU ARE!",
  spend = "SPEND YOUR SHARDS BEFORE YOU LEAVE!",
}

local function hint(juice, name) Juice.hint(juice, name, HINTS[name]) end

-- The closer the Door, the greener the cells you capture and the higher the note.
local WARMTH = {
  cold = { text = "COLD", color = gfx.COLOR_INDIGO, ink = gfx.COLOR_LIGHT_GRAY, freq = 196 },
  warm = { text = "WARM", color = gfx.COLOR_DARK_GREEN, ink = gfx.COLOR_WHITE, freq = 392 },
  hot = { text = "HOT", color = gfx.COLOR_GREEN, ink = gfx.COLOR_GREEN, freq = 784 },
}
local SEARCH_FLASH, WARMTH_TIME = 0.8, 1.5

local HURRY_TIME = 3
local WON_BACK_FLASH = 0.5
local KILLER_TIME = 2 -- how long the text of what took a Life shows

local function of_boss(round) return round.boss and BOSS_FEEDBACK[round.boss.kind] end

-- A Monster falls, as its push goes on.
local function drop(juice, event)
  local push = event.detail
  table.insert(juice.falls, {
    x = event.x, y = event.y, dx = push.dx, dy = push.dy, angle = push.angle, kind = push.kind,
    left = FALL_TIME, duration = FALL_TIME,
  })
end

-- Blight that is gone again.
local function flash_won_back(juice, cells)
  for _, cell in ipairs(cells) do
    table.insert(juice.flashes, { x = cell.x - 0.5, y = cell.y - 0.5, left = WON_BACK_FLASH, duration = WON_BACK_FLASH })
  end
end

local reactions = {
  goal_reached = function(juice)
    hint(juice, "door")
    synth.sfx(blip(392, 500, 7, 0.45))
    effect.flash(0.12, gfx.COLOR_GREEN)
  end,
  searched = function(juice, event)
    local warmth = WARMTH[event.detail.warmth]
    for _, cell in ipairs(event.detail.cells) do
      table.insert(juice.flashes, {
        x = cell.x - 0.5, y = cell.y - 0.5, color = warmth.color, left = SEARCH_FLASH, duration = SEARCH_FLASH,
      })
    end
    float(juice, beside_cells(event.x, event.detail.body), warmth.text, warmth.ink, WARMTH_TIME)
    synth.sfx(blip(warmth.freq, 350, 0, 0.35))
  end,
  door_found = function(juice, event)
    float(juice, event, "DOOR", gfx.COLOR_GREEN)
    for i, freq in ipairs({ 659, 880, 1109 }) do synth.sfx(blip(freq, 300 + 150 * i, 0, 0.35)) end
    effect.flash(0.15, gfx.COLOR_GREEN)
  end,
  leaving = function() synth.sfx(blip(220, 1000, 12, 0.3)) end,
  hurry = function(juice)
    juice.hurry = HURRY_TIME
    synth.sfx(blip(880, 700, -5, 0.5))
    synth.sfx(blip(440, 700, -5, 0.4))
  end,
  ghost_came = function()
    synth.sfx(blip(82, 1500, -7, 0.65))
    effect.screen_shake(0.4, 3)
  end,
  charging = function(_, event) synth.sfx(blip(CHARGE_FREQ[event.detail], 300, 5, 0.3)) end,
  captured = function(juice, event)
    table.insert(juice.flashes, { x = event.x, y = event.y, left = 0.25, duration = 0.25 })
    juice.landed = (juice.landed or 0) + 1
    local note = CHORD[juice.landed] -- the Square has more cells than the chord has notes
    if note then synth.sfx(blip(note, 260, 0, 0.3)) end
    effect.hitstop(0.04)
  end,
  shard = function(juice, event)
    float(juice, event, event.detail:upper() .. "?", gfx.COLOR_YELLOW)
    synth.sfx(blip(SLOT_FREQ[event.detail], 120, 7))
  end,
  rank_up = function(juice, event)
    float(juice, event, event.detail:upper() .. " UP", gfx.COLOR_YELLOW)
    synth.sfx(blip(660, 350, 12, 0.45))
  end,
  grew = function(juice, event)
    float(juice, event, event.detail:upper(), gfx.COLOR_WHITE)
    synth.sfx(blip(330, 220, 7, 0.45))
  end,
  shielded = function(juice, event)
    float(juice, event, "SHIELD", gfx.COLOR_YELLOW)
    synth.sfx(blip(587, 300, 7, 0.45))
  end,
  refused = function() synth.sfx(blip(139, 90, 0, 0.3)) end,
  turned = function() synth.sfx(blip(494, 40, 0, 0.15)) end,
  fired = function() synth.sfx(blip(880, 90, -19, 0.2)) end,
  struck = function() synth.sfx(noise(2500, 50, 0.3)) end,
  carrier_came = function(juice) hint(juice, "carrier") end,
  shell_struck = function(_, event)
    synth.sfx(blip(1319, 90, 0, 0.3))
    if event.detail == 0 then synth.sfx(noise(1600, 180, 0.4)) end -- it breaks
  end,
  killed = function(juice, event)
    table.insert(juice.flashes, { x = event.x, y = event.y, left = 0.15, duration = 0.15 })
    synth.sfx(noise(900, 220, 0.5))
  end,
  scored = function(juice, event, round)
    local what = event.detail
    local text = (what.daring and "DARING " or "") .. (what.full and "FULL " or "") .. "+" .. what.points
    local at = what.boss and of_boss(round).above(event) or above_cells(event.x, what.cells)
    float(juice, at, text, gfx.COLOR_GREEN)
    if what.daring then synth.sfx(blip(1319, 180, 7, 0.3)) end
  end,
  spree_up = function(juice, event)
    float(juice, clear_of(event.x, event.y - 0.5, event.y + 0.5), "x" .. event.detail, gfx.COLOR_GREEN)
    synth.sfx(blip(STEP_FREQ[event.detail], 240, 5, 0.35))
  end,
  spree_down = function() synth.sfx(blip(330, 120, -5, 0.2)) end,
  spree_over = function() synth.sfx(blip(440, 380, -19, 0.35)) end,
  crushed = function(juice, event)
    float(juice, event, "CRUSHED", gfx.COLOR_WHITE)
    synth.sfx(blip(110, 260, -12, 0.55))
    effect.screen_shake(0.15, 2)
  end,
  dropped = function(juice, event)
    drop(juice, event)
    synth.sfx(blip(880, 420, -31, 0.45)) -- a long whistle down, where a Crush is a thud
  end,
  spotted = function() synth.sfx(blip(740, 90, 5, 0.25)) end,
  dashed = function() synth.sfx(noise(1600, 160, 0.35)) end,
  warning = function() synth.sfx(blip(196, 160, 0, 0.2)) end,
  lost_shield = function()
    synth.sfx(blip(587, 200, -10, 0.45))
    effect.screen_shake(0.12, 2)
  end,
  lost_piece = function()
    synth.sfx(blip(294, 260, -15, 0.5))
    effect.screen_shake(0.2, 3)
  end,
  lost_life = function(juice, event, round)
    local boss = of_boss(round)
    local killer = boss and boss.killers[event.detail]
    if killer then
      local at = boss.beside and boss.beside(event, round) or event
      float(juice, at, killer .. " -1 LIFE", gfx.COLOR_RED, KILLER_TIME)
    end
    synth.sfx(blip(220, 600, -24, 0.6))
    if event.detail == "shoved" then return end -- nothing hit you, and you should see where you go
    effect.screen_shake(0.4, 5)
    effect.flash(0.15, gfx.COLOR_RED)
  end,
  shook = function(juice)
    hint(juice, "shaking")
    synth.sfx(blip(98, 900, 3, 0.5))
    synth.sfx(noise(300, 900, 0.35))
    effect.screen_shake(0.25, 1)
  end,
  collapsed = function()
    synth.sfx(blip(82, 700, -17, 0.6))
    synth.sfx(noise(600, 600, 0.55))
    effect.screen_shake(0.3, 3)
  end,
  heard = function(juice)
    hint(juice, "exploder")
    synth.sfx(blip(147, 220, 5, 0.35))
  end,
  swelled = function() synth.sfx(blip(110, Tuning.exploder_swell * 1000, 19, 0.5)) end, -- until it bursts
  burst = function(juice, event)
    drop(juice, event)
    table.insert(juice.flashes, { x = event.x, y = event.y, left = 0.25, duration = 0.25 })
    synth.sfx(noise(1200, 300, 0.55))
  end,
  restored = function() synth.sfx(blip(165, 260, 7, 0.35)) end,
  fell = function(juice, event) float(juice, event, "YOU FELL!", gfx.COLOR_RED, KILLER_TIME) end,
  heart_warned = function(juice)
    hint(juice, "heart")
    synth.sfx(blip(147, 500, -5, 0.4))
  end,
  heart_came = function()
    synth.sfx(blip(98, 700, 7, 0.6))
    synth.sfx(blip(196, 500, -7, 0.35))
    effect.screen_shake(0.2, 2)
  end,
  blighted = function() synth.sfx(blip(110, 120, -7, 0.2)) end,
  withered = function() synth.sfx(blip(196, 900, -24, 0.4)) end,
  given_away = function(juice)
    hint(juice, "given_away")
    synth.sfx(blip(740, 160, 7, 0.3))
  end,
  heart_purged = function(juice, event)
    flash_won_back(juice, event.detail.cells)
    float(juice, clear_of(event.x, event.y - 0.5, event.y + 0.5), "PURGED", gfx.COLOR_WHITE)
    for i, freq in ipairs({ 440, 659, 880 }) do synth.sfx(blip(freq, 300 + 150 * i, 5, 0.35)) end
    effect.screen_shake(0.2, 3)
  end,
  purged = function(juice, event) drop(juice, event) end,
  trailed = function() synth.sfx(blip(110, 120, -7, 0.2)) end,
  laid = function(juice)
    hint(juice, "egg")
    synth.sfx(blip(147, 160, 12, 0.35))
  end,
  hatched = function(juice, event)
    table.insert(juice.flashes, { x = event.x, y = event.y, color = gfx.COLOR_RED, left = 0.25, duration = 0.25 })
    synth.sfx(noise(1200, 140, 0.35))
    synth.sfx(blip(587, 180, 12, 0.3))
  end,
  squashed = function(juice, event)
    table.insert(juice.flashes, { x = event.x, y = event.y, color = gfx.COLOR_INDIGO, left = 0.15, duration = 0.15 })
    synth.sfx(noise(1800, 80, 0.3))
  end,
  fled = function(juice)
    hint(juice, "blighter")
    synth.sfx(blip(587, 110, 7, 0.2))
  end,
  trail_undone = function(juice, event)
    flash_won_back(juice, event.detail.cells)
    for i, freq in ipairs({ 440, 659 }) do synth.sfx(blip(freq, 250 + 150 * i, 5, 0.3)) end
  end,
  armor_opened = function(juice, event, round)
    float(juice, of_boss(round).above(event), "ARMOR OPEN", gfx.COLOR_YELLOW)
    synth.sfx(blip(392, 450, 12, 0.45))
  end,
  armor_closed = function() synth.sfx(blip(392, 300, -12, 0.35)) end,
  stunned = function(juice, event, round)
    float(juice, of_boss(round).above(event), "STUNNED", gfx.COLOR_YELLOW)
    synth.sfx(blip(587, 350, -10, 0.4))
  end,
  deflected = function() synth.sfx(blip(1500, 30, 0, 0.12)) end,
  vanished = function(juice, event)
    table.insert(juice.falls, {
      x = event.x, y = event.y, dx = 0, dy = 0, angle = 0, kind = event.detail.kind, left = FALL_TIME, duration = FALL_TIME,
    })
  end,
  door_hidden = function(juice) hint(juice, "door") end,
  destroyed = function()
    synth.sfx(noise(700, 1200, 0.6))
    synth.sfx(blip(147, 1200, -20, 0.6))
    effect.flash(0.25, gfx.COLOR_WHITE)
    effect.slow_mo(1.6, 0.35)
  end,
  cleared = function() effect.flash(0.2, gfx.COLOR_WHITE) end, -- its jingle plays with the card
}

local function fade(list, dt)
  for i = #list, 1, -1 do
    list[i].left = list[i].left - dt
    if list[i].left <= 0 then table.remove(list, i) end
  end
end

-- Now and then one cell that hides a shard glints, never the same one twice in a
-- row while there are others. `juice.glint` is that cell, or nil.
local function update_glint(juice, board, dt)
  local glint = juice.glint
  if glint then
    glint.left = glint.left - dt
    if glint.left <= 0 or not board:shows_shard(glint.x, glint.y) then juice.glint = nil end
    return
  end
  juice.glint_wait = juice.glint_wait - dt
  if juice.glint_wait > 0 then return end
  juice.glint_wait = Tuning.glint_interval
  local cells, last = {}, nil
  for y = 1, board.rows do
    for x = 1, board.cols do
      local i = board:index(x, y)
      if board:shows_shard(x, y) then
        if i == juice.last_glint then last = { x = x, y = y } else table.insert(cells, { x = x, y = y }) end
      end
    end
  end
  local cell = #cells > 0 and cells[math.random(#cells)] or last
  if not cell then return end
  juice.glint = { x = cell.x, y = cell.y, left = Tuning.glint_time }
  juice.last_glint = board:index(cell.x, cell.y)
end

-- Lines of the tutorial that come with how things stand, and not with an event.
local function hint_at_state(juice, round)
  local loses_shards = round.board:is_door_found() and not round.boss and round.player.bar:slot()
  if loses_shards then hint(juice, "spend") end
end

local CAUSES = {
  hunter = "A hunter got you", dasher = "A dasher got you", exploder = "An exploder got you",
  blighter = "A blighter got you", larva = "A larva got you", ghost = "The ghost got you", fall = "You fell with the floor",
}

-- What took the last Life you lost, as a sentence.
function Feedback.cause_of(round)
  local boss = of_boss(round)
  return boss and boss.causes[round.taken_by] or CAUSES[round.taken_by]
end

-- Do you still see your body go after a Shove? Until it is gone the Run doesn't end, nor do you
-- show where you start again.
function Feedback.is_lost(juice) return juice.lost_body ~= nil end

-- A tick for each of the last seconds in which you can still Purge.
local function tick_heart(juice, round)
  local left = round:heart_time_left()
  local second = left and left <= Tuning.heart_ends and math.ceil(left) or nil
  if second and second ~= juice.heart_second then synth.sfx(blip(880, 60, 0, 0.25)) end
  juice.heart_second = second
end

function Feedback.update(juice, round, dt)
  if juice.lost_body then
    juice.lost_body.left = juice.lost_body.left - dt
    if juice.lost_body.left <= 0 then juice.lost_body = nil end
  end
  fade(juice.flashes, dt)
  fade(juice.floats, dt)
  if juice.hint then
    juice.hint.left = juice.hint.left - dt
    if juice.hint.left <= 0 then juice.hint = nil end
  end
  juice.hurry = juice.hurry and juice.hurry > dt and juice.hurry - dt or nil
  fade(juice.falls, dt)
  fade(juice.debris, dt)
  update_glint(juice, round.board, dt)
  juice.opened = util.approach(juice.opened, round.was_armored and 0 or 1, dt / ARMOR_TIME)
  juice.outlines = Outlines.update(juice.outlines, round.monsters, dt)
  juice.landed = 0
  local boss = of_boss(round)
  for _, event in ipairs(round.events) do
    local own, shared = boss and boss.reactions[event.name], reactions[event.name]
    if own then own(juice, event, round) end
    if shared then shared(juice, event, round) end
  end
  if boss then boss.update(juice, round) end
  hint_at_state(juice, round)
  tick_heart(juice, round)
end

return Feedback
