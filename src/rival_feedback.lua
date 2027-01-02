-- Turns what the Rival does into sound, effects, texts and hints, next to the reactions to every
-- Boss in feedback.lua. boss.lua says what it needs to have.
--
-- `juice.beam` is its last shot, for rival_view.lua: the `cells` it went through, whether
-- those are in a row (`is_level`) or a column, and when. `juice.lost_body` is the body of a
-- `player`, by their number, after its last Shove, for view.lua: it falls into the `hole`, or without one is Crushed.

local Juice = require("src.juice")
local Tuning = require("src.tuning")

local RivalFeedback = {}

local blip, noise, float, hint = Juice.blip, Juice.noise, Juice.float, Juice.hint

RivalFeedback.killers = { shoved = "SHOVED OFF THE FLOOR!", crushed = "CRUSHED!" }

RivalFeedback.causes = { shoved = "The rival shoved you off", crushed = "The rival crushed you", laser = "The rival's laser hit you" }

local HINTS = {
  yours = "ON YOUR GROUND YOU CAN SHOVE IT OFF THE FLOOR!",
  blight = "ON BLIGHT IT CAN SHOVE YOU OFF THE FLOOR!",
  small = "TOO SMALL TO SHOVE IT! GROW, OR TAKE THE FLOOR!",
  mark = "%d%% IS YOURS: IT SHRINKS, AS LONG AS YOU HOLD IT!",
  tremble = "YOU LOSE GROUND! TAKE IT BACK OR IT GROWS!",
  laser = "OUT OF THE RED LINE, OR ONTO YOUR GROUND!",
}

local INK = gfx.COLOR_INDIGO -- of what it takes
local TAKEN_FLASH, WON_FLASH = 0.35, 0.5

function RivalFeedback.above(event)
  return { x = event.x, y = event.y - 1.6 }
end

-- The text of a lost Life: clear of your body.
function RivalFeedback.beside(event)
  return { x = event.x, y = event.y > 2.5 and event.y - 1.5 or event.y + 2 }
end

local function flash(juice, cells, color, time)
  for _, cell in ipairs(cells) do
    table.insert(juice.flashes, { x = cell.x - 0.5, y = cell.y - 0.5, color = color, left = time, duration = time })
  end
end

local CRUSH_THUD = blip(110, 260, -12, 0.55) -- that of every Crush

-- It has lost a Form to your Shove.
local function tell_loss(juice, event, round, text)
  local boss = round.boss
  local at = { x = event.x, y = event.y < 7 and event.y + 2.6 or event.y - 2.6 } -- clear of its body and of the Points
  float(juice, at, ("%s %d OF %d"):format(text, boss.full_toughness - boss.toughness, boss.full_toughness), gfx.COLOR_WHITE, 1.5)
  effect.screen_shake(0.3, 4)
  effect.hitstop(0.1)
end

-- For view.lua: how your body went.
local function lose_body(juice, event, time)
  local how = event.detail
  juice.lost_body = {
    player = event.player,
    x = event.x, y = event.y, dx = how.dx, dy = how.dy, cells = how.cells, hole = how.hole, left = time, duration = time,
  }
end

RivalFeedback.reactions = {
  rival_charging = function() synth.sfx(blip(110, 400, 5, 0.35)) end,
  rival_captured = function(juice, event)
    flash(juice, event.detail.cells, INK, TAKEN_FLASH)
    synth.sfx(blip(98, 500, -7, 0.5))
    synth.sfx(blip(147, 400, -7, 0.3))
  end,
  shoved = function()
    synth.sfx(blip(147, 120, 5, 0.45))
    effect.screen_shake(0.08, 1)
  end,
  shoved_you = function()
    synth.sfx(blip(82, 220, -7, 0.55))
    effect.screen_shake(0.15, 2)
  end,
  you_fell = function(juice, event)
    lose_body(juice, event, Tuning.your_fall)
    synth.sfx(blip(880, Tuning.your_fall * 1000, -36, 0.5))
  end,
  you_were_crushed = function(juice, event)
    lose_body(juice, event, Tuning.shove_crush)
    synth.sfx(CRUSH_THUD)
  end,
  too_small = function(juice) hint(juice, "small", HINTS.small) end,
  rival_fell = function(juice, event, round)
    tell_loss(juice, event, round, "SHOVED OFF!")
    synth.sfx(blip(880, 600, -36, 0.5))
  end,
  rival_crushed = function(juice, event, round)
    tell_loss(juice, event, round, "CRUSHED!")
    synth.sfx(CRUSH_THUD)
  end,
  rival_returned = function()
    synth.sfx(blip(98, 400, 12, 0.5))
    effect.screen_shake(0.15, 2)
  end,
  mark_passed = function(juice, event)
    hint(juice, "mark", HINTS.mark:format(util.round(Tuning.rival_marks[1] * 100)))
    float(juice, RivalFeedback.above(event), "IT SHRINKS!", gfx.COLOR_YELLOW)
    synth.sfx(blip(587, 450, -12, 0.45))
  end,
  trembled = function(juice)
    hint(juice, "tremble", HINTS.tremble)
    synth.sfx(blip(110, Tuning.rival_tremble * 1000, 12, 0.45)) -- until it grows
  end,
  regrew = function(juice, event)
    float(juice, RivalFeedback.above(event), "IT GREW BACK!", gfx.COLOR_RED)
    synth.sfx(blip(147, 400, 12, 0.5))
  end,
  rival_aimed = function(juice)
    hint(juice, "laser", HINTS.laser)
    synth.sfx(blip(740, Tuning.rival_warning * 1000, 7, 0.35))
  end,
  rival_fired = function(juice, event, round)
    juice.beam = { cells = event.detail.cells, is_level = event.detail.is_level, at = round.stats.time }
    synth.sfx(blip(880, 260, -26, 0.5))
    synth.sfx(noise(2000, 160, 0.35))
  end,
  lasered = function(juice, event) float(juice, event, "STUNNED", gfx.COLOR_RED) end,
  won_back = function(juice, event) flash(juice, event.detail.cells, gfx.COLOR_WHITE, WON_FLASH) end,
}

function RivalFeedback.update(juice, round)
  local boss = round.boss
  if not boss:is_on_floor() then return end
  for _, player in ipairs(round:players_inside()) do
    if boss:threatens(round, player) then hint(juice, "blight", HINTS.blight) end
  end
  if boss:can_be_shoved(round) then hint(juice, "yours", HINTS.yours) end
end

return RivalFeedback
