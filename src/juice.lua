-- The sounds and texts that feedback.lua and the feedback of each Boss are made of. The
-- `juice` table they fill is the one from `Feedback.new`.

local Juice = {}

function Juice.blip(freq, decay, slide, volume)
  return { model = synth.VA, morph = 1, freq = freq, decay = decay, slide = slide or 0, volume = volume or 0.35 }
end

function Juice.noise(pin, decay, volume)
  return { model = synth.PARTICLE, harmonics = 0, timbre = 1, pin = pin, decay = decay, volume = volume }
end

function Juice.float(juice, event, text, color, time)
  time = time or 0.9
  table.insert(juice.floats, { x = event.x, y = event.y, text = text, color = color, left = time, duration = time })
end

-- What would have hurt a Boss did nothing: its armor is closed.
function Juice.armored(juice, at)
  Juice.float(juice, at, "ARMORED", gfx.COLOR_WHITE)
  synth.sfx(Juice.blip(1175, 300, -3, 0.4))
end

local HINT_TIME = 6

-- A line of the tutorial. It shows only the first time in a Round that its name comes up.
function Juice.hint(juice, name, text)
  if juice.hinted[name] then return end
  juice.hinted[name] = true
  juice.hint = { text = text, left = HINT_TIME, duration = HINT_TIME }
  synth.sfx(Juice.blip(1109, 60, 0, 0.25))
end

return Juice
