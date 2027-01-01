-- Turns what the Stomper does into sound, effects, texts and hints, next to the
-- reactions to every Boss in feedback.lua. boss.lua says what it needs to have.

local Juice = require("src.juice")
local Plates = require("src.plates")
local Tuning = require("src.tuning")

local StomperFeedback = {}

local blip, noise, hint = Juice.blip, Juice.noise, Juice.hint

StomperFeedback.killers = { stomp = "STOMPED!", touch = "TOUCHED IT!", shockwave = "SHOCKWAVE!" }

StomperFeedback.causes = { stomp = "The stomper landed on you", touch = "You touched the stomper", shockwave = "The shockwave hit you" }

local HINTS = {
  armor = "CAPTURE %d%% TO OPEN THE STOMPER'S ARMOR!",
  cracks = "CRACKED CELLS CAN'T BE CAPTURED FOR A WHILE!",
  shadow = "ARMOR OPEN! CAPTURE THE RED CELLS!",
  paths = "STAY OUT OF THE RED PATHS OR LOSE A LIFE!",
}

-- Where a text about it goes, clear of its eye.
function StomperFeedback.above(event)
  return { x = event.x, y = event.y - Tuning.stomper_side / 2 - 0.1 }
end

-- The plate at that place breaks off and flies away from its middle.
local function break_off(juice, event, column, row, time)
  local angle = (column == 0 and row == 0) and -math.pi / 2 or math.atan(row, column)
  local away = util.vec_from_angle(angle, 3 + math.random() * 2)
  table.insert(juice.debris, {
    x = event.x + column, y = event.y + row, dx = away.x, dy = away.y,
    spin = (math.random() < 0.5 and -1 or 1) * (4 + math.random() * 5),
    eye = column >= 0 and column < 1 and row >= 0 and row < 1, -- only one can take it along
    left = time, duration = time,
  })
end

StomperFeedback.reactions = {
  hopped = function() synth.sfx(blip(98, 70, -6, 0.2)) end,
  leapt = function() synth.sfx(blip(165, 420, 24, 0.4)) end,
  loomed = function() synth.sfx(blip(392, 500, -8, 0.25)) end,
  stomped = function(juice, event, round)
    if juice.hinted.armor and event.detail.cracks then hint(juice, "cracks", HINTS.cracks) end
    if round:is_boss_armored() then hint(juice, "armor", HINTS.armor:format(util.round(round.board.armor * 100))) end
    local hurts = event.detail.hurts
    for _, cell in ipairs(event.detail.lost) do
      table.insert(juice.flashes, {
        x = cell.x - 0.5, y = cell.y - 0.5, color = hurts and gfx.COLOR_WHITE or gfx.COLOR_RED, left = 0.4, duration = 0.4,
      })
    end
    synth.sfx(blip(73, 400, -10, 0.65))
    effect.screen_shake(0.3, hurts and 5 or 3)
    if event.detail.blocked then Juice.armored(juice, StomperFeedback.above(event)) end
    if not hurts then return end
    juice.broken = (juice.broken or 0) + 1
    local corner = Plates.CORNERS[juice.broken]
    if corner then break_off(juice, event, corner[1], corner[2], 0.8) end
    synth.sfx(noise(1400, 350, 0.55))
    effect.hitstop(0.12)
  end,
  armor_opened = function(juice) hint(juice, "shadow", HINTS.shadow) end,
  destroyed = function(juice, event)
    Plates.each(function(column, row)
      if not Plates.is_corner(column, row) then break_off(juice, event, column, row, 1.3) end -- those are gone already
    end)
  end,
}

function StomperFeedback.update(juice, round)
  if round.boss.mood == "aloft" then hint(juice, "paths", HINTS.paths) end
end

return StomperFeedback
