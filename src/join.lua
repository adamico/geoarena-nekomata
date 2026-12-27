-- The screen on which two people each press a button on their own device to join. It shows
-- who has which body, and the first to press gets the blue one.

local Controls = require("src.controls")
local View = require("src.view")

local Join = {}

local MIDDLE = 160 -- pixels, as all that follow
local TOP, WIDTH, HEIGHT = 40, 128, 94
local LEFTS = { 24, 168 }
local DOT = 32

-- What the devices of those who have joined call that button, or the one in use.
local function label(action)
  local names = {}
  for number = 1, 2 do
    local name = Controls.has_joined(number) and Controls.label(action, number)
    if name and name ~= names[1] then table.insert(names, name) end
  end
  return #names > 0 and table.concat(names, " / ") or Controls.label(action)
end

local function draw_player(number)
  local left, has_joined = LEFTS[number], Controls.has_joined(number)
  local middle = left + WIDTH // 2
  gfx.rect(left, TOP, WIDTH, HEIGHT, has_joined and gfx.COLOR_LIGHT_GRAY or gfx.COLOR_DARK_GRAY)
  View.text_centred("Player " .. number, middle, TOP + 6, has_joined and gfx.COLOR_WHITE or gfx.COLOR_INDIGO)
  View.draw_dot(number, middle - DOT // 2, TOP + 24, DOT, not has_joined)
  if has_joined then
    View.text_centred(Controls.on_pad(number) and "Gamepad" or "Keyboard", middle, TOP + 70, gfx.COLOR_WHITE)
    return
  end
  local partner = 3 - number
  if not Controls.has_joined(partner) or Controls.on_pad(partner) then -- or else the keyboard is taken
    View.text_centred("Keyboard: press " .. Controls.join_key(), middle, TOP + 62, gfx.COLOR_LIGHT_GRAY)
  end
  View.text_centred("Gamepad: A or Cross", middle, TOP + 76, gfx.COLOR_LIGHT_GRAY)
end

function Join.draw()
  gfx.clear(gfx.COLOR_BLACK)
  View.text_centred("2 PLAYERS", MIDDLE, 6, gfx.COLOR_WHITE, 2)
  for number = 1, 2 do draw_player(number) end
  local is_full = Controls.has_joined(1) and Controls.has_joined(2)
  local prompt = is_full and ("Press %s to start"):format(label(input.BTN1)) or "Press a button on your own device to join"
  View.text_centred(prompt, MIDDLE, 144, gfx.COLOR_YELLOW)
  View.text_centred(label(input.BTN2) .. ": go back", MIDDLE, 160, gfx.COLOR_INDIGO)
end

return Join
