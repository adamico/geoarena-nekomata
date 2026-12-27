-- The screen on which two people each press a button on their own device to join. It shows
-- who has which body, and the first to press gets the blue one. If a
-- device is lost during the Run, it says how to come back.

local Controls = require("src.controls")
local View = require("src.view")

local Join = {}

local MIDDLE = 160 -- pixels, as all that follow
local TOP, WIDTH, HEIGHT = 40, 128, 94
local LEFTS = { 24, 168 }
local DOT = 32

-- What to press on a device that hasn't joined, in two lines.
local function draw_ways_to_join(middle, y)
  if Controls.is_keyboard_free() then
    View.text_centred("Keyboard: press " .. Controls.join_key(), middle, y, gfx.COLOR_LIGHT_GRAY)
  end
  View.text_centred("Gamepad: A or Cross", middle, y + 14, gfx.COLOR_LIGHT_GRAY)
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
  draw_ways_to_join(middle, TOP + 62)
end

function Join.draw()
  gfx.clear(gfx.COLOR_BLACK)
  View.text_centred("2 PLAYERS", MIDDLE, 6, gfx.COLOR_WHITE, 2)
  for number = 1, 2 do draw_player(number) end
  local is_full = #Controls.missing(2) == 0
  local prompt = is_full and ("Press %s to start"):format(Controls.shared_label(input.BTN1))
    or "Press a button on your own device to join"
  View.text_centred(prompt, MIDDLE, 144, gfx.COLOR_YELLOW)
  local way_back = is_full and "%s: go back" or "Once you have joined, %s goes back"
  View.text_centred(way_back:format(Controls.shared_label(input.BTN2)), MIDDLE, 160, gfx.COLOR_INDIGO)
end

-- Over a Run that waits for the players with these `numbers`, whose devices are lost.
function Join.draw_missing(numbers)
  local left, top, width, height = 60, 46, 200, 96
  gfx.rect_fill(left, top, width, height, gfx.COLOR_BLACK)
  gfx.rect(left, top, width, height, gfx.COLOR_LIGHT_GRAY)
  View.text_centred("PAUSED", MIDDLE, top + 6, gfx.COLOR_WHITE, 2)
  local is_one = #numbers == 1
  local who = is_one and ("Player %d has no device"):format(numbers[1]) or "Both players have no device"
  View.text_centred(who, MIDDLE, top + 34, gfx.COLOR_YELLOW)
  if is_one then View.draw_dot(numbers[1], left + 12, top + 34, 12) end
  draw_ways_to_join(MIDDLE, top + 52)
  if not is_one then View.text_centred("The first to press is player 1", MIDDLE, top + 80, gfx.COLOR_INDIGO) end
end

return Join
