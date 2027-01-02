-- The screen on which two people each press a button on their own device to join. It shows
-- who has which body, and the first to press gets the blue one. Whoever is alone can give the
-- other seat to the CPU, until another device takes it. If a device is lost during the Run, it
-- says how to come back.

local Controls = require("src.controls")
local Seats = require("src.seats")
local View = require("src.view")

local Join = {}

local MIDDLE = 160 -- pixels, as all that follow
local TOP, WIDTH, HEIGHT = 40, 128, 94
local LEFTS = { 24, 168 }
local DOT = 32

function Join.new()
  Controls.free_players()
  return {
    joined = {}, -- who had a device a frame ago: the press that joins mustn't do anything else
    cpu = false, -- does the CPU have its seat?
  }
end

function Join.has_cpu(join) return join.cpu end

-- Returns the next scene once somebody chooses it: "title", or "start".
function Join.update(join)
  local joined, had_cpu = join.joined, join.cpu
  join.joined = { Controls.has_joined(1), Controls.has_joined(2) }
  if join.joined[2] and not join.joined[1] then -- player 1's device is lost: the next to press is player 1
    Controls.free_players()
    join.joined = {}
    return nil
  end
  if join.joined[Seats.CPU] then join.cpu = false end
  local is_full = joined[1] and (joined[2] or join.cpu)
  for player = 1, 2 do
    if joined[player] and Controls.pressed(input.BTN2, player) then return "title" end
    if joined[player] and is_full and Controls.pressed(input.BTN1, player) then return "start" end
  end
  local can_choose = joined[1] and not join.joined[Seats.CPU]
  if can_choose and Controls.pressed(input.BTN3, 1) then join.cpu = not had_cpu end
end

-- What to press on a device that hasn't joined, in two lines.
local function draw_ways_to_join(middle, y)
  if Controls.is_keyboard_free() then
    View.text_centred("Keyboard: press " .. Controls.join_key(), middle, y, gfx.COLOR_LIGHT_GRAY)
  end
  View.text_centred("Gamepad: A or Cross", middle, y + 14, gfx.COLOR_LIGHT_GRAY)
end

local function draw_player(number, is_cpu)
  local left, is_taken = LEFTS[number], is_cpu or Controls.has_joined(number)
  local middle = left + WIDTH // 2
  gfx.rect(left, TOP, WIDTH, HEIGHT, is_taken and gfx.COLOR_LIGHT_GRAY or gfx.COLOR_DARK_GRAY)
  View.text_centred("Player " .. number, middle, TOP + 6, is_taken and gfx.COLOR_WHITE or gfx.COLOR_INDIGO)
  View.draw_dot(number, middle - DOT // 2, TOP + 24, DOT, not is_taken)
  if is_taken then
    local who = is_cpu and "CPU" or Controls.on_pad(number) and "Gamepad" or "Keyboard"
    View.text_centred(who, middle, TOP + 70, gfx.COLOR_WHITE)
    return
  end
  draw_ways_to_join(middle, TOP + 62)
end

local function prompt_of(join)
  if #Controls.missing(2, join.cpu) == 0 then
    return ("Press %s to start"):format(Controls.shared_label(input.BTN1))
  end
  if Controls.has_joined(1) then
    return ("Join with another device, or %s: the CPU"):format(Controls.label(input.BTN3, 1))
  end
  return "Press a button on your own device to join"
end

local function way_back_of(join)
  local back = Controls.shared_label(input.BTN2)
  if join.cpu and Controls.has_joined(1) then
    return ("%s: without the CPU   %s: go back"):format(Controls.label(input.BTN3, 1), back)
  end
  local has_joined = Controls.has_joined(1) or Controls.has_joined(2)
  return (has_joined and "%s: go back" or "Once you have joined, %s goes back"):format(back)
end

function Join.draw(join)
  gfx.clear(gfx.COLOR_BLACK)
  View.text_centred("2 PLAYERS", MIDDLE, 6, gfx.COLOR_WHITE, 2)
  for number = 1, 2 do draw_player(number, number == Seats.CPU and join.cpu) end
  View.text_centred(prompt_of(join), MIDDLE, 144, gfx.COLOR_YELLOW)
  View.text_centred(way_back_of(join), MIDDLE, 160, gfx.COLOR_INDIGO)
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
