-- The rules, checked without a window:
--
--   ./run_tests.sh
--
-- It runs inside the engine, so the tests use the real `util`. A failure
-- raises, which makes the check exit non-zero.

local Board = require("src.board")
local Blighter = require("src.blighter")
local Boards = require("src.boards")
local Canvas = require("src.canvas")
local Controls = require("src.controls")
local Cpu = require("src.cpu")
local CpuWords = require("src.cpu_words")
local Dasher = require("src.dasher")
local Egg = require("src.egg")
local Exploder = require("src.exploder")
local Feedback = require("src.feedback")
local Forms = require("src.forms")
local Ghost = require("src.ghost")
local Hunter = require("src.hunter")
local Join = require("src.join")
local Keep = require("src.keep")
local Larva = require("src.larva")
local Music = require("src.music")
local Outlines = require("src.outlines")
local Round = require("src.round")
local Run = require("src.run")
local Search = require("src.search")
local Title = require("src.title")
local Tuning = require("src.tuning")
local Victory = require("src.victory")
local Voice = require("src.voice")
local World2 = require("src.world_2")
local World3 = require("src.world_3")

-- Boards for the rules alone, so that the floors of the game can change without them.
local PIT_BOARD = {
  floor = {
    "..................",
    "..................",
    "....##......##....",
    "....##......##....",
    "..................",
    "..................",
    "....##......##....",
    "....##......##....",
    "..................",
    "..................",
  },
  goal = Boards[2].goal,
  pressure = Boards[2].pressure,
}
local function on_first_halls(definition)
  local board = {}
  for key, value in pairs(definition) do board[key] = value end
  board.floor = World2[1].floor
  board.collapse = { bridges_stay = definition.collapse.bridges_stay }
  for _, key in ipairs({ "bridges", "halls" }) do board.collapse[key] = World2[1].collapse[key] end
  return board
end
local EXPLODER_BOARD, GATE_BOARD = on_first_halls(World2[2]), on_first_halls(World2[3])

local DT = 1 / 60

local function equal(actual, expected, what)
  if actual ~= expected then
    error(("%s: expected %s, got %s"):format(what, tostring(expected), tostring(actual)), 2)
  end
end

local function intent(changes)
  local result = Controls.idle()
  for key, value in pairs(changes or {}) do result[key] = value end
  return result
end

-- A round nothing interrupts: no Monsters arrive, and no shards are there. It is for one
-- player if `player_count` is left out.
local function quiet_round(player_count)
  local round = Round.new(Boards[1], player_count)
  round.spawn_wait = math.huge
  round.board.shards = {}
  return round
end

-- `partner_changes` are for the intent of a second player.
local function run(round, seconds, changes, partner_changes)
  for _ = 1, util.round(seconds / DT) do round:update(DT, intent(changes), intent(partner_changes)) end
end

local function saw(round, seconds, changes, name)
  for _ = 1, util.round(seconds / DT) do
    round:update(DT, intent(changes))
    for _, event in ipairs(round.events) do
      if event.name == name then return true end
    end
  end
  return false
end

local function stand(round, x, y, size)
  round.players[1]:place(x, y)
  round.players[1].size = size or Forms.DOT
end

local function own(round, cells)
  for _, cell in ipairs(cells) do round.board:claim(cell.x, cell.y) end
end

-- The only Ghost there is, after the first player or the one with that `number`.
local function add_ghost(round, x, y, number)
  round.ghosts = { Ghost.new(x, y, round.players[number or 1]) }
end

local function add_hunter(round, x, y)
  local hunter = Hunter.new(x, y)
  hunter.target_x, hunter.target_y = x, y
  table.insert(round.monsters, hunter)
  return hunter
end

local function add_dasher(round, x, y)
  local dasher = Dasher.new(x - 0.5, y - 0.5)
  table.insert(round.monsters, dasher)
  return dasher
end

-- How many "Dashers,Hunters" there are.
local function count_monsters(round)
  local count = { dasher = 0, hunter = 0 }
  for _, monster in ipairs(round.monsters) do count[monster.kind] = count[monster.kind] + 1 end
  return count.dasher .. "," .. count.hunter
end

local tests = {}

tests["each form contains the one before"] = function()
  for size = 2, Forms.SQUARE do
    local bigger = {}
    for _, cell in ipairs(Forms.cells(size, 1, 5, 5)) do bigger[cell.x .. "," .. cell.y] = true end
    for _, cell in ipairs(Forms.cells(size - 1, 1, 5, 5)) do
      equal(bigger[cell.x .. "," .. cell.y], true, Forms.name(size) .. " keeps " .. cell.x .. "," .. cell.y)
    end
  end
end

tests["every form fits in every corner, whichever way it faces"] = function()
  local board = Board.new({ { x = 1, y = 1 } })
  for size = 1, 5 do
    for rotation = 0, 3 do
      for _, corner in ipairs({ { 1, 1 }, { 18, 1 }, { 1, 10 }, { 18, 10 } }) do
        local x, y, r = Forms.fit(board, size, rotation, corner[1], corner[2])
        equal(board:has_all(Forms.cells(size, r, x, y)), true, Forms.name(size) .. " in a corner")
      end
    end
  end
end

tests["a turn into the edge of the board is refused"] = function()
  local round = quiet_round()
  stand(round, 5, 10, 2)
  equal(round.players[1]:turn(round.board, 1), false, "Line turning down off the bottom row")
  equal(round.players[1].rotation, 0, "rotation")
end

tests["a turn goes right or left, and the two undo each other"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 2)
  round:update(DT, intent({ turn = 1 }))
  equal(round.players[1]:cells()[2].y, 6, "row of the second piece after a turn right")
  round:update(DT, intent({ turn = -1 }))
  equal(round.players[1].rotation, 0, "rotation after turning back")
  round:update(DT, intent({ turn = -1 }))
  equal(round.players[1]:cells()[2].y, 4, "row of the second piece after a turn left")
end

local function contains(list, wanted)
  for _, value in ipairs(list) do
    if value == wanted then return true end
  end
  return false
end

local memory = Controls.new() -- of the controls, from one read to the next

-- Read the controls with these actions held, `pressed` being the ones that just went down.
local function read_with(held, pressed)
  local real_held, real_pressed = input.held, input.pressed
  input.held = function(action) return contains(held, action) end
  input.pressed = function(action) return contains(pressed or {}, action) end
  local ok, result = pcall(Controls.read, memory)
  input.held, input.pressed = real_held, real_pressed
  if not ok then error(result, 2) end
  return result
end

local function aims(held, pressed, x, y, what)
  local result = read_with(held, pressed)
  equal(result.aim_x, x, what .. ", across")
  equal(result.aim_y, y, what .. ", down")
end

tests["each face button fires its own way, and the last one pressed wins"] = function()
  local down, right, up, left = input.BTN1, input.BTN2, input.BTN3, input.BTN4
  aims({ down }, { down }, 0, 1, "south")
  aims({ right }, { right }, 1, 0, "east")
  aims({ up }, { up }, 0, -1, "north")
  aims({ left }, { left }, -1, 0, "west")
  aims({ left, down }, { down }, 0, 1, "south pressed over west")
  aims({ left, down }, {}, 0, 1, "both still held")
  aims({ left }, {}, -1, 0, "south let go")
  aims({}, {}, 0, 0, "nothing held")
end

tests["the right stick fires the way it leans most, but only on a gamepad"] = function()
  local real_stick, real_source = input.stick, input.last_source
  local x, y, source = 0, 0, input.SOURCE_GAMEPAD
  input.stick = function(n) if n == 2 then return x, y end return 0, 0 end
  input.last_source = function() return source end
  local ok, message = pcall(function()
    for _, case in ipairs({
      { 1, 0, 1, 0 }, { -0.8, 0.5, -1, 0 }, { 0.2, -0.9, 0, -1 }, { 0, 0.5, 0, 1 }, { 0.2, 0.2, 0, 0 },
    }) do
      x, y = case[1], case[2]
      aims({}, {}, case[3], case[4], "stick at " .. x .. "," .. y)
    end
    x, y = 1, 0
    aims({ input.BTN3 }, { input.BTN3 }, 0, -1, "a button over the stick")
    aims({}, {}, 1, 0, "the stick again once the button is up")
    source = input.SOURCE_KEYBOARD
    aims({}, {}, 0, 0, "arrow keys")
  end)
  input.stick, input.last_source = real_stick, real_source
  if not ok then error(message, 0) end
end

tests["L2 captures, L1 and R1 turn, and R2 buys"] = function()
  equal(read_with({ input.L2 }).capture, true, "capture on L2")
  equal(read_with({ input.BTN1, input.R1 }).capture, false, "capture on the old buttons")
  equal(read_with({}, { input.L1 }).turn, -1, "L1")
  equal(read_with({}, { input.R1 }).turn, 1, "R1")
  equal(read_with({}, { input.R2 }).buy, true, "R2 going down")
  equal(read_with({ input.R2 }).buy, false, "R2 held")
end

-- Plays with one device for each player, in order: its `source`, or none for a player whose
-- device is lost, and what is `down`, which are keys, or a pad's actions. The last one is
-- the latest to be used, and `remaps` are the keys chosen in the pause menu.
local function with_devices(devices, remaps, play)
  local engine = { [input.BTN1] = "J", [input.BTN2] = "K", [input.BTN3] = "L", [input.BTN4] = ";", [input.L1] = "U",
    [input.R1] = "O", [input.L2] = "7", [input.R2] = "9", [input.LEFT] = "A", [input.RIGHT] = "D", [input.UP] = "W",
    [input.DOWN] = "S", [input.SELECT] = "Tab" }
  for action, key in pairs(remaps) do engine[action] = key end
  local codes = { [input.KEY_SPACE] = "Space", [input.KEY_SEMICOLON] = ";", [input.KEY_7] = "7", [input.KEY_9] = "9" }
  for _, letter in ipairs({ "E", "I", "J", "K", "L" }) do codes[input["KEY_" .. letter]] = letter end
  local function on_pad(device) return device.source == input.SOURCE_GAMEPAD end
  local function any(test)
    for _, device in ipairs(devices) do
      if test(device) then return true end
    end
    return false
  end
  local function action_down(action, player)
    return any(function(device)
      return (not player or device == devices[player])
        and contains(device.down, on_pad(device) and action or engine[action])
    end)
  end
  local function key_down(code)
    return any(function(device) return not on_pad(device) and contains(device.down, codes[code]) end)
  end
  local fakes = {
    held = action_down, pressed = action_down, key_held = key_down, key_pressed = key_down,
    clear_players = function() devices = {} end, -- until they press again
    joined = function(player) return devices[player] ~= nil and devices[player].source ~= nil end,
    last_source = function(player)
      local device = devices[player or #devices]
      return device and device.source
    end,
    mapping_for = function(action, player)
      local device = devices[player or #devices]
      if not device or not device.source then return nil end
      return on_pad(device) and "pad " .. action or engine[action]
    end,
    stick = function(n, player)
      local device = devices[player or #devices]
      if n ~= 2 or not device or not device.stick then return 0, 0 end
      return device.stick[1], device.stick[2]
    end,
  }
  local real = {}
  for name, fake in pairs(fakes) do real[name], input[name] = input[name], fake end
  local ok, message = pcall(play)
  for name, original in pairs(real) do input[name] = original end
  Controls.label(input.BTN1) -- forgets the remaps
  if not ok then error(message, 0) end
end

local function with_device(source, down, remaps, play)
  with_devices({ { source = source, down = down } }, remaps, play)
end

local function reads(source, down, remaps, expected, what)
  with_device(source, down, remaps, function()
    local result = Controls.read(memory)
    for name, value in pairs(expected) do equal(result[name], value, what .. ", " .. name) end
  end)
end

tests["the keyboard fires with IJKL, captures with Space and buys with E"] = function()
  local keyboard = input.SOURCE_KEYBOARD
  reads(keyboard, { "I" }, {}, { aim_x = 0, aim_y = -1 }, "I")
  reads(keyboard, { "J" }, {}, { aim_x = -1, aim_y = 0 }, "J")
  reads(keyboard, { "K" }, {}, { aim_x = 0, aim_y = 1 }, "K")
  reads(keyboard, { "L" }, {}, { aim_x = 1, aim_y = 0 }, "L")
  reads(keyboard, { ";" }, {}, { aim_x = 0, aim_y = 0 }, "the engine's own key")
  reads(keyboard, { "Space" }, {}, { capture = true, buy = false }, "Space")
  reads(keyboard, { "E" }, {}, { capture = false, buy = true }, "E")
  reads(keyboard, { "7", "9" }, {}, { capture = false, buy = false }, "the engine's own keys")
end

tests["a key chosen in the pause menu replaces ours"] = function()
  local keyboard = input.SOURCE_KEYBOARD
  reads(keyboard, { "Q" }, { [input.L2] = "Q" }, { capture = true }, "the chosen key")
  reads(keyboard, { "Space" }, { [input.L2] = "Q" }, { capture = false }, "our key")
  reads(keyboard, { "Space" }, { [input.BTN1] = "Space" }, { capture = false, aim_y = 1 }, "our key given to a shot")
  with_device(keyboard, {}, { [input.L2] = "Q" }, function()
    equal(Controls.label(input.L2), "Q", "the prompt")
    equal(Controls.label(input.R2), "E", "another prompt")
  end)
end

tests["on a gamepad the right trigger captures and the left one buys"] = function()
  local pad = input.SOURCE_GAMEPAD
  reads(pad, { input.R2 }, {}, { capture = true, buy = false }, "right trigger")
  reads(pad, { input.L2 }, {}, { capture = false, buy = true }, "left trigger")
  reads(pad, { input.BTN1 }, {}, { aim_x = 0, aim_y = 1 }, "south")
  with_device(pad, {}, {}, function() equal(Controls.label(input.L2), "pad " .. input.R2, "the prompt") end)
end

tests["the controls page names both devices, whichever is in use"] = function()
  with_device(input.SOURCE_KEYBOARD, {}, { [input.L2] = "Q" }, function()
    equal(Controls.key_name(input.L2), "Q", "a chosen key")
    equal(Controls.key_name(input.UP), "W", "a key of the engine")
    equal(Controls.pad_name(input.L2), "Right trigger", "a gamepad nobody has touched")
  end)
  with_device(input.SOURCE_GAMEPAD, {}, {}, function()
    equal(Controls.key_name(input.L2), "Space", "our key")
    equal(Controls.pad_name(input.L2), "pad " .. input.R2, "a gamepad in use")
  end)
end

-- What each of two players wants, with a device each.
local function both_read(first, second, remaps)
  local intents
  with_devices({ first, second }, remaps or {}, function()
    intents = { Controls.read(memory, 1), Controls.read(memory, 2) }
  end)
  return intents[1], intents[2]
end

local function keyboard(...) return { source = input.SOURCE_KEYBOARD, down = { ... } } end
local function gamepad(...) return { source = input.SOURCE_GAMEPAD, down = { ... } } end

local function nobody() return { down = {} } end

local function same_intent(actual, expected, what)
  for name, value in pairs(intent(expected)) do equal(actual[name], value, what .. ", " .. name) end
end

tests["a keyboard and a gamepad each tell only what their own player wants"] = function()
  local keys, pad = both_read(keyboard("D", "Space", "I"), gamepad())
  same_intent(keys, { move_x = 1, tap_x = 1, capture = true, aim_y = -1 }, "the keyboard")
  same_intent(pad, {}, "the idle gamepad")
  pad, keys = both_read(gamepad(input.LEFT, input.R2, input.BTN2), keyboard())
  same_intent(pad, { move_x = -1, tap_x = -1, capture = true, aim_x = 1 }, "the gamepad")
  same_intent(keys, {}, "the idle keyboard")
end

tests["a Run for two misses whoever has no device, and someone alone is never missing"] = function()
  local function missing(devices, count)
    local numbers
    with_devices(devices, {}, function() numbers = table.concat(Controls.missing(count), " ") end)
    return numbers
  end
  equal(missing({ keyboard(), gamepad() }, 2), "", "with both devices")
  equal(missing({ nobody(), gamepad() }, 2), "1", "player 1's device lost")
  equal(missing({ keyboard() }, 2), "2", "player 2's device lost")
  equal(missing({ nobody(), nobody(), gamepad() }, 2), "1 2", "both lost, and a third device there")
  equal(missing({}, 1), "", "alone, before any device is used")
  equal(missing({ nobody(), keyboard() }, 1), "", "alone, after changing from a lost gamepad to the keyboard")
end

tests["the keyboard is free to join with until it has a number, whichever that is"] = function()
  local function is_free(...)
    local free
    with_devices({ ... }, {}, function() free = Controls.is_keyboard_free() end)
    return free
  end
  equal(is_free(gamepad(), gamepad()), true, "two gamepads")
  equal(is_free(nobody(), keyboard()), false, "player 2 on the keyboard")
  equal(is_free(nobody(), gamepad(), keyboard()), false, "the keyboard used by a third person")
end

tests["a prompt for two names the button on both devices, once if it is the same"] = function()
  local function prompt(...)
    local text
    with_devices({ ... }, {}, function() text = Controls.shared_label(input.BTN1) end)
    return text
  end
  equal(prompt(keyboard(), gamepad()), "K / pad " .. input.BTN1, "two kinds of device")
  equal(prompt(gamepad(), gamepad()), "pad " .. input.BTN1, "two gamepads")
  equal(prompt(nobody(), keyboard()), "K", "one device lost")
end

tests["our keys and the swapped triggers go to whoever has that device"] = function()
  for _, keys_first in ipairs({ true, false }) do
    local keys, pad = keyboard("E"), gamepad(input.R2)
    local first, second = both_read(keys_first and keys or pad, keys_first and pad or keys)
    if not keys_first then first, second = second, first end
    same_intent(first, { buy = true }, "E on the keyboard")
    same_intent(second, { capture = true }, "the right trigger")
  end
  local keys = both_read(keyboard("7"), gamepad())
  same_intent(keys, {}, "the engine's own key")
  keys = both_read(keyboard("Q", "Space"), gamepad(), { [input.L2] = "Q", [input.R2] = "Space" })
  same_intent(keys, { capture = true, buy = true }, "keys chosen in the pause menu")
end

tests["two gamepads don't mix, nor do their right sticks"] = function()
  local first, second = gamepad(input.UP), gamepad(input.BTN1, input.R1)
  first.stick = { -1, 0 }
  local up, turning = both_read(first, second)
  same_intent(up, { move_y = -1, tap_y = -1, aim_x = -1 }, "the first")
  same_intent(turning, { aim_y = 1, turn = 1 }, "the second")
end

tests["a player without a device wants nothing"] = function()
  with_devices({ keyboard("D", "Space", "E", "K") }, {}, function()
    same_intent(Controls.read(memory, 2), {}, "player 2")
  end)
end

tests["the join screen names a key that joins, whatever you chose in the pause menu"] = function()
  -- Only a key of the engine's joins. K is one, as its second button.
  for _, case in ipairs({
    { {}, "K" }, { { [input.BTN2] = "Q" }, "J" }, { { [input.BTN1] = "Q" }, "Q" },
  }) do
    with_devices({ keyboard() }, case[1], function() equal(Controls.join_key(), case[2], "the key") end)
  end
end

-- The join screen, frame after frame: `steps` are the `devices` in each, and what it `gives` and who
-- `sits` where at its end.
local function join_step_by_step(steps)
  local join = Join.new()
  for i, step in ipairs(steps) do
    local gives
    with_devices(step.devices, {}, function() gives = Join.update(join) end)
    equal(gives, step.gives, "the next scene after step " .. i)
    if step.cpu ~= nil then equal(Join.has_cpu(join), step.cpu, "a CPU in step " .. i) end
  end
end

tests["one person gives the empty seat to the CPU, takes it back, and starts with it"] = function()
  join_step_by_step({
    { devices = { keyboard("K") }, cpu = false },
    { devices = { keyboard("K") }, cpu = false }, -- there is nobody to start with
    { devices = { keyboard("I") }, cpu = true },
    { devices = { keyboard() }, cpu = true },
    { devices = { keyboard("I") }, cpu = false },
    { devices = { keyboard("I") }, cpu = true },
    { devices = { keyboard("K") }, cpu = true, gives = "start" },
  })
end

tests["the press that joins doesn't give the seat to the CPU"] = function()
  join_step_by_step({
    { devices = {}, cpu = false },
    { devices = { gamepad(input.BTN3) }, cpu = false },
    { devices = { gamepad() }, cpu = false },
    { devices = { gamepad(input.BTN3) }, cpu = true },
    { devices = { gamepad(input.BTN2) }, gives = "title" },
  })
end

tests["a device that joins takes the CPU's seat, and its press does nothing else"] = function()
  join_step_by_step({
    { devices = { keyboard() } },
    { devices = { keyboard("I") }, cpu = true },
    { devices = { keyboard(), gamepad(input.BTN1) }, cpu = false },
    { devices = { keyboard(), gamepad() }, cpu = false },
    { devices = { keyboard("I"), gamepad(input.BTN3) }, cpu = false }, -- no seat is empty
    { devices = { keyboard(), gamepad(input.BTN1) }, cpu = false, gives = "start" },
  })
end

tests["if player 1's device is lost, whoever is left can join again as player 1 and give the seat to the CPU"] = function()
  local join = Join.new()
  local function step(...)
    local gives, missing
    with_devices({ ... }, {}, function()
      gives = Join.update(join)
      missing = table.concat(Controls.missing(2), " ")
    end)
    equal(gives, nil, "the next scene")
    return missing
  end
  equal(step(gamepad(), keyboard()), "", "missing with both")
  equal(step(nobody(), keyboard("I")), "1 2", "missing once player 1's device is lost")
  equal(step(keyboard("I")), "2", "missing once the other has pressed again")
  equal(Join.has_cpu(join), false, "a CPU by the press that joins")
  step(keyboard())
  step(keyboard("I"))
  equal(Join.has_cpu(join), true, "a CPU by the next one")
end

tests["with the CPU, only player 1's device can be missing"] = function()
  local function missing(...)
    local numbers
    with_devices({ ... }, {}, function() numbers = table.concat(Controls.missing(2, true), " ") end)
    return numbers
  end
  equal(missing(keyboard()), "", "a keyboard, and nobody else")
  equal(missing(nobody()), "1", "the only device lost")
end

tests["moving stops at the edge and runs at the set speed"] = function()
  local round = quiet_round()
  run(round, 1, { move_x = 1 })
  equal(round.players[1].x, 7, "cell after one second at 6 cells per second, on the 7th step")
  run(round, 5, { move_x = 1 })
  equal(round.players[1].x, Board.COLS, "cell at the wall")
end

tests["a tap during a step is remembered"] = function()
  local round = quiet_round()
  round:update(DT, intent({ move_x = 1, tap_x = 1 }))
  round:update(DT, intent({ tap_y = 1 }))
  run(round, 1)
  equal(round.players[1].x .. "," .. round.players[1].y, "2,2", "cell")
end

tests["all cells under the body flip together"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 4)
  run(round, 1.5, { capture = true })
  equal(round.board.owned_count, 1, "cells before the hold is over")
  run(round, 0.2, { capture = true })
  equal(round.board.owned_count, 5, "cells after it")
end

tests["only the Square holds longer, at every Rank"] = function()
  for rank, expected in pairs({ [0] = 2.4, [3] = 0.9 }) do
    local round = quiet_round()
    stand(round, 5, 5, Forms.SQUARE)
    round.players[1].ranks.capture = rank
    run(round, expected - 0.1, { capture = true })
    equal(round.board.owned_count, 1, "cells before the hold is over")
    run(round, 0.2, { capture = true })
    equal(round.board.owned_count, 10, "cells after it")
  end
end

tests["an abandoned capture lingers for two seconds"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  run(round, 1, { capture = true })
  local kept = round.board:capture_progress(5, 5)
  run(round, 1.9)
  equal(round.board:capture_progress(5, 5), kept, "progress after 1.9 s away")
  run(round, 0.2)
  equal(round.board:capture_progress(5, 5), 0, "progress after 2.1 s away")
end

tests["noise grows with the body, and only a capture makes any"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  equal(round.players[1]:noise(), 0, "noise at rest")
  run(round, 0.1, { capture = true })
  equal(round.players[1]:noise(), 4, "Dot")
  stand(round, 9, 5, 5)
  run(round, 0.1, { capture = true })
  equal(round.players[1]:noise(), 8, "Square")
end

tests["a Hunter in earshot comes, and one further away doesn't"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 2) -- a Dot is only heard as far as a Hunter sees
  local near, far = add_hunter(round, 9.9, 4.5), add_hunter(round, 15.5, 4.5)
  run(round, 0.1, { capture = true })
  equal(near.mood, "curious", "Hunter 4.9 cells away")
  equal(far.mood, "roaming", "Hunter 11 cells away")
end

tests["Hunters are slow at first and speed up with your Share"] = function()
  local function chase_speed(share)
    local round = quiet_round()
    round.progress = function() return share end
    stand(round, 9, 5)
    local hunter = add_hunter(round, 5.6, 4.5)
    run(round, 0.4)
    equal(hunter.mood, "angry", "mood")
    return util.round(math.sqrt(hunter.vx ^ 2 + hunter.vy ^ 2) * 100)
  end
  equal(chase_speed(0.25), 198, "at 25%")
  equal(chase_speed(0.45), 264, "at 45%")
  equal(chase_speed(0.55), 330, "from 50%")
end

tests["hiding needs the whole body on your ground"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 2)
  own(round, { { x = 5, y = 5 } })
  equal(round.players[1]:is_hidden(round.board), false, "half on")
  own(round, { { x = 6, y = 5 } })
  equal(round.players[1]:is_hidden(round.board), true, "fully on")
end

tests["finishing a capture hides you at once"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  equal(saw(round, 2, { capture = true }, "captured"), true, "captured")
  equal(round.players[1]:is_hidden(round.board), true, "hidden")
end

tests["a Hunter can't see or hurt a hidden body"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  own(round, { { x = 5, y = 5 } })
  local hunter = add_hunter(round, 4.5, 4.5)
  round:update(DT, intent())
  equal(hunter.mood, "roaming", "mood")
  equal(round.stats.hits, 0, "hits")
end

tests["firing gives you away for a while"] = function()
  local round = quiet_round()
  round.players[1].ranks.laser = 1
  round:update(DT, intent({ aim_x = 1 }))
  equal(round.players[1]:is_hidden(round.board), false, "right after firing")
  run(round, 1.6)
  equal(round.players[1]:is_hidden(round.board), true, "1.6 s later")
end

tests["on your ground a Hunter can't hurt you, even while you fire"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 2)
  own(round, { { x = 5, y = 5 }, { x = 6, y = 5 } })
  round.players[1].ranks.laser = 1
  add_hunter(round, 4.5, 4.5).toughness = math.huge
  run(round, 3, { aim_x = 1 })
  equal(round.players[1]:is_hidden(round.board), false, "hidden")
  equal(round.stats.hits, 0, "hits")
end

tests["a step onto your ground protects you from its first frame"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  own(round, { { x = 6, y = 5 } })
  add_hunter(round, 4.5, 4.5)
  run(round, 0.1, { move_x = 1 })
  equal(round.players[1]:is_moving(), true, "still stepping")
  equal(round.stats.hits, 0, "hits")
end

tests["one cell off your ground is enough to be hurt"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 2)
  own(round, { { x = 5, y = 5 } })
  add_hunter(round, 4.5, 4.5)
  round:update(DT, intent())
  equal(round.stats.hits, 1, "hits")
end

-- Fails if a Hunter ever touches the body at the end of an update.
local function run_apart(round, seconds, changes)
  for _ = 1, util.round(seconds / DT) do
    round:update(DT, intent(changes))
    for _, hunter in ipairs(round.monsters) do
      if round:touches_body(hunter.x, hunter.y) then error("a Hunter is inside the body", 2) end
    end
  end
end

tests["a Hunter that hits you is thrown back about a cell, then returns"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  round.players[1].shields = 4
  local hunter = add_hunter(round, 7.5, 4.5)
  local bounces, furthest, was_away = 0, 0, false
  for _ = 1, util.round(2 / DT) do
    round:update(DT, intent())
    local away = hunter.vx > 0
    if away and not was_away then bounces = bounces + 1 end
    if bounces > 0 then furthest = math.max(furthest, hunter.x - 5.15) end
    was_away = away
  end
  if bounces < 2 then error("it never came back") end
  if furthest < 0.8 or furthest > 1.2 then error("thrown back " .. furthest .. " cells") end
  equal(hunter.mood, "angry", "mood")
end

tests["a Hunter never ends up inside the body, whatever you do"] = function()
  local moves = { { move_x = 1 }, { move_y = 1 }, { move_x = -1 }, { move_y = -1 }, { turn = 1 }, { capture = true } }
  for size = Forms.DOT, Forms.SQUARE do
    local round = quiet_round()
    for i = 0, 89 do round.board:claim(i % 18 + 1, i // 18 + 1) end -- the top half is ground
    stand(round, 9, 6, size)
    round.players[1].invulnerable = math.huge
    for i = 1, 4 do add_hunter(round, 2 + i * 3, 9.5) end
    for _ = 1, 150 do run_apart(round, 0.3, moves[math.random(#moves)]) end
  end
end

tests["you push a Hunter ahead of you without slowing down"] = function()
  local round = quiet_round()
  stand(round, 1, 5)
  round.players[1].invulnerable = math.huge
  local hunter = add_hunter(round, 4.5, 4.5)
  run_apart(round, 1, { move_x = 1 })
  equal(round.players[1].x, 7, "cell after a second at 6 cells per second")
  if hunter.x < 7 then error("the Hunter was left behind") end
end

tests["a Hunter pinned in a corner slips out beside you"] = function()
  local round = quiet_round()
  stand(round, 17, 10)
  round.players[1].invulnerable = math.huge
  add_hunter(round, 17.7, 9.7)
  run_apart(round, 0.5, { move_x = 1 })
  equal(round.players[1].x, 18, "column")
end

tests["you crush a Monster against each wall, but only on your ground"] = function()
  local walls = {
    { from = { 9, 9 }, at = { 9, 10 }, move = { move_y = 1 } },
    { from = { 9, 2 }, at = { 9, 1 }, move = { move_y = -1 } },
    { from = { 17, 5 }, at = { 18, 5 }, move = { move_x = 1 } },
    { from = { 2, 5 }, at = { 1, 5 }, move = { move_x = -1 } },
  }
  for _, wall in ipairs(walls) do
    for _, add in ipairs({ add_hunter, function(round, x, y) return add_dasher(round, x + 0.5, y + 0.5) end }) do
      for _, owned in ipairs({ true, false }) do
        local round = quiet_round()
        stand(round, wall.from[1], wall.from[2])
        own(round, { { x = wall.from[1], y = wall.from[2] } })
        if owned then own(round, { { x = wall.at[1], y = wall.at[2] } }) end
        add(round, wall.at[1] - 0.5, wall.at[2] - 0.5)
        equal(saw(round, 0.3, wall.move, "crushed"), owned, "crushed")
        equal(#round.monsters, owned and 0 or 1, "Monsters left")
        if owned then equal(round.stats.hits, 0, "hits") end
      end
    end
  end
end

tests["a Monster on your ground away from the walls is only pushed"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  for x = 5, 9 do own(round, { { x = x, y = 5 } }) end
  add_hunter(round, 6.5, 4.5)
  equal(saw(round, 0.3, { move_x = 1 }, "crushed"), false, "crushed")
end

tests["a roaming Hunter gives up a destination you are on or in front of"] = function()
  local round = quiet_round()
  own(round, { { x = 5, y = 5 }, { x = 6, y = 5 } })
  stand(round, 5, 5, 2)
  local hunter = add_hunter(round, 9.5, 4.5)
  hunter.target_x, hunter.target_y = 5.5, 4.5
  round:update(DT, intent())
  if round:touches_body(hunter.target_x, hunter.target_y) then error("still heading for the body") end
  hunter.x, hunter.y, hunter.vx, hunter.vy = 6.6, 4.5, 0, 0
  hunter.target_x, hunter.target_y = 1, 4.5
  run_apart(round, 0.5)
  if hunter.target_x == 1 and hunter.target_y == 4.5 then error("still heading through the body") end
  equal(hunter.mood, "roaming", "mood")
end

tests["a curious Hunter that bumps into you gives up without finding you"] = function()
  local round = quiet_round()
  own(round, { { x = 5, y = 5 } })
  stand(round, 5, 5)
  local hunter = add_hunter(round, 9, 4.5)
  hunter.mood = "curious"
  hunter.search = Tuning.hunter_search_time
  hunter.target_x, hunter.target_y = round.players[1]:centre()
  local roamed = false
  for _ = 1, util.round(5 / DT) do
    run_apart(round, DT)
    if hunter.mood == "angry" then error("it found you") end
    roamed = roamed or hunter.mood == "roaming"
  end
  equal(roamed, true, "went back to roaming")
  equal(round.stats.hits, 0, "hits")
end

tests["a hit drops one form and destroys the piece"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 4)
  add_hunter(round, 4.5, 4.5)
  round:update(DT, intent())
  equal(round.players[1].size, 3, "size")
  equal(round.lives, 3, "lives")
end

tests["a hit spoils the capture, and you can start another while invulnerable"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 2)
  run(round, 1, { capture = true })
  add_hunter(round, 4.5, 4.5)
  round:update(DT, intent({ capture = true }))
  equal(round.stats.hits, 1, "hits")
  equal(round.board:capture_progress(5, 5), 0, "progress after the hit")
  round.monsters = {}
  run(round, 1.4, { capture = true })
  equal(round.players[1].invulnerable > 0, true, "still invulnerable")
  equal(round.board:capture_progress(5, 5) > 0.8, true, "progress while invulnerable")
  equal(round.players[1]:noise(), Tuning.noise[1], "noise while invulnerable")
  run(round, 0.3, { capture = true })
  equal(round.board:owns(5, 5), true, "captured")
end

-- Light a slot of the Power Bar by name, then press the button.
local function buy(round, slot)
  round.players[1].bar:clear()
  repeat round.players[1].bar:advance() until round.players[1].bar:slot() == slot
  round:update(DT, intent({ buy = true }), intent())
end

tests["shards light piece, speed, capture, laser, shield, then piece again"] = function()
  local round = quiet_round()
  equal(round.players[1].bar:slot(), nil, "lit at the start")
  for i, slot in ipairs({ "piece", "speed", "capture", "laser", "shield", "piece" }) do
    round:collect_shard(round.players[1], 1, 1)
    equal(round.players[1].bar:slot(), slot, "lit by shard " .. i)
  end
end

tests["buying gives the lit slot at once and clears the bar"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  for _, power in ipairs({ "speed", "capture", "laser" }) do
    buy(round, power)
    equal(round.players[1]:rank(power), 1, power .. " rank")
    equal(round.players[1].bar:slot(), nil, "lit after buying " .. power)
  end
  buy(round, "piece")
  equal(round.players[1].size, 2, "size")
  round:update(DT, intent({ buy = true }))
  equal(round.events[1].name, "refused", "buying with nothing lit")
end

tests["a maxed slot refuses, keeps its place, and still takes a shard to pass"] = function()
  local round = quiet_round()
  stand(round, 5, 5, Forms.SQUARE)
  round.players[1].shields = 4
  round.players[1].ranks = { speed = 3, capture = 3, laser = 3 }
  for _, slot in ipairs({ "piece", "speed", "capture", "laser", "shield" }) do
    buy(round, slot)
    equal(round.events[1].name, "refused", slot)
    equal(round.players[1].bar:slot(), slot, "lit after a refusal")
  end
  equal(round.players[1].size, 5, "size")
  equal(round.players[1]:rank("laser"), 3, "laser rank")
  buy(round, "piece")
  round:collect_shard(round.players[1], 1, 1)
  equal(round.players[1].bar:slot(), "speed", "one shard past piece")
end

tests["the shield slot adds one Shield, up to one for each Cell and four at most"] = function()
  for size, most in ipairs({ 1, 2, 3, 4, 4 }) do
    local round = quiet_round()
    stand(round, 5, 5, size)
    for shields = 1, most do
      equal(round.players[1]:is_maxed("shield"), false, "maxed with fewer than " .. shields)
      buy(round, "shield")
      equal(round.players[1].shields, shields, "shields on a " .. Forms.name(size))
    end
    equal(round.players[1]:is_maxed("shield"), true, "maxed on a " .. Forms.name(size))
  end
end

tests["growing keeps your shields and makes room for one more"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  buy(round, "shield")
  equal(round.players[1]:is_maxed("shield"), true, "shield maxed on a Dot")
  buy(round, "piece")
  equal(round.players[1].shields, 1, "shields")
  equal(round.players[1]:is_maxed("shield"), false, "shield maxed on a Line")
end

tests["growing in the middle of a Capture makes it longer and louder"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  run(round, 1.5, { capture = true })
  equal(round.players[1]:noise(), 4, "noise as a Dot")
  round.players[1].bar:advance()
  round:update(DT, intent({ capture = true, buy = true }))
  equal(round.players[1]:noise(), 5, "noise as a Line")
  run(round, 1.4, { capture = true })
  equal(round.board.owned_count, 1, "cells while the new one catches up")
  run(round, 0.3, { capture = true })
  equal(round.board.owned_count, 3, "cells once it has")
end

tests["one Capture that uncovers two shards moves two slots"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 2)
  round.board.shards = { [round.board:index(5, 5)] = true, [round.board:index(6, 5)] = true }
  run(round, 1.7, { capture = true })
  equal(round.players[1].bar:slot(), "speed", "lit")
end

tests["the lit slot survives hits and lost lives"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  for _ = 1, 3 do round.players[1].bar:advance() end
  add_hunter(round, 4.5, 4.5)
  round:update(DT, intent())
  equal(round.lives, 2, "lives")
  equal(round.players[1].bar:slot(), "capture", "lit")
end

tests["a hit destroys a shield before it costs a form"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 5)
  round.players[1].shields = 1
  add_hunter(round, 4.5, 4.5)
  round:update(DT, intent())
  equal(round.players[1].shields, 0, "shields")
  equal(round.players[1].size, 5, "size with a shield")
  run(round, 1)
  equal(round.stats.hits, 1, "hits while invulnerable")
  round.players[1].invulnerable = 0
  round.monsters = {}
  add_hunter(round, 4.5, 4.5)
  round:update(DT, intent())
  equal(round.players[1].size, 4, "size without a shield")
end

tests["a hit as a Dot costs a life and a rank but no ground"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  own(round, { { x = 9, y = 9 } })
  round.players[1].ranks.capture = 2
  add_hunter(round, 4.5, 4.5)
  round:update(DT, intent())
  equal(round.lives, 2, "lives")
  equal(round.players[1].x .. "," .. round.players[1].y, "1,1", "cell")
  equal(round.players[1]:rank("capture"), 1, "capture rank")
  equal(round.board.owned_count, 2, "cells owned")
end

tests["the third life lost ends the round"] = function()
  local round = quiet_round()
  for _ = 1, 3 do
    stand(round, 5, 5)
    round.players[1].invulnerable = 0
    round.monsters = {}
    add_hunter(round, 4.5, 4.5)
    round:update(DT, intent())
  end
  equal(round.outcome, "lost", "outcome")
end

tests["shots leave from open edges, and the Square fires all round"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 2)
  equal(#round.players[1]:muzzles(1, 0), 1, "Line lengthwise")
  equal(#round.players[1]:muzzles(0, 1), 2, "Line broadside")
  stand(round, 5, 5, 5)
  equal(#round.players[1]:muzzles(1, 0), 12, "Square")
end

tests["you start unarmed"] = function()
  local round = quiet_round()
  run(round, 1, { aim_x = 1 })
  equal(#round.shots, 0, "shots")
end

tests["no shot leaves during a Capture, and pressing fire doesn't slow it"] = function()
  for size = Forms.DOT, Forms.SQUARE do
    local round = quiet_round()
    stand(round, 5, 5, size)
    round.players[1].ranks.laser = Tuning.max_rank
    local time = Tuning.capture_seconds(size, 0)
    equal(saw(round, time - 0.1, { capture = true, aim_x = 1 }, "fired"), false, "a shot from a " .. Forms.name(size))
    equal(round.board:owns(5, 5), false, "Ground before the end")
    equal(saw(round, 0.2, { capture = true, aim_x = 1 }, "captured"), true, "Capture of a " .. Forms.name(size))
  end
end

tests["you can shoot once you let go of a Capture, or when there is nothing to capture"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  round.players[1].ranks.laser = 1
  run(round, 0.5, { capture = true, aim_x = 1 })
  equal(saw(round, DT, { aim_x = 1 }, "fired"), true, "a shot after letting go")
  own(round, { { x = 5, y = 5 } })
  equal(saw(round, 1, { capture = true, aim_x = 1 }, "fired"), true, "a shot on your Ground")
end

tests["shots kill a Hunter"] = function()
  local round = quiet_round()
  round.players[1].ranks.laser = 1
  round.players[1].invulnerable = math.huge
  add_hunter(round, 3.5, 0.5)
  equal(saw(round, 5, { aim_x = 1 }, "killed"), true, "killed")
end

-- Does a shot along a row reach a Hunter that many Cells away?
local function reaches(rank, distance)
  local round = quiet_round()
  stand(round, 1, 5)
  round.players[1].ranks.laser = rank
  local hunter = add_hunter(round, 0.5 + distance, 4.5)
  hunter.pulled = true -- it stays there
  round:update(DT, intent({ aim_x = 1 }))
  run(round, 1.4)
  return hunter.toughness < Tuning.hunter_toughness
end

tests["a shot flies 7 or 12 Cells by laser Rank, and across the whole Board at Rank 3"] = function()
  for rank, range in ipairs({ 7, 12 }) do
    equal(reaches(rank, range), true, "Rank " .. rank .. " at " .. range)
    equal(reaches(rank, range + 1), false, "Rank " .. rank .. " at " .. range + 1)
  end
  equal(reaches(3, 17), true, "Rank 3 from one edge to the other")
end

tests["a shot stops at the first Monster it hits, at any Rank"] = function()
  local round = quiet_round()
  stand(round, 1, 5)
  round.players[1].ranks.laser = Tuning.max_rank
  local near, far = add_hunter(round, 3.5, 4.5), add_hunter(round, 5.5, 4.5)
  near.pulled, far.pulled = true, true
  round:update(DT, intent({ aim_x = 1 }))
  run(round, 1)
  equal(near.toughness, Tuning.hunter_toughness - 1, "the near one")
  equal(far.toughness, Tuning.hunter_toughness, "the one behind it")
end

-- Shoot from there in the direction (aim_x, aim_y), and wait until the shot is gone.
local function shoot_from(round, x, y, aim_x, aim_y)
  stand(round, x, y)
  round.players[1].ranks.laser, round.players[1].reload = Tuning.max_rank, 0
  round:update(DT, intent({ aim_x = aim_x, aim_y = aim_y }))
  run(round, 1.4)
end

tests["a Hunter you shoot from out of its sight comes to where you are"] = function()
  local round = quiet_round()
  local hunter = add_hunter(round, 14.5, 4.5)
  hunter.pulled = true -- it stays there until the shot has hit it
  equal(hunter.mood, "roaming", "before")
  shoot_from(round, 1, 5, 1, 0)
  equal(hunter.mood, "curious", "after")
  hunter.pulled = nil
  run(round, 5)
  equal(round.stats.hits > 0, true, "it found you")
end

tests["a Hunter on its way to a Noise turns to where you shoot it from"] = function()
  local round = quiet_round()
  local hunter = add_hunter(round, 9.5, 2.5)
  hunter.pulled = true
  shoot_from(round, 1, 3, 1, 0)
  equal(hunter.target_x .. "," .. hunter.target_y, "0.5,2.5", "its target")
  shoot_from(round, 10, 10, 0, -1)
  equal(hunter.target_x .. "," .. hunter.target_y, "9.5,9.5", "its target after another shot")
end

local function as_carrier(monster)
  monster.has_shard, monster.shell = true, Tuning.carrier_shell
  return monster
end

tests["about one Monster in four arrives as a Carrier, whatever its kind"] = function()
  for _, kind in ipairs({ Hunter, Dasher, Exploder, Blighter }) do
    local round, carriers = quiet_round(), 0
    for _ = 1, 4000 do
      round.monsters = {}
      round:arrive(kind, 8.5, 4.5)
      local monster = round.monsters[1]
      equal(monster.shell, monster.has_shard and Tuning.carrier_shell or nil, "shell")
      if monster.has_shard then carriers = carriers + 1 end
    end
    equal(carriers > 880 and carriers < 1120, true, "a quarter of each " .. kind.kind .. ", got " .. carriers)
  end
end

tests["no more than two Carriers are on the Board, and another can come once one is destroyed"] = function()
  for player_count = 1, 2 do
    local round = quiet_round(player_count)
    for _ = 1, 200 do round:arrive(Hunter, 8.5, 4.5) end
    equal(#round.monsters, 200, "Monsters")
    equal(round:carrier_count(), 2, "Carriers")
    for i, monster in ipairs(round.monsters) do
      if monster.has_shard then table.remove(round.monsters, i) break end
    end
    equal(round:carrier_count(), 1, "Carriers once one is gone")
    for _ = 1, 200 do round:arrive(Dasher, 8.5, 4.5) end
    equal(round:carrier_count(), 2, "Carriers after more arrivals")
  end
end

tests["only a Carrier leaves a shard, always, picked up by touch"] = function()
  local round = quiet_round()
  for _ = 1, 50 do round:kill(Hunter.new(8.5, 4.5)) end
  equal(#round.drops, 0, "without one")
  round:kill(as_carrier(Hunter.new(8.5, 4.5)))
  equal(#round.drops, 1, "from a Carrier")
  equal(round.drops[1].x .. "," .. round.drops[1].y, "9,5", "cell")
  run(round, 5)
  equal(#round.drops, 1, "drops left alone")
  stand(round, 9, 5)
  round:update(DT, intent())
  equal(#round.drops, 0, "drops after touching it")
  equal(round.players[1].bar:slot(), "piece", "lit")
end

tests["the shell of a Carrier takes its shots first"] = function()
  local round = quiet_round()
  local hunter = as_carrier(add_hunter(round, 9.5, 2.5))
  hunter.pulled = true
  for left = Tuning.carrier_shell - 1, 0, -1 do
    shoot_from(round, 1, 3, 1, 0)
    equal(hunter.shell, left, "shell left")
    equal(hunter.toughness, Tuning.hunter_toughness, "toughness")
  end
  equal(hunter.target_x .. "," .. hunter.target_y, "0.5,2.5", "it knows where you shoot from")
  for _ = 1, Tuning.hunter_toughness do shoot_from(round, 1, 3, 1, 0) end
  equal(hunter.dead, true, "destroyed")
  equal(#round.drops, 1, "Shards")
end

tests["a Crush destroys a Carrier at once"] = function()
  local round = quiet_round()
  own(round, { { x = 16, y = 5 }, { x = 17, y = 5 }, { x = 18, y = 5 } })
  stand(round, 17, 5)
  as_carrier(add_dasher(round, 18, 5))
  equal(saw(round, 0.2, { move_x = 1 }, "crushed"), true, "crushed")
  equal(#round.monsters, 0, "Monsters")
end

tests["an Exploder that bursts takes its Shard with it"] = function()
  local round = quiet_round()
  local exploder = as_carrier(Exploder.new(9.5, 4.5))
  table.insert(round.monsters, exploder)
  round:collapse_patch({ { x = 10, y = 5 } }, exploder)
  equal(#round.monsters .. "," .. #round.drops, "0,0", "Monsters and Shards")
end

local function hidden_cells(board)
  local cells = {}
  for y = 1, board.rows do
    for x = 1, board.cols do
      if board.shards[board:index(x, y)] then table.insert(cells, { x = x, y = y }) end
    end
  end
  return cells
end

tests["four shards start hidden, all near your corner"] = function()
  for _ = 1, 50 do
    local cells = hidden_cells(Board.new({ { x = 1, y = 1 } }))
    equal(#cells, 4, "shards")
    for _, cell in ipairs(cells) do equal(cell.x + cell.y - 2 <= 3, true, "within three steps") end
  end
end

tests["every six cells captured hide a new shard, away from you"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 4)
  run(round, 1.7, { capture = true })
  equal(#hidden_cells(round.board), 0, "shards after four cells")
  stand(round, 8, 5, 2)
  run(round, 1.7, { capture = true })
  local cells = hidden_cells(round.board)
  equal(#cells, 1, "shards after six cells")
  equal(util.vec_dist({ x = cells[1].x - 0.5, y = cells[1].y - 0.5 }, { x = 8, y = 4.5 }) >= 4, true, "far")
  run(round, 60)
  equal(#hidden_cells(round.board), 1, "shards after a minute of waiting")
end

-- Player 1 captures two Cells next to each other.
local function capture_two(round, x, y)
  stand(round, x, y, 2)
  run(round, 1.7, { capture = true })
end

tests["no new shard comes while four are hidden, six for two, and none of those is made up for"] = function()
  for count, most in ipairs({ 4, 6 }) do
    local round = quiet_round(count)
    local board = round.board
    for x = 1, most do board.shards[board:index(x + 2, 1)] = true end
    for i = 0, 5 do capture_two(round, 5 + i % 3 * 3, 5 + i // 3 * 2) end
    equal(#hidden_cells(board), most, "hidden while it is full")
    own(round, { { x = 3, y = 1 } })
    run(round, 1)
    equal(#hidden_cells(board), most - 1, "hidden right after one is found")
    for i = 0, 2 do capture_two(round, 5 + i * 3, 9) end
    equal(#hidden_cells(board), most, "hidden after six more Cells")
  end
end

tests["a new shard only hides in a cell that is free, near if need be"] = function()
  local board = quiet_round().board
  for i = 0, 177 do board:claim(i % 18 + 1, i // 18 + 1) end
  for _ = 1, 3 do board:hide_shard({ { x = 17, y = 9.5 } }) end
  equal(#hidden_cells(board), 2, "shards in the last two cells")
end

tests["all cells that hide a shard glint in a wave, from the top left to the bottom right, and only those"] = function()
  local round = quiet_round()
  local board = round.board
  local hiding = { { x = 3, y = 1 }, { x = 1, y = 7 }, { x = 9, y = 9 }, { x = 18, y = 10 } }
  for _, cell in ipairs(hiding) do board.shards[board:index(cell.x, cell.y)] = true end
  local order, first, last, showing = {}, nil, nil, {}
  for i = 1, util.round(10 / DT) do
    round:update(DT, intent())
    local now = {}
    for _, glint in ipairs(round.glints.cells) do
      local name = glint.x .. "," .. glint.y
      now[name] = true
      if not showing[name] then
        table.insert(order, name)
        first, last = first or i * DT, #order <= #hiding and i * DT or last
      end
    end
    showing = now
  end
  local wave = "3,1 1,7 9,9 18,10"
  equal(table.concat(order, " "), wave .. " " .. wave, "what glinted in 10 seconds")
  equal(first >= 2 and last - first <= 1.5, true, ("one wave, from %.1f to %.1f seconds"):format(first, last))
  board.shards = {}
  for _ = 1, 600 do round:update(DT, intent()) end
  equal(#round.glints.cells, 0, "glints with no shard left")
end

-- Lets time pass until a Cell glints, which has to come soon.
local function wait_for_glint(round)
  for _ = 1, util.round(6 / DT) do
    round:update(DT, intent())
    if #round.glints.cells > 0 then return end
  end
  error("no glint in 6 s", 2)
end

tests["each player's own captured Cells are counted, Board by Board"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  equal(first.captured .. "," .. second.captured, "0,0", "at the start, with a Cell of Ground each")
  stand(round, 5, 5, Forms.SQUARE)
  own(round, { { x = 5, y = 5 } })
  second:place(12, 5)
  run(round, 5, { capture = true }, { capture = true })
  equal(first.captured .. "," .. second.captured, "8,1", "a Square with a Cell that was yours, and a Dot")
  first:place(6, 9)
  run(round, 5, { capture = true }, { capture = true })
  equal(first.captured .. "," .. second.captured, "9,1", "one more for the first")
  round = Round.after(Boards[1], round)
  equal(round.players[1].captured, 0, "on the next Board")
end

tests["a shard is known once it has glinted, until another hides there"] = function()
  local round = quiet_round()
  local board = round.board
  board.shards[board:index(3, 1)] = true
  equal(board:has_glinted(3, 1), false, "before its glint")
  wait_for_glint(round)
  equal(board:has_glinted(3, 1), true, "at its glint")
  equal(board:has_glinted(4, 1), false, "a Cell without a shard")
  run(round, 1)
  equal(board:has_glinted(3, 1), true, "after its glint")
  own(round, { { x = 3, y = 1 } })
  equal(board:has_glinted(3, 1), false, "once you have it")
  for i = 0, 179 do board:claim(i % 18 + 1, i // 18 + 1) end
  board:erase({ { x = 3, y = 1 } })
  board:hide_shard({})
  equal(board:shows_shard(3, 1), true, "another one hides there")
  equal(board:has_glinted(3, 1), false, "the new one, before its glint")
  wait_for_glint(round)
  equal(board:has_glinted(3, 1), true, "the new one, at its glint")
end

tests["every capture announces itself once, with your size"] = function()
  local round = quiet_round()
  local sizes = {}
  local function hold(x, size)
    stand(round, x, 5, size)
    for _ = 1, 150 do
      round:update(DT, intent({ capture = true }))
      for _, event in ipairs(round.events) do
        if event.name == "charging" then table.insert(sizes, event.detail) end
      end
    end
  end
  hold(5, 1)
  hold(7, 1)
  hold(10, 2)
  equal(table.concat(sizes, ","), "1,1,2", "sizes announced")
end

tests["Monsters arrive far away, after a warning"] = function()
  local round = Round.new()
  equal(saw(round, 3.1, {}, "warning"), true, "warning")
  equal(#round.monsters, 0, "Monsters during the warning")
  local warning = round.warnings[1]
  local px, py = round.players[1]:centre()
  equal(util.vec_dist(warning, { x = px, y = py }) >= 6, true, "at least 6 cells away")
end

tests["each Monster you destroy buys a respite before the next warning"] = function()
  local round = Round.new()
  for i = 0, 99 do round.board:claim(i % 18 + 1, i // 18 + 1) end
  run(round, 30)
  equal(#round.monsters, 7, "Monsters at the start")
  for _ = 1, 2 do -- the second one starts the respite over
    round:kill(round.monsters[1])
    equal(saw(round, Tuning.respite - 0.1, {}, "warning"), false, "warning during the respite")
  end
  equal(saw(round, 0.2, {}, "warning"), true, "warning after it")
end

tests["Monsters never arrive on your ground"] = function()
  local round = quiet_round()
  for i = 0, 99 do round.board:claim(i % 18 + 1, i // 18 + 1) end
  for _ = 1, 500 do round:warn_of_monster(Dasher) end
  equal(#round.warnings, 500, "warnings")
  for _, warning in ipairs(round.warnings) do equal(round:is_ground_at(warning.x, warning.y), false, "on ground") end
  for i = 100, 179 do round.board:claim(i % 18 + 1, i // 18 + 1) end
  round:update_spawns(DT)
  equal(#round.warnings, 0, "warnings once their cells are captured")
  round:warn_of_monster(Dasher)
  equal(#round.warnings, 0, "warnings with no free cell left")
end

tests["more Monsters come as your share grows, Dashers first"] = function()
  for _, case in ipairs({ { 0, 2, 0 }, { 40, 2, 1 }, { 60, 3, 1 }, { 80, 3, 2 }, { 100, 4, 3 } }) do
    local round = Round.new()
    for i = 0, case[1] - 1 do round.board:claim(i % 18 + 1, i // 18 + 1) end
    run(round, 30)
    equal(count_monsters(round), case[2] .. "," .. case[3], "Dashers and Hunters at " .. case[1] .. " cells")
  end
end

tests["destroyed Monsters are replaced sooner as your share grows"] = function()
  local function first_arrival(cells)
    local round = Round.new()
    for i = 0, cells - 1 do round.board:claim(i % 18 + 1, i // 18 + 1) end
    run(round, 30)
    round.monsters = {}
    local before = round.stats.time
    while #round.monsters < 2 do run(round, DT) end
    return round.stats.time - before
  end
  if first_arrival(100) > 4.1 then error("two Monsters took too long near the Goal") end
  if first_arrival(0) < 4 then error("two Monsters came too soon at the start") end
end

local function run_until(round, dasher, mood, seconds, changes)
  for _ = 1, util.round(seconds / DT) do
    round:update(DT, intent(changes), intent())
    if dasher.mood == mood then return end
  end
  error("never " .. mood .. ", still " .. dasher.mood, 2)
end

tests["a Dasher wanders from cell to cell and ignores a hidden body"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  own(round, { { x = 5, y = 5 } })
  local dasher, visited, seen = add_dasher(round, 9, 5), 0, {}
  for _ = 1, 600 do
    round:update(DT, intent())
    equal(dasher.x % 1 == 0.5 or dasher.y % 1 == 0.5, true, "on a row or a column")
    if dasher.mood ~= "roaming" and dasher.mood ~= "resting" then error("alerted by a hidden body") end
    local key = dasher.goal_x .. "," .. dasher.goal_y
    if not seen[key] then seen[key], visited = true, visited + 1 end
  end
  if visited < 4 then error("it only visited " .. visited .. " cells") end
end

tests["a Dasher that hears a Capture lines up, warns, and hits you if you stay"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 2)
  local dasher = add_dasher(round, 8, 7)
  run_until(round, dasher, "aiming", 2, { capture = true })
  equal(dasher.x == 5.5 or dasher.y == 4.5, true, "in line with the body")
  equal(round.stats.hits, 0, "hits during the warning")
  run(round, 1.2)
  equal(round.stats.hits, 1, "hits")
  equal(dasher.mood, "resting", "mood")
end

tests["a Dasher sees you in front of it and in range, not beside, behind or further"] = function()
  local cases = {
    { x = 10, y = 5, mood = "lining_up", what = "5 cells ahead" },
    { x = 8, y = 7, mood = "roaming", what = "behind", facing = -1 },
    { x = 9, y = 6, mood = "lining_up", what = "a little to the side" },
    { x = 5, y = 8, mood = "roaming", what = "right beside" },
    { x = 11, y = 5, mood = "roaming", what = "6 cells ahead" },
    { x = 8, y = 5, mood = "roaming", what = "ahead but hidden", hidden = true },
  }
  for _, case in ipairs(cases) do
    local round = quiet_round()
    stand(round, case.x, case.y)
    if case.hidden then own(round, { { x = case.x, y = case.y } }) end
    local dasher = add_dasher(round, 5, 5)
    dasher.dx = case.facing or 1
    round:update(DT, intent())
    equal(dasher.mood, case.mood, case.what)
  end
end

tests["a Dasher keeps its line when you step aside, right to the wall"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  local dasher = add_dasher(round, 9, 5)
  run_until(round, dasher, "aiming", 1, { capture = true })
  run(round, 0.3)
  run(round, 0.1, { move_y = 1 }) -- half the warning gone, and still in time
  run_until(round, dasher, "resting", 2)
  equal(dasher.x .. "," .. dasher.y, "0.5,4.5", "where it stops")
  equal(round.stats.hits, 0, "hits")
end

tests["a Dasher bounces off a safe body and settles on a free cell"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  own(round, { { x = 5, y = 5 } })
  local dasher = add_dasher(round, 9, 5)
  dasher.target_x, dasher.target_y = 4.5, 4.5
  dasher.mood = "lining_up"
  run_until(round, dasher, "resting", 2)
  run(round, 1)
  equal(round.stats.hits, 0, "hits")
  equal(dasher.x % 1 .. "," .. dasher.y % 1, "0.5,0.5", "middle of a cell")
end

tests["Dashers in each other's way still get to dash"] = function()
  local round = quiet_round()
  stand(round, 14, 5)
  round.hurt_player = function() end -- being hit would end the Capture
  local dashers = { add_dasher(round, 18, 7), add_dasher(round, 18, 8), add_dasher(round, 17, 7) }
  dashers[1].x = dashers[1].x - 0.1 -- not quite on one another
  dashers[3].goal_x = dashers[1].goal_x -- all three crowd one corner
  local waited = { 0, 0, 0 }
  for _ = 1, util.round(30 / DT) do
    round.board.owned, round.board.progress = {}, {} -- so that the Capture never ends
    round:update(DT, intent({ capture = true }))
    for i, dasher in ipairs(dashers) do
      waited[i] = dasher.mood == "lining_up" and waited[i] + DT or 0
      if waited[i] > 4 then error("Dasher " .. i .. " is stuck at " .. dasher.x .. "," .. dasher.y) end
    end
  end
end

tests["two Dashers in one line stop on different cells"] = function()
  local round = quiet_round()
  stand(round, 1, 1)
  local first, second = add_dasher(round, 9, 5), add_dasher(round, 11, 5)
  for _, dasher in ipairs({ first, second }) do
    dasher.target_x, dasher.target_y = 16.5, 4.5
    dasher.mood = "lining_up"
  end
  run_until(round, first, "resting", 3)
  run_until(round, second, "resting", 3)
  equal(math.abs(first.goal_x - second.goal_x), 1, "cells between them")
end

tests["a Dasher never ends up inside the body, whatever you do"] = function()
  local moves = { { move_x = 1 }, { move_y = 1 }, { move_x = -1 }, { move_y = -1 }, { turn = 1 }, { capture = true } }
  for size = Forms.DOT, Forms.SQUARE do
    local round = quiet_round()
    stand(round, 9, 6, size)
    round.players[1].invulnerable = math.huge
    for i = 1, 4 do add_dasher(round, 2 + i * 3, 10) end
    for _ = 1, 150 do run_apart(round, 0.3, moves[math.random(#moves)]) end
  end
end

tests["a Hunter's spikes grow while it is angry and go back in"] = function()
  local hunter = Hunter.new(5, 5)
  local outlines = {}
  local function outline_after(seconds, mood)
    hunter.mood = mood
    for _ = 1, util.round(seconds / DT) do outlines = Outlines.update(outlines, { hunter }, DT) end
    return outlines[hunter]
  end
  local smooth = outline_after(DT, "roaming")
  local growing = outline_after(0.05, "angry")
  local spiked = outline_after(0.5, "angry")
  if not (smooth[1][1] < growing[1][1] and growing[1][1] < spiked[1][1]) then
    error("the spikes didn't grow little by little")
  end
  equal(outline_after(0.2, "curious"), smooth, "the outline once it has lost you")
  equal(next(Outlines.update(outlines, {}, DT)), nil, "the outline of a Hunter that is gone")
end

tests["every mood of a Monster has an outline"] = function()
  local moods = {
    [Hunter.new(5, 5)] = { "roaming", "curious", "angry" },
    [Dasher.new(5, 5)] = { "roaming", "lining_up", "aiming", "dashing", "resting" },
  }
  for monster, names in pairs(moods) do
    local outlines = {}
    for _, name in ipairs(names) do
      monster.mood = name
      outlines = Outlines.update(outlines, { monster }, DT)
    end
  end
end

tests["the Door hides at 60%, and play goes on"] = function()
  local round = quiet_round()
  for i = 0, 105 do round.board:claim(i % 18 + 1, i // 18 + 1) end
  stand(round, 10, 10)
  equal(round.board.owned_count, 106, "cells")
  run(round, 1.7, { capture = true })
  equal(round.board.door, nil, "Door at 107 cells")
  stand(round, 12, 10)
  run(round, 1.7, { capture = true })
  equal(round.board.door ~= nil, true, "Door at 108 cells")
  equal(round.outcome, nil, "outcome at 108 cells")
end

-- Claims the first `count` cells of the floor, row by row.
local function own_first(round, count)
  for y = 1, round.board.rows do
    for x = 1, round.board.cols do
      if round.board.owned_count >= count then return end
      round.board:claim(x, y)
    end
  end
end

-- Find the Door that is hidden, and leave through it.
local function leave(round)
  local door = round.board.door
  round.board:claim(door.x, door.y)
  stand(round, door.x, door.y)
  run(round, 0.1)
  run(round, 1.1, { capture = true })
end

-- Clear the Round a Run is on.
local function clear(run_)
  own_first(run_.round, 120)
  run_.round:update(DT, intent())
  leave(run_.round)
end

-- Stomp on your ground until the Boss is destroyed, and leave.
local function beat_boss(round)
  round.board.armor = 0
  while not round.calm do
    own(round, round.boss:cells())
    round:stomp()
  end
  leave(round)
end

-- Lose the Round a Run is on, one Life after the other.
local function lose(run_)
  local round = run_.round
  round.spawn_wait = math.huge
  while not round.outcome do
    stand(round, 18, 10)
    round.players[1].invulnerable = 0
    round.monsters = {}
    add_hunter(round, 17.5, 9.5)
    round:update(DT, intent())
  end
end

tests["clearing a Board leads to the next, and clearing the last ends the Run"] = function()
  local game = Run.new(1, { Boards })
  equal(game:outcome(), nil, "outcome at the start")
  for place = 1, #Boards do
    equal(game.round.board.pressure, Boards[place].pressure, "pressure of Board " .. place)
    if game.round.boss then beat_boss(game.round) else clear(game) end
    equal(game:outcome(), place < #Boards and "board_cleared" or "run_cleared", "outcome of Board " .. place)
    if place < #Boards then game:advance() end
  end
end

tests["a Run can be made of other Boards"] = function()
  local game = Run.new(1, { { Boards[2] } })
  equal(game.round.board.pressure, Boards[2].pressure, "pressure")
  clear(game)
  equal(game:outcome(), "run_cleared", "outcome")
end

tests["a World's end isn't the Run's end while another World follows"] = function()
  local game = Run.new(1, { { Boards[1] }, { Boards[2], Boards[1] } })
  equal(game.world, 1, "World at the start")
  for _, case in ipairs({ { 1, "world_cleared" }, { 2, "board_cleared" }, { 2, "run_cleared" } }) do
    equal(game.world, case[1], "World")
    clear(game)
    equal(game:outcome(), case[2], "outcome in World " .. case[1])
    if case[2] ~= "run_cleared" then game:advance() end
  end
end

tests["beating the Stomper leads to World 2, with your Lives, your Score and one Power's Ranks"] = function()
  local game = Run.new(1)
  for _ = 1, 2 do
    clear(game)
    game:advance()
  end
  beat_boss(game.round)
  equal(game:outcome(), "world_cleared", "outcome")
  local player, score = game.round.players[1], game:score()
  equal(score > 0, true, "Points for the Stomper")
  game.round.lives, player.ranks = 2, { speed = 3, capture = 2, laser = 0 }
  game:advance("speed")
  equal(game.round.board.pressure, World2[1].pressure, "pressure")
  equal(game.round.collapse ~= nil, true, "a floor that Collapses")
  equal(game:outcome(), nil, "outcome on the new Board")
  player = game.round.players[1]
  equal(game.round.lives, 2, "Lives")
  equal(game:score(), score, "Score")
  equal(player:rank("speed") .. player:rank("capture") .. player:rank("laser"), "320", "Ranks")
end

tests["beating the Gatekeeper leads to World 3, with your Lives, your Score and one Power's Ranks"] = function()
  local game = Run.new()
  game.world, game.place, game.round = 2, #World2, Round.new(World2[#World2])
  game.round.players[1].boards_cleared = #Boards + #World2 - 1
  local round = game.round
  round:destroy_boss()
  round:hide_door_under({ { x = 2, y = 2 } })
  leave(round)
  equal(game:outcome(), "world_cleared", "outcome")
  local player = round.players[1]
  round.points = 1230
  round.lives, player.ranks = 2, { speed = 1, capture = 3, laser = 2 }
  game:advance("capture")
  round, player = game.round, game.round.players[1]
  equal(game.world .. "-" .. game.place, "3-1", "World and Board")
  equal(player.x .. "," .. player.y, "1,4", "the Cell you start on")
  equal(round.lives, 2, "Lives")
  equal(game:score(), 1230, "Score")
  equal(player:rank("speed") .. player:rank("capture") .. player:rank("laser"), "132", "Ranks")
  equal(game:outcome(), nil, "outcome on the new Board")
end

tests["a Run plays every Board of the three Worlds, and ends after the last"] = function()
  local game = Run.new()
  local expected = {
    { "1-1", "board_cleared" }, { "1-2", "board_cleared" }, { "1-3", "world_cleared" },
    { "2-1", "board_cleared" }, { "2-2", "board_cleared" }, { "2-3", "world_cleared" },
    { "3-1", "board_cleared" }, { "3-2", "board_cleared" }, { "3-3", "run_cleared" },
  }
  for i, case in ipairs(expected) do
    equal(game.world .. "-" .. game.place, case[1], "World and Board")
    game.round.outcome = "cleared"
    equal(game:outcome(), case[2], "outcome of " .. case[1])
    if i < #expected then game:advance() end
  end
end

tests["losing the last Life ends the Run on any Board"] = function()
  local game = Run.new(1)
  lose(game)
  equal(game:outcome(), "lost", "outcome on board 1")
  game = Run.new(1)
  clear(game)
  game:advance()
  lose(game)
  equal(game:outcome(), "lost", "outcome on board 2")
end

tests["one Power's Ranks and your Lives come to the next Board, and little else does"] = function()
  local game = Run.new(1)
  local player = game.round.players[1]
  clear(game)
  stand(game.round, 9, 9, 4)
  player.rotation, player.shields, game.round.lives = 3, 2, 2
  player.ranks = { speed = 1, capture = 2, laser = 3 }
  player.bar:advance()
  player.bar:advance()
  player.exposed, player.invulnerable, player.reload, player.capturing = 1, 1, 1, true
  player:start_step(game.round.board, 1, 0)
  player.queued = { x = 0, y = 1 }
  add_hunter(game.round, 15, 9)
  table.insert(game.round.drops, { x = 3, y = 3 })
  game:advance("laser")

  local round = game.round
  player = round.players[1]
  equal(player.size .. "," .. player.rotation, "1,0", "size and rotation")
  equal(player.shields, 0, "shields")
  equal(round.lives, 2, "lives")
  equal(player:rank("speed") .. player:rank("capture") .. player:rank("laser"), "113", "ranks")
  equal(player.bar:slot(), nil, "lit slot")
  equal(#round.monsters + #round.shots + #round.drops + #round.warnings, 0, "things on the floor")
  equal(next(round.board.progress), nil, "capture progress")
  equal(player.exposed + player.invulnerable + player.reload, 0, "times left to run")
  equal(player.capturing, false, "capturing")
  local x, y = player.x, player.y
  round.spawn_wait = math.huge
  run(round, 1)
  equal(player.x .. "," .. player.y, x .. "," .. y, "cell a second later")
end

local function ranks_of(player)
  return player:rank("speed") .. player:rank("capture") .. player:rank("laser")
end

local function lose_a_life(round)
  round.players[1].size, round.players[1].shields, round.players[1].invulnerable = Forms.DOT, 0, 0
  round:hurt_player(round.players[1])
end

tests["a lost Life takes no Secured Rank: none on 1-1, one after it, two from then on"] = function()
  local game, seen = Run.new(), {}
  for place = 1, 9 do
    local player = game.round.players[1]
    game.round.lives, player.ranks = 9, { speed = 3, capture = 1, laser = 0 }
    for _ = 1, 4 do lose_a_life(game.round) end
    table.insert(seen, ranks_of(player))
    game.round.outcome = "cleared"
    if place < 9 then game:advance() end
  end
  equal(table.concat(seen, " "), "000 110 210 210 210 210 210 210 210", "Ranks after four Lives, by Board")
end

tests["the Powers you don't choose drop to Rank 1 after the first Board and to Rank 2 after the second"] = function()
  local game = Run.new()
  for _, expected in ipairs({ "131", "232" }) do
    game.round.players[1].ranks = { speed = 3, capture = 3, laser = 3 }
    if expected == "232" then game.round.players[1].ranks.speed = 2 end
    game.round.outcome = "cleared"
    game:advance("capture")
    equal(ranks_of(game.round.players[1]), expected, "Ranks")
  end
  equal(game.round.players[1]:has_choice(), true, "a choice with a Rank 3 left")
  game.round.players[1].ranks.capture = 2
  equal(game.round.players[1]:has_choice(), false, "a choice when all you have is Secured")
end

tests["you only hear of lost Ranks if you lost one"] = function()
  local game = Run.new()
  game.round.outcome = "cleared"
  game:advance()
  for rank, is_lost in pairs({ false, true }) do
    local round = game.round
    round.players[1].ranks, round.events = { speed = rank, capture = 0, laser = 0 }, {}
    lose_a_life(round)
    local heard = false
    for _, event in ipairs(round.events) do heard = heard or event.name == "lost_ranks" end
    equal(heard, is_lost, "at Rank " .. rank)
  end
end

tests["what took your last Life can be told, whatever it was"] = function()
  for kind, text in pairs({ hunter = "A hunter got you", dasher = "A dasher got you", exploder = "An exploder got you", larva = "A larva got you" }) do
    local round = Round.new(kind == "exploder" and World2[2] or World3[2])
    round.spawn_wait = math.huge
    stand(round, 3, 8)
    local monster = ({ hunter = Hunter, dasher = Dasher, exploder = Exploder, larva = Larva })[kind].new(2.5, 7.5)
    table.insert(round.monsters, monster)
    round:update(DT, intent())
    equal(round.lives, Tuning.lives[1] - 1, "Lives after a " .. kind)
    equal(Feedback.cause_of(round), text, "the cause")
  end
  for place, causes in pairs({
    { "stomp", "touch", "shockwave", "ghost" }, { "gate", "gate_pit", "touch", "ghost" }, { "shoved", "crushed", "ghost" },
  }) do
    local round = Round.new(({ Boards, World2, World3 })[place][3])
    for _, killer in ipairs(causes) do
      round:hurt_player(round.players[1], killer)
      local text = Feedback.cause_of(round)
      equal(text ~= nil and #text <= 31, true, "a text that fits the card for " .. killer)
    end
  end
  local round = Round.new(World2[3])
  round:hurt_player(round.players[1], "touch")
  equal(Feedback.cause_of(round), "You touched the gatekeeper", "the Gatekeeper's touch")
  round = Round.new(World2[1])
  lose_a_life(round)
  round:hurt_player(round.players[1], nil, "fall")
  equal(Feedback.cause_of(round), "You fell with the floor", "a Collapse")
end

tests["there is a Power to choose only if one is above Rank 1, and a Power you never bought stays at none"] = function()
  local player = quiet_round().players[1]
  player.ranks = { speed = 1, capture = 0, laser = 1 }
  equal(player:has_choice(), false, "a choice at Rank 1")
  player.ranks.speed = 2
  equal(player:has_choice(), true, "a choice at Rank 2")
  player:keep("capture")
  equal(player:rank("speed") .. player:rank("capture") .. player:rank("laser"), "101", "ranks")
end

tests["the card starts on your best Power, goes round, and waits a moment"] = function()
  local card = Keep.new({ ranks = { speed = 1, capture = 2, laser = 3 }, next_secured_rank = function() return 1 end })
  equal(card:power(), "laser", "at first")
  card:move(1)
  equal(card:power(), "speed", "after the last one")
  card:move(-1)
  card:move(-1)
  equal(card:power(), "capture", "two back")
  equal(card:update(0.2), false, "ready at once")
  equal(card:update(0.2), true, "ready after a moment")
end

tests["a new Run starts with nothing bought"] = function()
  local game = Run.new(1)
  game.round.players[1].ranks.speed = 3
  lose(game)
  local round = Run.new(1).round
  local player = round.players[1]
  equal(player.size .. "," .. round.lives .. "," .. player:rank("speed"), "1,3,0", "size, lives and speed")
end

tests["whatever your Form, you start the next Board as a Dot, hidden on its first Cell"] = function()
  for size = Forms.DOT, Forms.SQUARE do
    local first = quiet_round()
    stand(first, 9, 5, size)
    first.players[1].shields = 1
    local round = Round.after(Boards[2], first)
    local what = "after a " .. Forms.name(size)
    local player = round.players[1]
    equal(player.size .. "," .. player.x .. "," .. player.y, "1,1,1", what .. ", size and cell")
    equal(round.players[1].shields, 0, what .. ", shields")
    equal(round.players[1]:is_hidden(round.board), true, what .. ", hidden")
    equal(#hidden_cells(round.board), 4, what .. ", shards")
  end
end

tests["a Life lost on board 2 costs no ground and puts you back at its start"] = function()
  local round = Round.after(Boards[2], quiet_round())
  round.spawn_wait = math.huge
  own(round, { { x = 9, y = 9 } })
  stand(round, 5, 5)
  add_hunter(round, 4.5, 4.5)
  round:update(DT, intent())
  equal(round.lives, 2, "lives")
  equal(round.players[1].size .. "," .. round.players[1].x .. "," .. round.players[1].y, "1,1,1", "size and cell")
  equal(round.board.owned_count, 2, "cells owned")
end

tests["board 2 starts harder than board 1 and peaks higher"] = function()
  for _, case in ipairs({ { 0, 3, 1 }, { 40, 4, 2 }, { 80, 5, 4 } }) do
    local round = Round.new(Boards[2])
    own_first(round, case[1])
    run(round, 40)
    equal(count_monsters(round), case[2] .. "," .. case[3], "Dashers and Hunters at " .. case[1] .. " cells")
  end
end

-- A quiet round on a board with Pits. Its top left pit covers columns 5 and 6 of rows 3 and 4.
local function pit_round()
  local round = Round.new(PIT_BOARD)
  round.spawn_wait = math.huge
  round.board.shards = {}
  return round
end

local function cell_of(player) return player.x .. "," .. player.y end

tests["a step is refused only if it takes the pivot over a pit"] = function()
  local round = pit_round()
  stand(round, 4, 3, 2) -- a Line whose second cell leans over the pit
  run(round, 0.5, { move_x = 1 })
  equal(cell_of(round.players[1]), "4,3", "cell after pushing on")
  run(round, 0.1, { move_y = 1 })
  equal(cell_of(round.players[1]), "4,4", "cell after a step along the rim")
  stand(round, 3, 3, 2)
  run(round, 0.1, { move_x = 1 })
  equal(cell_of(round.players[1]), "4,3", "cell after a step that leans")
  stand(round, 4, 3)
  run(round, 0.1, { move_x = 1, move_y = 1 })
  equal(cell_of(round.players[1]), "4,4", "cell of a Dot held diagonally into the pit")
end

tests["a pit never refuses a Turn and never moves you when you grow"] = function()
  for y = 2, 5 do
    for x = 4, 7 do
      local round = pit_round()
      if round.board:has_floor(x, y) then
        for size = 2, 4 do
          stand(round, x, y, size)
          for _ = 1, 4 do equal(round.players[1]:turn(round.board, 1), true, "Turn at " .. x .. "," .. y) end
        end
        for rotation = 0, 3 do
          stand(round, x, y)
          round.players[1].rotation = rotation
          for lit = 2, Forms.SQUARE do
            round.players[1].bar:advance()
            round:update(DT, intent({ buy = true }))
            equal(round.players[1].size, lit, "size")
            local place = cell_of(round.players[1]) .. "," .. round.players[1].rotation
            equal(place, x .. "," .. y .. "," .. rotation, "place")
          end
        end
      end
    end
  end
end

tests["a Capture while leaning takes the Cells that exist, at full Noise, then stops"] = function()
  local round = pit_round()
  stand(round, 4, 3, Forms.SQUARE)
  run(round, 0.1, { capture = true })
  equal(round.players[1]:noise(), 8, "noise")
  run(round, 2.5, { capture = true })
  equal(round.board.owned_count, 8, "cells owned")
  equal(round.board:owns(4, 3) and round.board:owns(4, 4), true, "the cells beside the pit")
  equal(round.players[1].capturing, false, "capturing with nothing left to take")
end

tests["leaning over a pit you are neither Safe nor Hidden, and can be hit there"] = function()
  local round = pit_round()
  own(round, { { x = 4, y = 3 } })
  stand(round, 4, 3, 2)
  equal(round.players[1]:is_safe(round.board), false, "safe")
  equal(round.players[1]:is_hidden(round.board), false, "hidden")
  add_hunter(round, 5, 2.5) -- over the pit
  round:update(DT, intent())
  equal(round.stats.hits, 1, "hits")
end

tests["the Door of board 2 hides at 99 of its 164 Cells"] = function()
  local round = pit_round()
  equal(round.board.floor_count, 164, "cells")
  own_first(round, 98)
  round:update(DT, intent())
  equal(round.board.door, nil, "Door at 98 cells")
  own_first(round, 99)
  round:update(DT, intent())
  equal(round.board.door ~= nil, true, "Door at 99 cells")
  equal(round.outcome, nil, "outcome at 99 cells")
end

tests["no Shard hides in a pit, and no Monster arrives over one"] = function()
  local round = pit_round()
  for _ = 1, 163 do round.board:hide_shard({ { x = 0.5, y = 0.5 } }) end
  local cells = hidden_cells(round.board)
  equal(#cells, 163, "a shard in every cell but yours")
  for _, cell in ipairs(cells) do equal(round.board:has_floor(cell.x, cell.y), true, "floor under a shard") end
  for _ = 1, 500 do round:warn_of_monster(Hunter) end
  for _, warning in ipairs(round.warnings) do
    equal(round:is_floor_at(warning.x, warning.y), true, "floor under an arrival")
  end
end

tests["shots, sight and Noise cross a pit"] = function()
  local round = pit_round()
  stand(round, 4, 3)
  round.players[1].ranks.laser = 1
  add_hunter(round, 7.4, 2.5)
  equal(saw(round, 0.5, { aim_x = 1 }, "struck"), true, "struck across the pit")
  round = pit_round()
  stand(round, 4, 3)
  local hunter = add_hunter(round, 7.4, 2.5)
  round:update(DT, intent())
  equal(hunter.mood, "angry", "Hunter in sight across the pit")
  round = pit_round()
  stand(round, 4, 3, 2)
  hunter = add_hunter(round, 8.6, 2.5)
  run(round, 0.1, { capture = true })
  equal(hunter.mood, "curious", "Hunter in earshot across the pit")
end

tests["a Hunter flies straight over a pit"] = function()
  local round = pit_round()
  stand(round, 18, 10)
  local hunter, was_over = add_hunter(round, 7.5, 2.5), false
  hunter.target_x = 2.5
  for _ = 1, 180 do
    round:update(DT, intent())
    equal(hunter.y, 2.5, "row")
    was_over = was_over or not round:is_floor_at(hunter.x, hunter.y)
  end
  equal(was_over, true, "over the pit")
  if hunter.x > 4 then error("it didn't get across: " .. hunter.x) end
end

-- A Dasher about to line up with the middle of the cell (x, y).
local function add_dasher_after(round, from_x, from_y, x, y)
  local dasher = add_dasher(round, from_x, from_y)
  dasher.target_x, dasher.target_y = x - 0.5, y - 0.5
  dasher.mood = "lining_up"
  return dasher
end

tests["a dash stops at the rim of a pit, where its line ends, and the Dasher rests"] = function()
  local cases = {
    { from = { 9, 3 }, to = { 2, 3 }, rim = "6.5,2.5" },
    { from = { 1, 4 }, to = { 9, 4 }, rim = "3.5,3.5" },
    { from = { 5, 6 }, to = { 5, 1 }, rim = "4.5,4.5" },
    { from = { 6, 1 }, to = { 6, 9 }, rim = "5.5,1.5" },
    { from = { 7, 3 }, to = { 2, 3 }, rim = "6.5,2.5" }, -- there already
  }
  for _, case in ipairs(cases) do
    local round = pit_round()
    stand(round, 18, 10)
    local dasher = add_dasher_after(round, case.from[1], case.from[2], case.to[1], case.to[2])
    run_until(round, dasher, "aiming", 1)
    local x, y = dasher:dash_end(round)
    equal(x .. "," .. y, case.rim, "end of the line")
    run_until(round, dasher, "resting", 2)
    equal(dasher.x .. "," .. dasher.y, case.rim, "where it stops")
  end
end

tests["a Dasher whose next step is a pit lines up the other way"] = function()
  local round = pit_round()
  stand(round, 18, 10)
  -- One row off, so it would go down first, into the pit.
  local dasher = add_dasher_after(round, 5, 2, 10, 3)
  run_until(round, dasher, "aiming", 3)
  equal(dasher.y, 2.5, "row")
  equal(dasher.x, 6.5, "column, just past the pit")
end

tests["a Dasher with pits both ways roams instead"] = function()
  local round = pit_round()
  stand(round, 18, 10)
  round.board.pits[round.board:index(4, 5)] = true -- (4, 4) now has a pit right of it and below
  local dasher = add_dasher_after(round, 4, 4, 9, 8)
  round:update(DT, intent())
  equal(dasher.mood, "roaming", "mood")
  run(round, 1)
  equal(round:is_floor_at(dasher.x, dasher.y), true, "on the floor")
end

-- One test for each Form. The engine stops a frame that takes too long.
for size = Forms.DOT, Forms.SQUARE do
  tests["a Dasher never stands over a pit, whatever you do, as " .. Forms.name(size)] = function()
    local moves = { { move_x = 1 }, { move_y = 1 }, { move_x = -1 }, { move_y = -1 }, { turn = 1 }, { capture = true } }
    local bounces = 0
    local round = pit_round()
    stand(round, 9, 5, size)
    round.players[1].invulnerable = math.huge
    local bounce = round.bounce
    round.bounce = function(...) bounces = bounces + 1 return bounce(...) end
    round.trap = function() end -- nothing is destroyed
    for i = 1, 5 do add_dasher(round, 1 + i * 3, 5) end
    for step = 1, 300 do
      if step % 20 == 0 then -- back beside a pit, where it matters
        round.players[1]:place(7, 4)
        round.players[1].size = size
      end
      if step % 10 == 0 then round.board.owned, round.board.owned_count = {}, 0 end
      local move = moves[math.random(#moves)]
      for _ = 1, 18 do
        round:update(DT, intent(move))
        for _, dasher in ipairs(round.monsters) do
          equal(round:is_floor_at(dasher.x, dasher.y), true, Forms.name(size) .. ": floor under a Dasher")
          equal(round:is_floor_at(dasher.goal_x, dasher.goal_y), true, Forms.name(size) .. ": floor where it is going")
        end
      end
    end
    if bounces < 10 then error("only " .. bounces .. " bounces") end
  end
end

tests["you Drop a Dasher from each side of a pit, but only on your Ground"] = function()
  local sides = {
    { from = { 3, 3 }, at = { 4, 3 }, x = 1, y = 0 },
    { from = { 8, 4 }, at = { 7, 4 }, x = -1, y = 0 },
    { from = { 5, 1 }, at = { 5, 2 }, x = 0, y = 1 },
    { from = { 6, 6 }, at = { 6, 5 }, x = 0, y = -1 },
  }
  for _, side in ipairs(sides) do
    for _, owned in ipairs({ true, false }) do
      local round = pit_round()
      stand(round, side.from[1], side.from[2])
      own(round, { { x = side.from[1], y = side.from[2] } })
      if owned then own(round, { { x = side.at[1], y = side.at[2] } }) end
      local dasher = add_dasher(round, side.at[1], side.at[2])
      dasher.toughness = 9
      local drop
      for _ = 1, 12 do
        round:update(DT, intent({ move_x = side.x, move_y = side.y }))
        for _, event in ipairs(round.events) do
          if event.name == "dropped" then drop = event end
        end
      end
      equal(drop ~= nil, owned, "dropped")
      equal(#round.monsters, owned and 0 or 1, "Monsters left")
      equal(round.stats.hits, owned and 0 or 1, "hits")
      if owned then
        equal(drop.x .. "," .. drop.y, (side.at[1] - 0.5) .. "," .. (side.at[2] - 0.5), "where it was")
        equal(drop.detail.dx .. "," .. drop.detail.dy, side.x .. "," .. side.y, "which way it was pushed")
        equal(round.spawn_wait >= Tuning.respite - 0.2, true, "respite")
      end
    end
  end
end

tests["a Drop needs a step of yours and a pit right behind"] = function()
  local round = pit_round()
  own(round, { { x = 3, y = 3 }, { x = 4, y = 3 } })
  stand(round, 4, 3)
  local dasher = add_dasher(round, 4, 3) -- it ran into you
  equal(saw(round, 0.1, {}, "dropped"), false, "dropped while you stand still")
  equal(dasher.dead, nil, "dead")
  round = pit_round()
  own(round, { { x = 2, y = 3 }, { x = 3, y = 3 } })
  stand(round, 2, 3)
  add_dasher(round, 3, 3) -- a cell short of the rim
  equal(saw(round, 0.15, { move_x = 1 }, "dropped"), false, "dropped a cell away from the pit")
end

tests["a Carrier that you Drop leaves its Shard on a Cell you can reach"] = function()
  local shards = 0
  for _ = 1, 20 do
    local round = pit_round()
    own(round, { { x = 3, y = 3 }, { x = 4, y = 3 } })
    stand(round, 3, 3)
    as_carrier(add_dasher(round, 4, 3))
    local before = round.players[1].bar.lit
    equal(saw(round, 0.2, { move_x = 1 }, "dropped"), true, "dropped")
    round:update(DT, intent())
    shards = shards + #round.drops + round.players[1].bar.lit - before
  end
  equal(shards, 20, "Shards")
end

tests["a Hunter can't be dropped: it bounces over the pit"] = function()
  local round = pit_round()
  own(round, { { x = 3, y = 3 }, { x = 4, y = 3 } })
  stand(round, 3, 3)
  local hunter = add_hunter(round, 3.5, 2.5)
  equal(saw(round, 0.3, { move_x = 1 }, "dropped"), false, "dropped")
  equal(#round.monsters, 1, "Monsters left")
  equal(round:is_floor_at(hunter.x, hunter.y), false, "floor under it")
end

tests["a Hunter shot over a pit leaves its Shard on the nearest Cell"] = function()
  local round = pit_round()
  stand(round, 4, 3)
  round.players[1].ranks.laser = 1
  round.players[1].invulnerable = math.huge
  add_hunter(round, 5.4, 2.5).toughness = 1
  equal(saw(round, 0.5, { aim_x = 1 }, "killed"), true, "killed over the pit")
  round:kill(as_carrier(Hunter.new(5.6, 3.8)))
  local drop = round.drops[#round.drops]
  equal(drop.x .. "," .. drop.y, "6,5", "cell of the shard")
end

-- Those of World 1, one with Pits, then those of Worlds 2 and 3.
local every_board = {}
for _, list in ipairs({ Boards, { PIT_BOARD }, World2, World3 }) do
  for _, definition in ipairs(list) do table.insert(every_board, definition) end
end

-- Every cell the body can cover from the start, by steps and Turns alone. The patch
-- `gone` is a Collapse that never comes back.
local function reach(definition, size, gone)
  local round = Round.new(definition)
  round.spawn_wait, round.boss = math.huge, nil
  if round.collapse then round.collapse.wait = math.huge end
  if gone then
    round.collapse:shake(gone)
    run(round, 3.1)
    round.collapse.left = math.huge
  end
  local player, board = round.players[1], round.board
  player.size, player.obstacle = size, nil -- no Boss in the way
  local start_x, start_y, rotation = Forms.fit(board, size, 0, player.x, player.y)
  local covered, seen, queue = {}, {}, { { start_x, start_y, rotation } }
  local moves = { { move_x = 1 }, { move_x = -1 }, { move_y = 1 }, { move_y = -1 }, { turn = 1 }, { turn = -1 } }
  while #queue > 0 do
    local state = table.remove(queue)
    local key = table.concat(state, ",")
    if not seen[key] then
      seen[key] = true
      for _, move in ipairs(moves) do
        player:place(state[1], state[2])
        player.size, player.rotation = size, state[3]
        for _, cell in ipairs(player:cells()) do
          if board:has_floor(cell.x, cell.y) then covered[board:index(cell.x, cell.y)] = true end
        end
        round:update(DT, intent(move))
        table.insert(queue, { player.x, player.y, player.rotation })
      end
    end
  end
  local count = 0
  for _ in pairs(covered) do count = count + 1 end
  return count, board.floor_count - (gone and gone.w * gone.h or 0)
end

tests["every Form can reach every Cell of every Board"] = function()
  for place, definition in ipairs(every_board) do
    for size = Forms.DOT, Forms.SQUARE do
      local reached, cells = reach(definition, size)
      equal(reached, cells, Forms.name(size) .. " on board " .. place)
    end
  end
end

-- A quiet round on the first Board of World 2, where no patch shakes unless you say so.
-- It is for one player if `player_count` is left out.
local function collapse_round(player_count)
  local round = Round.new(World2[1], player_count)
  round.spawn_wait = math.huge
  round.collapse.wait = math.huge
  round.board.shards = {}
  return round
end

local LEFT_PATCH = { x = 3, y = 4, w = 4, h = 3 } -- in the left hall: columns 3 to 6, rows 4 to 6
local SHAKES, GONE = 3, 8 -- seconds, from the ticket

local function patch_cells(patch)
  local cells = {}
  for y = patch.y, patch.y + patch.h - 1 do
    for x = patch.x, patch.x + patch.w - 1 do table.insert(cells, { x = x, y = y }) end
  end
  return cells
end

-- Let that patch fall, up to the moment after.
local function let_fall(round, patch)
  round.collapse:shake(patch)
  run(round, SHAKES + 0.1)
end

local function count_events(round, name)
  local count = 0
  for _, event in ipairs(round.events) do if event.name == name then count = count + 1 end end
  return count
end

tests["World 2 has two halls and two bridges: 164 Cells, and the Goal is 99"] = function()
  local round = collapse_round()
  equal(round.board.floor_count, 164, "Cells")
  own_first(round, 98)
  equal(round.board:is_goal_reached(), false, "Goal at 98")
  own_first(round, 99)
  equal(round.board:is_goal_reached(), true, "Goal at 99")
end

tests["collapse: a patch shakes for 3 s, is gone for 8 s, and comes back"] = function()
  local round = collapse_round()
  round.collapse:shake(LEFT_PATCH)
  run(round, SHAKES - 0.1)
  equal(round.board:has_floor(3, 4), true, "floor while it shakes")
  run(round, 0.2)
  for _, cell in ipairs(patch_cells(LEFT_PATCH)) do equal(round.board:has_floor(cell.x, cell.y), false, "floor once it fell") end
  equal(round.board:has_floor(2, 4), true, "floor beside it")
  run(round, GONE - 0.2)
  equal(round.board:has_floor(3, 4), false, "floor just before it is back")
  run(round, 0.2)
  equal(round.board:has_floor(3, 4), true, "floor once it is back")
end

tests["collapse: your Share and your Ground outlast it, but not your shelter"] = function()
  local round = collapse_round()
  own(round, patch_cells({ x = 2, y = 3, w = 5, h = 4 }))
  stand(round, 2, 4, 2) -- a Line that leans over the patch
  local share = round.board:share()
  equal(round.players[1]:is_safe(round.board), true, "Safe before")
  let_fall(round, LEFT_PATCH)
  equal(round.board:share(), share, "Share while it is gone")
  equal(cell_of(round.players[1]), "2,4", "you, leaning")
  equal(round.players[1]:is_safe(round.board), false, "Safe while it is gone")
  equal(round.players[1]:is_hidden(round.board), false, "Hidden while it is gone")
  equal(round.stats.hits, 0, "Hits")
  run(round, GONE)
  equal(round.board:share(), share, "Share afterwards")
  equal(round.players[1]:is_safe(round.board), true, "Safe afterwards")
end

tests["collapse: you can't step where it fell"] = function()
  local round = collapse_round()
  stand(round, 2, 4)
  let_fall(round, LEFT_PATCH)
  run(round, 1, { move_x = 1 })
  equal(cell_of(round.players[1]), "2,4", "you")
end

tests["collapse: a Pivot on it costs one Hit even on your Ground, then you are on the nearest floor"] = function()
  for _, case in ipairs({ { 5, 1, "lost_shield" }, { 5, 0, "lost_piece" }, { 1, 0, "lost_life" } }) do
    local size, shields, event = case[1], case[2], case[3]
    local round = collapse_round()
    own(round, patch_cells({ x = 1, y = 1, w = 7, h = 9 }))
    stand(round, 4, 4, size)
    round.players[1].shields = shields
    round.collapse:shake(LEFT_PATCH)
    equal(saw(round, SHAKES + 0.1, {}, event), true, event)
    run(round, 2)
    equal(round.stats.hits, 1, "Hits with " .. event)
    equal(cell_of(round.players[1]), event == "lost_life" and "1,1" or "4,3", "you after " .. event)
  end
end

tests["collapse: it moves you without a Hit while you are Invulnerable"] = function()
  local round = collapse_round()
  stand(round, 3, 5)
  round.players[1].invulnerable = 5
  let_fall(round, LEFT_PATCH)
  equal(round.stats.hits, 0, "Hits")
  equal(cell_of(round.players[1]), "2,5", "you")
end

tests["collapse: a Form bought beside the fallen patch never ends up over it"] = function()
  local round = collapse_round()
  stand(round, 4, 1, 4)
  let_fall(round, { x = 3, y = 2, w = 4, h = 3 })
  round.players[1].bar.lit = 1 -- a Piece
  round:update(DT, intent({ buy = true }))
  equal(round.players[1].size, Forms.SQUARE, "Form")
  equal(round.board:has_floor(round.players[1].x, round.players[1].y), true, "floor under your Pivot")
end

tests["collapse: a Capture can finish while it shakes, but what isn't finished falls with it"] = function()
  local round = collapse_round()
  stand(round, 3, 4)
  round.collapse:shake(LEFT_PATCH)
  equal(saw(round, 2, { capture = true }, "captured"), true, "captured while it shakes")
  stand(round, 2, 4, 2)
  own(round, { { x = 2, y = 4 } })
  round.board.owned[round.board:index(3, 4)] = nil
  round.board.owned_count = round.board.owned_count - 1
  run(round, SHAKES - 1.8)
  run(round, 0.4, { capture = true })
  equal(round.board:has_floor(3, 4), false, "it fell")
  equal(round.board:capture_progress(3, 4), 0, "progress")
  equal(round.players[1].capturing, false, "capturing where it fell")
end

tests["collapse: Dashers on it are Dropped, whatever they do, and Hunters fly on"] = function()
  for _, case in ipairs({ { "resting", 3 }, { "dashing", 5 } }) do
    local round = collapse_round()
    stand(round, 17, 9)
    round.collapse:shake(LEFT_PATCH)
    run(round, SHAKES - 0.05)
    local dasher, hunter = add_dasher(round, 5, 5), add_hunter(round, 4.5, 5.5)
    add_dasher(round, 1, 9)
    dasher.mood, dasher.wait = case[1], 5
    if case[1] == "dashing" then dasher.goal_x = 6.5 end
    equal(saw(round, 0.1, {}, "dropped"), true, "Dropped while " .. case[1])
    equal(count_monsters(round), "1,1", "Dashers and Hunters left")
    equal(round.monsters[1] == hunter, true, "the Hunter is still there")
    equal(round.spree.multiplier, case[2], "Multiplier while " .. case[1])
  end
end

tests["collapse: a Dasher on its way there stops at the rim"] = function()
  local round = collapse_round()
  stand(round, 17, 9)
  round.collapse:shake(LEFT_PATCH)
  run(round, SHAKES - 0.05)
  local dasher = add_dasher(round, 1, 5)
  dasher.mood, dasher.goal_x = "dashing", 6.5
  run(round, 1)
  equal(#round.monsters, 1, "Monsters")
  equal(dasher.x <= 2.5, true, "on this side of it")
end

tests["collapse: a Dasher can be pushed down where it fell"] = function()
  local round = collapse_round()
  own(round, { { x = 1, y = 5 }, { x = 2, y = 5 } })
  stand(round, 1, 5)
  let_fall(round, LEFT_PATCH)
  local dasher = add_dasher(round, 2, 5)
  dasher.mood, dasher.wait = "resting", 5
  equal(saw(round, 0.3, { move_x = 1 }, "dropped"), true, "Dropped")
end

tests["collapse: a hidden Shard comes back with it, those on the floor are lost"] = function()
  local round = collapse_round()
  round.board.shards[round.board:index(4, 4)] = true
  stand(round, 2, 5)
  round.drops = { { x = 6, y = 6 }, { x = 7, y = 6 } }
  let_fall(round, LEFT_PATCH)
  equal(#round.drops, 1, "Shards on the floor")
  equal(round.drops[1].x, 7, "the one beside it")
  run(round, GONE)
  stand(round, 4, 4)
  equal(saw(round, 2, { capture = true }, "shard"), true, "the hidden one, captured afterwards")
end

tests["collapse: the Carriers it Drops leave their Shards on the nearest floor"] = function()
  local round = collapse_round()
  stand(round, 17, 9)
  round.collapse:shake(LEFT_PATCH)
  run(round, SHAKES - 0.05)
  for _ = 1, 10 do
    local dasher = as_carrier(add_dasher(round, 3, 5))
    dasher.mood, dasher.wait = "resting", 5
  end
  run(round, 0.1)
  equal(#round.monsters, 0, "Monsters")
  equal(#round.drops, 10, "Shards")
  for _, drop in ipairs(round.drops) do equal(drop.x .. "," .. drop.y, "2,5", "where it lies") end
end

tests["collapse: you can't leave through a Door that is gone"] = function()
  local round = collapse_round()
  own_first(round, 99)
  round:update(DT, intent())
  round.board.door = { x = 3, y = 5 }
  own(round, { { x = 3, y = 5 }, { x = 2, y = 5 } })
  stand(round, 2, 5, 2)
  let_fall(round, LEFT_PATCH)
  run(round, 2, { capture = true })
  equal(round.outcome, nil, "outcome while it is gone")
  run(round, GONE - 1)
  run(round, 1.5, { capture = true })
  equal(round.outcome, "cleared", "outcome once it is back")
end

tests["collapse: no Monster arrives where it fell"] = function()
  local round = collapse_round()
  stand(round, 17, 9)
  round.collapse:shake(LEFT_PATCH)
  run(round, SHAKES - 0.5)
  table.insert(round.warnings, { x = 4.5, y = 4.5, left = 1, kind = Hunter })
  run(round, 1.5)
  equal(#round.monsters, 0, "Monsters")
end

tests["collapse: one every 15 to 20 s, a bridge or 4 x 3 in a hall, never your first Cell"] = function()
  local bridges, halls = {}, 0
  for seed = 1, 60 do
    math.randomseed(seed)
    local round = Round.new(World2[1])
    round.spawn_wait = math.huge
    round.players[1].invulnerable = math.huge
    local time, last = 0, 0
    for _ = 1, 3 do
      while count_events(round, "shook") == 0 do
        round:update(DT, intent())
        time = time + DT
      end
      equal(time - last >= 15 - 0.1 and time - last <= 20 + 0.1, true, "seconds since the last one: " .. time - last)
      last = time
      while count_events(round, "collapsed") == 0 do
        round:update(DT, intent())
        time = time + DT
      end
      local left, top, right, bottom, count = 99, 99, 0, 0, 0
      for y = 1, Board.ROWS do
        for x = 1, Board.COLS do
          local is_drawn_pit = x >= 8 and x <= 11 and (y == 1 or y == 5 or y == 6 or y == 10)
          if not round.board:has_floor(x, y) and not is_drawn_pit then
            left, top, right, bottom, count = math.min(left, x), math.min(top, y), math.max(right, x), math.max(bottom, y), count + 1
          end
        end
      end
      equal(count, 12, "Cells that fell")
      equal((right - left + 1) .. "x" .. (bottom - top + 1), "4x3", "its shape")
      equal(round.board:has_floor(1, 1), true, "your first Cell")
      if left == 8 then bridges[top] = true else
        halls = halls + 1
        equal(right <= 7 or left >= 12, true, "inside a hall")
      end
    end
  end
  equal(bridges[2] and bridges[7], true, "both bridges fall some time")
  equal(halls > 0, true, "halls fall too")
end

tests["collapse: one bridge is enough for every Form, and a Square is Safe on it"] = function()
  for place, definition in ipairs(World2) do
    for _, bridge in ipairs(definition.collapse.bridges) do
      for size = Forms.DOT, Forms.SQUARE do
        local reached, cells = reach(definition, size, bridge)
        local where = " on Board %d without the bridge at %d,%d"
        equal(reached, cells, Forms.name(size) .. where:format(place, bridge.x, bridge.y))
      end
    end
  end
  for _, bridge in ipairs(World2[1].collapse.bridges) do
    local round = collapse_round()
    own(round, patch_cells(bridge))
    stand(round, 9, bridge.y + 1, Forms.SQUARE)
    equal(round.players[1]:is_safe(round.board), true, "Safe on the bridge")
  end
end

tests["collapse: the screen says what is coming, and that you fell"] = function()
  local round, juice = collapse_round(), Feedback.new()
  stand(round, 4, 5)
  own_first(round, 40) -- for a Shard on its Cells to glint
  round.board.shards[round.board:index(5, 6)] = true
  local said = {}
  round.collapse.wait = 0
  round.collapse.pick = function() return LEFT_PATCH end
  for _ = 1, util.round((SHAKES + GONE + 0.5) / DT) do
    round:update(DT, intent())
    Feedback.update(juice, round, DT)
    if juice.hint then said[juice.hint.text] = true end
    for _, float in ipairs(juice.floats) do said[float.text] = true end
    for _, glint in ipairs(round.glints.cells) do
      equal(round.board:has_floor(glint.x, glint.y), true, "floor under a glint")
    end
  end
  equal(said["THE FLOOR WILL FALL, LEAVE THE RED FRAME!"], true, "the warning")
  equal(said["YOU FELL!"], true, "the fall")
end

tests["collapse, two players: each who stands on it takes a Hit, and they land on floor of their own"] = function()
  local round = collapse_round(2)
  own(round, patch_cells(LEFT_PATCH))
  for number, player in ipairs(round.players) do
    player:place(3, 3 + number) -- the nearest floor is on the left for both
    player.shields = 1
  end
  round.players[1]:resize(round.board, 2)
  let_fall(round, LEFT_PATCH)
  equal(round.stats.hits, 2, "Hits")
  for number, player in ipairs(round.players) do
    equal(player.shields, 0, "Shields of player " .. number)
    equal(round.board:has_floor(player.x, player.y), true, "floor under player " .. number)
    for _, cell in ipairs(player:cells()) do equal(player:is_partner_on(cell.x, cell.y), false, "in the Partner") end
  end
end

tests["collapse, two players: it pushes nobody into a Partner who stands beside it"] = function()
  for number = 1, 2 do
    local round = collapse_round(2)
    local player, partner = round.players[number], round.players[3 - number]
    player:place(3, 5)
    partner:place(2, 5)
    player.shields = 1
    let_fall(round, LEFT_PATCH)
    equal(round.stats.hits, 1, "Hits")
    equal(partner.invulnerable, 0, "the Partner's time Invulnerable")
    equal(cell_of(partner), "2,5", "the Partner")
    equal(cell_of(player) ~= "2,5" and round.board:has_floor(player.x, player.y), true, "a free Cell with floor")
  end
end

tests["collapse, two players: it leaves whoever is out alone"] = function()
  local round = collapse_round(2)
  round.players[1]:place(4, 5)
  round.players[1].is_out = true
  let_fall(round, LEFT_PATCH)
  equal(round.stats.hits, 0, "Hits")
end

tests["collapse, two players: it never takes the first Cell of either"] = function()
  local corners = { false, false }
  for count = 1, 2 do
    for _, patch in ipairs(collapse_round(count).collapse.halls) do
      equal(patch.x == 1 and patch.y == 1, false, "a patch with the first Cell of player 1")
      if patch.x + patch.w - 1 == 18 and patch.y + patch.h - 1 == 10 then corners[count] = true end
    end
  end
  equal(corners[1], true, "a patch in the other corner, alone")
  equal(corners[2], false, "a patch with the first Cell of player 2")
end

tests["World 1 is all floor on every Board, and no two Boards of World 2 share a floor"] = function()
  for place, definition in ipairs(Boards) do
    equal(Round.new(definition).board.floor_count, Board.COLS * Board.ROWS, "Cells of Board " .. place)
  end
  local seen = {}
  for place, definition in ipairs(World2) do
    local floor = table.concat(definition.floor)
    equal(seen[floor], nil, "a Board with the floor of Board " .. place)
    seen[floor] = place
  end
end

tests["the patches of World 2 are all floor, and bridges and halls make up the whole Board"] = function()
  for place, definition in ipairs(World2) do
    local board, seen = Round.new(definition).board, {}
    local count = 0
    for _, patches in ipairs({ definition.collapse.bridges, definition.collapse.halls }) do
      for _, patch in ipairs(patches) do
        for _, cell in ipairs(patch_cells(patch)) do
          local i = board:index(cell.x, cell.y)
          if board:has_floor(cell.x, cell.y) and not seen[i] then count = count + 1 end
          seen[i] = true
          if patches == definition.collapse.bridges then
            equal(board:has_floor(cell.x, cell.y), true, "floor on a bridge of Board " .. place)
          end
        end
      end
    end
    equal(count, board.floor_count, "Cells of Board " .. place)
  end
end

tests["collapse: World 1 has none"] = function()
  for place, definition in ipairs(Boards) do equal(Round.new(definition).collapse, nil, "Collapse on Board " .. place) end
end

-- The same with Exploders.
local function exploder_round()
  local round = Round.new(EXPLODER_BOARD)
  round.spawn_wait = math.huge
  round.collapse.wait = math.huge
  round.board.shards = {}
  return round
end

local function add_exploder(round, x, y)
  local exploder = Exploder.new(x - 0.5, y - 0.5)
  table.insert(round.monsters, exploder)
  return exploder
end

-- An Exploder that stands on (x, y) and swells, because its fuse has burnt down there.
local function swelling(round, x, y)
  local exploder = add_exploder(round, x, y)
  exploder.mood, exploder.prey = "coming", round.players[1]
  exploder.wait = 0
  round:update(DT, intent())
  return exploder
end

-- "x,y" of every Cell that has fallen, from the top left on.
local function fallen_cells(round)
  local cells = {}
  for y = 1, Board.ROWS do
    for x = 1, Board.COLS do if round.board:is_fallen(x, y) then table.insert(cells, x .. "," .. y) end end
  end
  return table.concat(cells, " ")
end

local BURNS, SWELLS = 3, 0.5 -- seconds

tests["exploder: your Noise lights its fuse, and when it reaches you the floor falls under it and around it"] = function()
  local round = exploder_round()
  stand(round, 3, 5)
  local exploder = add_exploder(round, 6, 5)
  equal(saw(round, 1, {}, "heard"), false, "a fuse lit in silence")
  exploder.x, exploder.goal_x, exploder.y, exploder.goal_y = 5.5, 5.5, 4.5, 4.5
  equal(saw(round, 0.1, { capture = true }, "heard"), true, "a fuse lit by your Noise")
  equal(saw(round, 1, { capture = true }, "swelled"), true, "swelling long before it has burnt down")
  equal(math.abs(exploder.x - 2.5) + math.abs(exploder.y - 4.5), 1, "how far from you it stops")
  local x, y = math.floor(exploder.x) + 1, math.floor(exploder.y) + 1
  run(round, SWELLS - 0.2)
  equal(fallen_cells(round), "", "what has fallen while it swells")
  run(round, 0.3)
  equal(round.board:is_fallen(x - 1, y - 1) and round.board:is_fallen(x + 1, y + 1), true, "the floor around it")
  equal(#round.monsters, 0, "it falls too")
  equal(round.stats.hits, 1, "Hits for you, who stayed")
  run(round, GONE)
  equal(fallen_cells(round), "", "it comes back")
end

tests["exploder: if it can't reach you it swells when its fuse has burnt down"] = function()
  local round = exploder_round()
  stand(round, 3, 5)
  local exploder = add_exploder(round, 17, 9)
  exploder:struck(round, round.players[1])
  for _ = 1, (BURNS - 0.2) / DT do
    exploder.x, exploder.goal_x, exploder.y, exploder.goal_y = 16.5, 16.5, 8.5, 8.5
    round:update(DT, intent())
    equal(exploder.mood, "coming", "its mood while it burns")
  end
  equal(saw(round, 0.5, nil, "swelled"), true, "swelling after that")
end

tests["exploder: your touch makes it swell too, also unlit and on your Ground, and it stays near you"] = function()
  for _, lit in ipairs({ true, false }) do
    local round = exploder_round()
    own(round, patch_cells({ x = 2, y = 3, w = 5, h = 4 }))
    stand(round, 3, 5)
    local exploder = add_exploder(round, 4, 5)
    if lit then exploder.mood, exploder.wait, exploder.prey = "coming", BURNS, round.players[1] end
    exploder.x, exploder.goal_x = 3.1, 3.1
    equal(saw(round, 0.1, nil, "swelled"), true, "swelling")
    run(round, SWELLS + 0.1)
    equal(round.board:is_fallen(4, 5), true, "the floor under it")
    equal(round.stats.hits, 1, "Hits for you, who stayed")
  end
end

tests["exploder: its Collapse is a Hit for any part of you, and an ordinary one only for your Pivot"] = function()
  for size = Forms.DOT, Forms.SQUARE do
    local round = exploder_round()
    stand(round, 3, 4, size)
    swelling(round, 6, 4)
    local cell = round.players[1]:cells()[1]
    round.collapse.others[1].patch = { x = cell.x, y = cell.y, w = 1, h = 1 }
    run(round, SWELLS + 0.1)
    equal(round.stats.hits, 1, "Hits as " .. Forms.name(size))
    if size > Forms.DOT then equal(round.players[1].size, size - 1, "your Form after it") end
  end
  local round = exploder_round()
  stand(round, 3, 4, Forms.SQUARE)
  round:collapse_patch({ { x = 4, y = 3 } })
  equal(round.stats.hits, 0, "Hits by an ordinary one")
end

tests["exploder: once its fuse is lit it follows you onto your Ground, in silence, slower than you"] = function()
  local round = exploder_round()
  own(round, patch_cells({ x = 1, y = 2, w = 6, h = 3 }))
  stand(round, 2, 3)
  local exploder = add_exploder(round, 7, 8)
  exploder:struck(round, round.players[1])
  equal(saw(round, 2.5, nil, "swelled"), true, "it swells beside you")
  equal(round.players[1]:is_safe(round.board), true, "you are Safe")
  equal(math.abs(exploder.x - 1.5) + math.abs(exploder.y - 2.5), 1, "how far from you it is")
  equal(round.stats.hits, 0, "Hits")
  equal(Tuning.exploder_run_speed < Tuning.by_rank(Tuning.speed, 0), true, "slower than you at Rank 0")
end

tests["exploder: being thrown back doesn't put its fuse out"] = function()
  local round = exploder_round()
  stand(round, 3, 5)
  local exploder = add_exploder(round, 6, 5)
  exploder:struck(round, round.players[1])
  run(round, 0.2)
  exploder:bounce(1, 0, round)
  equal(exploder.mood, "coming", "its mood")
  equal(saw(round, BURNS - 0.3, nil, "swelled"), true, "it swells in time")
end

tests["exploder: a shot from out of earshot makes it come for you"] = function()
  local round = exploder_round()
  local exploder = add_exploder(round, 18, 1)
  exploder.pulled = true -- it stays there until the shot has hit it
  shoot_from(round, 18, 10, 0, -1)
  equal(exploder.mood, "coming", "its mood")
  exploder.pulled = nil
  equal(saw(round, 8, nil, "swelled"), true, "it swells near you")
end

tests["exploder: it stays inside the edge of the Board, and a Pit there stays a Pit"] = function()
  local round = exploder_round()
  stand(round, 1, 9)
  swelling(round, 18, 6)
  run(round, SWELLS + 0.1)
  equal(fallen_cells(round), "17,5 18,5 17,6 18,6 17,7 18,7", "what falls at the edge")
  round = exploder_round()
  stand(round, 1, 9)
  swelling(round, 12, 5)
  run(round, SWELLS + 0.1)
  equal(fallen_cells(round), "11,4 12,4 13,4 12,5 13,5 12,6 13,6", "what falls beside Pits")
  run(round, GONE)
  equal(round.board:is_pit(11, 5), true, "the Pit afterwards")
end

tests["exploder: its Collapse keeps your Share and brings your Ground back"] = function()
  local round = exploder_round()
  own(round, patch_cells({ x = 2, y = 3, w = 5, h = 4 }))
  stand(round, 15, 9)
  local share = round.board:share()
  swelling(round, 4, 5)
  run(round, SWELLS + 0.1)
  equal(round.board:share(), share, "Share while it is gone")
  run(round, GONE)
  equal(round.board:is_solid_ground(4, 5), true, "your Ground afterwards")
end

tests["exploder: five shots destroy it, and that saves the floor"] = function()
  local round = exploder_round()
  stand(round, 3, 5)
  round.players[1].ranks.laser = 2
  local exploder = swelling(round, 6, 5)
  exploder.fall.left = 5 -- time enough for all five
  local struck = 0
  for _ = 1, 4 / DT do
    round:update(DT, intent({ aim_x = 1 }))
    struck = struck + count_events(round, "struck")
    if count_events(round, "killed") > 0 then break end
  end
  equal(struck, 4, "shots before the last one")
  equal(#round.monsters, 0, "Monsters")
  equal(round.collapse:fall_at(6, 5, "shaking"), nil, "the shaking")
  run(round, 5)
  equal(fallen_cells(round), "", "what falls")
end

tests["exploder: its Collapse Drops the Dashers beside it, and not the Hunters, and pays only for those"] = function()
  local round = exploder_round()
  stand(round, 17, 9)
  swelling(round, 4, 5)
  run(round, SWELLS - 0.1)
  for _, x in ipairs({ 3, 5 }) do
    local dasher = add_dasher(round, x, 5)
    dasher.mood, dasher.wait = "resting", 5
  end
  add_hunter(round, 4.5, 5.5)
  run(round, 0.2)
  equal(count_monsters(round), "0,1", "Dashers and Hunters left")
  equal(round.spree.multiplier, 5, "Multiplier for two Drops")
  round = exploder_round()
  stand(round, 17, 9)
  swelling(round, 4, 5)
  run(round, SWELLS + 0.1)
  equal(round.spree.multiplier, 1, "Multiplier for an Exploder that took itself along")
end

tests["exploder: you can Drop it, also while it swells, and the floor stays"] = function()
  local round = exploder_round()
  own(round, { { x = 8, y = 7 }, { x = 8, y = 8 } })
  stand(round, 8, 8)
  local exploder = swelling(round, 8, 7)
  equal(exploder.mood, "swelling", "mood")
  equal(saw(round, 0.5, { move_y = -1 }, "dropped"), true, "Dropped")
  run(round, SWELLS)
  equal(fallen_cells(round), "", "what falls")
end

tests["exploder: another Collapse can take it away while it swells"] = function()
  local round = exploder_round()
  stand(round, 17, 9)
  round.collapse:shake(LEFT_PATCH)
  run(round, SHAKES - 0.5)
  swelling(round, 6, 6)
  run(round, 0.6)
  equal(#round.monsters, 0, "Monsters")
  run(round, SWELLS)
  equal(round.board:has_floor(7, 6), true, "floor that only it would have taken")
end

tests["exploder: where two patches overlap, a Cell is back once both are"] = function()
  local round = exploder_round()
  stand(round, 17, 9)
  let_fall(round, LEFT_PATCH) -- columns 3 to 6, rows 4 to 6
  run(round, GONE - 2)
  swelling(round, 6, 7) -- columns 5 to 7, rows 6 to 8
  run(round, SWELLS + 0.1)
  equal(round.board:has_floor(3, 4), false, "the first patch, still gone")
  run(round, 1.5)
  equal(round.board:has_floor(3, 4), true, "the first patch, back")
  equal(fallen_cells(round), "5,6 6,6 7,6 5,7 6,7 7,7 5,8 6,8 7,8", "all of the second one")
  run(round, GONE - 1)
  equal(fallen_cells(round), "", "what is gone in the end")
  -- And the other way round: the later one goes first.
  round = exploder_round()
  stand(round, 17, 9)
  swelling(round, 6, 7)
  run(round, SWELLS + 0.1)
  let_fall(round, LEFT_PATCH)
  run(round, GONE - SHAKES)
  equal(round.board:has_floor(7, 8), true, "the first one, back")
  equal(round.board:has_floor(6, 6), false, "the Cells the other one still holds")
end

tests["exploder: it walks to the Noise around the fallen patches, over the bridges"] = function()
  for _, bridge in ipairs(EXPLODER_BOARD.collapse.bridges) do
    local round = exploder_round()
    let_fall(round, bridge)
    round.collapse.left = math.huge
    local other = bridge.y == 2 and 8 or 3
    stand(round, 4, 5, Forms.SQUARE)
    local exploder = add_exploder(round, 12, 5)
    round.players[1].invulnerable = math.huge
    local crossed = false
    for _ = 1, 12 / DT do
      round.board.owned, round.board.owned_count = {}, 0 -- so that you go on with the Noise
      round:update(DT, intent({ capture = true }))
      if #round.monsters == 0 then break end
      equal(round:is_floor_at(exploder.x, exploder.y), true, "floor under it")
      if exploder.x > 9 and exploder.x < 10 and math.abs(exploder.y + 0.5 - other) <= 1 then crossed = true end
    end
    equal(crossed, true, "over the bridge that stands, with the one at row " .. bridge.y .. " gone")
    equal(#round.monsters, 0, "it swells on your side")
  end
end

tests["exploder: on the last bridge, or beside it, it runs on and swells behind it"] = function()
  for _, spot in ipairs({ { 10, 8 }, { 12, 8 }, { 7, 8 } }) do
    local round = exploder_round()
    stand(round, 16, 2)
    let_fall(round, EXPLODER_BOARD.collapse.bridges[1])
    round.collapse.left = math.huge
    local exploder = swelling(round, spot[1], spot[2])
    equal(exploder.mood, "coming", "its mood at column " .. spot[1])
    equal(saw(round, 2, nil, "swelled"), true, "swelling in the end")
    equal(exploder.fall.patch.x > 11, true, "behind the bridge")
  end
end

tests["exploder: where the floor may not fall its fuse goes out after a while"] = function()
  local round = exploder_round()
  stand(round, 16, 2)
  let_fall(round, EXPLODER_BOARD.collapse.bridges[1])
  round.collapse.left = math.huge
  local exploder = swelling(round, 10, 8)
  for _ = 1, 2.5 / DT do
    exploder.x, exploder.y, exploder.goal_x, exploder.goal_y = 9.5, 7.5, 9.5, 7.5 -- it can't get away
    round:update(DT, intent())
  end
  equal(exploder.mood, "roaming", "its mood")
  equal(fallen_cells(round):find("10,8"), nil, "the bridge")
end

tests["exploder: while its Collapse cuts a bridge, no ordinary Collapse takes the other"] = function()
  for _, column in ipairs({ 7, 9, 12 }) do
    local round = exploder_round()
    stand(round, 16, 9)
    swelling(round, column, 3)
    run(round, SWELLS + 0.1)
    for _ = 1, 200 do
      local patch = round.collapse:pick()
      equal(patch.y >= 7 and patch.x > 4 and patch.x < 12, false, "the bridge, or its end")
    end
  end
end

tests["exploder: with one bridge down it takes no part of the other, however thin"] = function()
  local bridges = EXPLODER_BOARD.collapse.bridges
  for i, rows in ipairs({ { 7, 8, 9 }, { 2, 3, 4 } }) do
    for _, row in ipairs(rows) do
      local round = exploder_round()
      stand(round, 17, 6)
      let_fall(round, bridges[i])
      equal(swelling(round, 10, row).mood == "swelling", false, "it swells at row " .. row)
    end
  end
end

tests["exploder: with a part of one bridge gone, no ordinary Collapse takes the other"] = function()
  local bridges = EXPLODER_BOARD.collapse.bridges
  for i, row in ipairs({ 2, 9 }) do
    local round = exploder_round()
    stand(round, 17, 6)
    swelling(round, 10, row) -- one row of the bridge stays
    equal(round.collapse:may_take(bridges[3 - i]), false, "the other bridge while it swells at row " .. row)
    run(round, SWELLS + 0.1)
    equal(round.collapse:may_take(bridges[3 - i]), false, "the other bridge once it has blown")
    run(round, GONE)
    equal(round.collapse:may_take(bridges[3 - i]), true, "the other bridge in the end")
  end
end

local function count_whole_bridges(board)
  local count = 0
  for _, bridge in ipairs(board.collapse.bridges) do
    local whole = true
    for _, cell in ipairs(patch_cells(bridge)) do whole = whole and board:has_floor(cell.x, cell.y) end
    if whole then count = count + 1 end
  end
  return count
end

-- Is all the floor for a Pivot still in one piece, `margin` Cells away from the edge?
local function is_whole(board, margin)
  local count, seen, first = 0, {}, nil
  for y = 1 + margin, Board.ROWS - margin do
    for x = 1 + margin, Board.COLS - margin do
      if board:has_floor(x, y) then count, first = count + 1, first or { x, y } end
    end
  end
  local function visit(x, y)
    if x <= margin or y <= margin or x > Board.COLS - margin or y > Board.ROWS - margin then return end
    if seen[x .. "," .. y] or not board:has_floor(x, y) then return end
    seen[x .. "," .. y] = true
    count = count - 1
    visit(x + 1, y) visit(x - 1, y) visit(x, y + 1) visit(x, y - 1)
  end
  visit(first[1], first[2])
  return count == 0
end

-- In four tests, as the engine stops a frame that takes too long.
for first = 1, 10, 3 do
  tests["exploder: with every kind of Collapse at once, no Form is ever cut off, and your first Cell stays, from seed " .. first] = function()
    local both = 0
    for seed = first, first + 2 do
      math.randomseed(seed)
      local round = Round.new(World2[2])
      round.spawn_wait, round.players[1].invulnerable = math.huge, math.huge
      for step = 1, 40 / DT do
        round.collapse.wait = math.min(round.collapse.wait, 0.5) -- one after another
        if step % 60 == 1 then
          local x, y = math.random(18), math.random(10)
          if round.board:has_floor(x, y) and #round.monsters < 5 then swelling(round, x, y) end
        end
        round:update(DT, intent())
        if count_events(round, "collapsed") > 0 then
          equal(is_whole(round.board, 0), true, "one piece for a Dot")
          equal(is_whole(round.board, 1), true, "one piece for a Square")
          equal(count_whole_bridges(round.board) > 0, true, "a bridge that is all there")
          equal(round.board:has_floor(1, 1), true, "your first Cell")
          if #round.collapse:falls() > 1 then both = both + 1 end
        end
      end
    end
    equal(both > 5, true, "several at once: " .. both)
  end
end

tests["exploder: each patch of World 2 may fall when nothing else does"] = function()
  local round = exploder_round()
  for _, patches in ipairs({ round.collapse.halls, round.collapse.bridges }) do
    for _, patch in ipairs(patches) do
      equal(round.collapse:may_take(patch), true, "patch at " .. patch.x .. "," .. patch.y)
    end
  end
end

tests["exploder: touching it is a Hit, and on your Ground only its Collapse is"] = function()
  for _, safe in ipairs({ true, false }) do
    local round = exploder_round()
    stand(round, 4, 5)
    if safe then own(round, { { x = 4, y = 5 }, { x = 5, y = 5 } }) end
    local exploder = add_exploder(round, 5, 5)
    run(round, 0.1, { move_x = 1 })
    run(round, 0.2)
    equal(round.stats.hits, safe and 0 or 1, "Hits by its touch")
    equal(round:touches_body(exploder.x, exploder.y), false, "it touches you")
    run(round, 1)
    equal(round.stats.hits, 1, "Hits in all, as you are Invulnerable after the first")
  end
end

tests["exploder: every mood has an outline, and all that happens can be heard and seen"] = function()
  local round, juice = exploder_round(), Feedback.new()
  stand(round, 3, 5)
  local exploder, seen, said = add_exploder(round, 6, 4), {}, {}
  local function pass(seconds, changes)
    for _ = 1, seconds / DT do
      round:update(DT, intent(changes))
      Feedback.update(juice, round, DT)
      seen[exploder.mood] = true
      if juice.hint then said[juice.hint.text] = true end
      if juice.falls[1] then seen[juice.falls[1].kind .. " falls"] = true end
    end
  end
  pass(0.1)
  exploder:bounce(0, 0, round)
  pass(Tuning.exploder_rest + 0.1)
  pass(5, { capture = true })
  for _, what in ipairs({ "roaming", "resting", "coming", "swelling", "exploder falls" }) do equal(seen[what], true, what) end
  equal(said["ITS FUSE IS LIT! SHOOT IT OR OUTRUN IT!"], true, "the hint")
end

-- A quiet round against the Stomper, on the floor with its top left plate on
-- cell (x, y). It has just
-- started to roam and doesn't hop until its wait is over.
local function boss_round(x, y)
  local round = Round.new(Boards[3])
  round.spawn_wait = math.huge
  round.board.shards = {}
  round.board.armor = 0 -- open
  local boss = round.boss
  while boss.mood ~= "roaming" do round:update(DT, intent()) end
  round.board:mend_all() -- after its first Stomp...
  round.wave = nil -- ...and its Shockwave
  boss.x, boss.y, boss.from_x, boss.from_y = x or 8, y or 4, x or 8, y or 4
  boss.wait = math.huge
  return round, boss
end

-- Let the round go on until the Boss is in that mood. Returns how long it took.
local function until_mood(round, mood, changes)
  local time = 0
  while round.boss.mood ~= mood do
    round:update(DT, intent(changes))
    time = time + DT
    if time > 60 then error("never " .. mood, 2) end
  end
  return time
end

local function owned_at(round, cells)
  local count = 0
  for _, cell in ipairs(cells) do
    if round.board:owns(cell.x, cell.y) then count = count + 1 end
  end
  return count
end

-- The cells of an area as big as the Stomper, with its top left cell at (left, top).
local function cells_of_area(left, top)
  local cells = {}
  for y = top, top + Tuning.stomper_side - 1 do
    for x = left, left + Tuning.stomper_side - 1 do table.insert(cells, { x = x, y = y }) end
  end
  return cells
end

local function all_cells()
  local cells = {}
  for y = 1, Board.ROWS do
    for x = 1, Board.COLS do table.insert(cells, { x = x, y = y }) end
  end
  return cells
end

tests["board 3 opens with a shadow in the middle, then the Stomper"] = function()
  local round = Round.new(Boards[3])
  run(round, 2.9)
  equal(round.boss.mood, "arriving", "mood before its shadow")
  run(round, 0.2)
  equal(round.boss.mood, "aloft", "mood with its shadow")
  equal(round.boss.x .. "," .. round.boss.y, "8,4", "cell of the shadow")
  run(round, 3.3)
  equal(round.boss.mood, "landing", "mood once down")
end

-- A Stomper that so many Stomps have hurt, and that never leaps again.
local function hurt_boss_round(stomps)
  local round, boss = boss_round()
  boss.toughness = boss.toughness - stomps
  boss.roam_left = math.huge
  round.spawn_wait = 0
  return round, boss
end

tests["the first two Stomps that hurt the Stomper bring more Monsters"] = function()
  for i, expected in ipairs({ "3,1", "4,2", "5,4" }) do
    local stomps = i - 1
    local round = hurt_boss_round(stomps)
    run(round, 30)
    equal(count_monsters(round), expected, "Dashers and Hunters after " .. stomps .. " of them")
  end
end

tests["losing Ground to the Stomper doesn't thin out the Monsters"] = function()
  local round, boss = hurt_boss_round(1)
  own_first(round, 110) -- 61% of the floor, then 54%
  run(round, 30)
  equal(count_monsters(round), "4,2", "Dashers and Hunters with 110 Cells")
  round.board:erase(boss:cells())
  round.monsters = {}
  run(round, 30)
  equal(count_monsters(round), "4,2", "Dashers and Hunters with fewer")
end

tests["the first Monster is announced just before the Stomper's first shadow"] = function()
  local round = Round.new(Boards[3])
  run(round, 2.4)
  equal(#round.warnings, 0, "arrivals announced at first")
  run(round, 0.2)
  equal(#round.warnings, 1, "arrivals announced half a second before it")
  equal(round.boss.mood, "arriving", "mood")
end

tests["against the Boss Shards come only from new Cells, and none lie near the start"] = function()
  local round = Round.new(Boards[3])
  equal(next(round.board.shards), nil, "a Shard at the start")
  round = boss_round(12, 5)
  local function capture_six()
    for x = 1, 2 do
      for y = 5, 7 do
        stand(round, x, y)
        equal(saw(round, 2, { capture = true }, "captured"), true, "captured")
      end
    end
  end
  round.boss.roam_left = math.huge
  capture_six()
  equal(#hidden_cells(round.board), 1, "Shards after six Cells")
  round.board:erase({ { x = 1, y = 5 }, { x = 1, y = 6 }, { x = 1, y = 7 }, { x = 2, y = 5 }, { x = 2, y = 6 }, { x = 2, y = 7 } })
  capture_six()
  equal(#hidden_cells(round.board), 1, "Shards after taking them back")
end

tests["a Stomp takes the Cells below, and hurts the Stomper only if all were yours"] = function()
  local round, boss = boss_round()
  local cells = boss:cells()
  own(round, cells)
  own(round, { { x = 12, y = 5 } })
  round.board:erase({ cells[1] })
  round:stomp()
  equal(boss.toughness, 3, "toughness with one Cell missing")
  equal(owned_at(round, cells), 0, "Cells left under it")
  equal(round.board:owns(12, 5), true, "a Cell beside it")
  own(round, cells)
  round:stomp()
  equal(boss.toughness, 2, "toughness with all of them")
  equal(owned_at(round, cells), 0, "Cells left under it when it is hurt")
end

tests["below 30% of the floor nothing hurts the Stomper, but sixteen Cells of yours hold it off"] = function()
  local round, boss = boss_round()
  round.board.armor = Boards[3].armor
  own(round, boss:cells())
  own_first(round, 53)
  round:stomp()
  equal(boss.toughness, 3, "toughness at 53 Cells")
  equal(owned_at(round, boss:cells()), 16, "Cells left under it")
  round.board:erase({ boss:cells()[1] })
  round:stomp()
  equal(boss.toughness, 3, "toughness with one missing")
  equal(owned_at(round, boss:cells()), 0, "Cells left with one missing")
  own(round, boss:cells())
  own_first(round, 54)
  round:stomp()
  equal(boss.toughness, 2, "toughness at 54 Cells")
  equal(round:is_boss_armored(), true, "armored again, for want of the Cells it took")
end

tests["the Stomper's armor opens and closes with your Share"] = function()
  local round = boss_round()
  round.board.armor, round.was_armored = Boards[3].armor, true
  own_first(round, 53)
  equal(saw(round, 0.1, {}, "armor_opened"), false, "open at 53 Cells")
  own_first(round, 54)
  equal(saw(round, 0.1, {}, "armor_opened"), true, "open at 54 Cells")
  round.board:erase({ { x = 1, y = 1 } })
  equal(saw(round, 0.1, {}, "armor_closed"), true, "closed at 53 Cells again")
end

tests["each line of the Boss's tutorial shows once"] = function()
  local round, boss = boss_round()
  round.board.armor, round.was_armored = Boards[3].armor, true
  local juice, shown, last = Feedback.new(), {}, nil
  for i = 1, 90 * 60 do
    boss.toughness = 3
    round.players[1].invulnerable = 1
    if i % 1200 == 600 then own_first(round, 100) end
    if i % 1200 == 0 then round.board:erase(all_cells()) end
    round:update(DT, intent())
    Feedback.update(juice, round, DT)
    if juice.hint and juice.hint ~= last then table.insert(shown, juice.hint.text) end
    last = juice.hint or last
  end
  equal(table.concat(shown, " "), "STAY OUT OF THE RED PATHS OR LOSE A LIFE! CAPTURE 30% TO OPEN THE STOMPER'S ARMOR! ARMOR OPEN! CAPTURE THE RED CELLS! CRACKED CELLS CAN'T BE CAPTURED FOR A WHILE!", "lines shown")
  equal(juice.hint, nil, "line still there")
end

tests["a missed Stomp cracks the Cells you hadn't filled for ten seconds, and only those"] = function()
  local round, boss = boss_round(12, 5)
  boss.roam_left = math.huge
  local first = boss:cells()[1]
  own(round, boss:cells())
  round.board:erase({ first })
  round:stomp()
  round.wave = nil
  boss.x, boss.from_x = 1, 1
  equal(owned_at(round, cells_of_area(12, 5)), 0, "Cells left under it")
  stand(round, 13, 6)
  equal(saw(round, 2, { capture = true }, "captured"), true, "a Capture of a Cell it took")
  stand(round, first.x, first.y)
  equal(saw(round, 7.8, { capture = true }, "charging"), false, "a Capture on cracks")
  equal(saw(round, 2.5, { capture = true }, "captured"), true, "a Capture once they mended")
end

tests["a Form partly on cracks captures its other Cells"] = function()
  local round, boss = boss_round(12, 5)
  boss.roam_left = math.huge
  round:stomp()
  round.wave = nil
  boss.x, boss.from_x = 1, 1
  stand(round, 11, 6, 2)
  equal(saw(round, 2, { capture = true }, "captured"), true, "captured")
  equal(round.board:owns(11, 6), true, "the Cell beside the cracks")
  equal(round.board:owns(12, 6), false, "the cracked one")
end

tests["Cells you had all filled don't crack, whether the Stomp hurt or not"] = function()
  for _, armor in ipairs({ 0, 1 }) do
    local round, boss = boss_round()
    round.board.armor = armor
    own(round, boss:cells())
    round:stomp()
    equal(next(round.board.cracks), nil, "cracks with the armor at " .. armor)
  end
end

tests["the Stomper leaves cracked Cells alone while there is another choice"] = function()
  local round, boss = boss_round()
  own_first(round, 80)
  round.board:crack(cells_of_area(1, 1))
  boss.heard = { x = 5, y = 2 }
  until_mood(round, "aloft")
  for _, cell in ipairs(boss:cells()) do
    equal(round.board:is_cracked(cell.x, cell.y), false, "cracked under its shadow")
  end
end

tests["a Boss that is destroyed can hide its Door later"] = function()
  local round, boss = boss_round()
  local wait = 1
  boss.update = function(_, dt)
    wait = wait - dt
    if wait <= 0 and not round.board.door then round:hide_door_under({ { x = 15, y = 3 } }) end
  end
  round:destroy_boss()
  run(round, 0.5)
  equal(round.calm, true, "calm at once")
  equal(round.board.door, nil, "Door at once")
  run(round, 1)
  equal(round.board.door.x .. "," .. round.board.door.y, "15,3", "Door in the end")
end

tests["the cracks mend when the Stomper is destroyed"] = function()
  local round, boss = boss_round()
  round:stomp()
  boss.toughness = 1
  own(round, boss:cells())
  round.board:crack(cells_of_area(1, 1))
  round:stomp()
  equal(round.calm, true, "destroyed")
  equal(next(round.board.cracks), nil, "cracks left")
end

tests["a Stomp wipes a Capture under way in its Cells"] = function()
  local round = boss_round()
  round.board:capture({ { x = 9, y = 5 } }, 0.9)
  round:stomp()
  equal(round.board:capture_progress(9, 5), 0, "progress")
end

tests["under a Stomp you lose a Life unless your whole body is on your Ground, and are pushed out"] = function()
  for _, case in ipairs({ { true, 3 }, { false, 2 } }) do
    local round, boss = boss_round()
    boss.mood = "aloft"
    stand(round, 9, 5)
    round.players[1].shields = 1
    if case[1] then own(round, { { x = 9, y = 5 } }) end
    round:stomp()
    equal(round.lives, case[2], "lives")
    equal(round:is_under_boss(round.players[1]), false, "under it afterwards")
  end
  local round, boss = boss_round()
  boss.mood = "aloft"
  stand(round, 11, 5, 2) -- one Cell of the Line sticks out
  own(round, { { x = 11, y = 5 } })
  round:stomp()
  equal(round.lives, 2, "lives of a Line that was only half on its Ground")
end

tests["walking into the Stomper costs a Life and never gets you under it"] = function()
  for size = Forms.DOT, Forms.SQUARE do
    local round = boss_round()
    stand(round, 5, 5, size)
    round.players[1].shields = 1
    equal(saw(round, 1, { move_x = 1 }, "lost_life"), true, Forms.name(size) .. " loses a Life")
    stand(round, 5, 5, size)
    round.players[1].invulnerable = math.huge
    for _ = 1, 60 do
      round:update(DT, intent({ move_x = 1 }))
      equal(round:is_under_boss(round.players[1]), false, Forms.name(size) .. " under it")
    end
  end
end

-- A missed Stomp from cell (8, 4), and then all of its Shockwave. Returns your Lives.
local function lives_after_wave(round)
  round:stomp()
  round.boss.mood, round.boss.wait = "landing", math.huge
  run(round, 2.5)
  equal(round.wave, nil, "Shockwave left")
  return round.lives
end

tests["the Shockwave of a missed Stomp costs a Life in the Stomper's rows and columns, also on your Ground"] = function()
  local cases = {
    { 1, 5, false, 2 }, { 18, 7, false, 2 }, { 9, 1, false, 2 }, { 11, 10, false, 2 },
    { 16, 5, true, 2 }, { 16, 3, false, 3 }, { 16, 8, false, 3 }, { 7, 2, false, 3 }, { 12, 9, false, 3 },
  }
  for _, case in ipairs(cases) do
    local x, y, owned, lives = table.unpack(case)
    local round = boss_round()
    own(round, { { x = 13, y = 5 } }) -- your Ground doesn't stop it
    stand(round, x, y)
    round.players[1].shields = 1
    if owned then own(round, { { x = x, y = y } }) end
    equal(lives_after_wave(round), lives, "Lives at " .. x .. "," .. y)
    equal(owned_at(round, { { x = 13, y = 5 } }), 1, "a Cell of yours that it crossed")
  end
end

tests["your Ground under a missed Stomp saves you from it, but not from its Shockwave"] = function()
  local round, boss = boss_round()
  boss.mood = "aloft"
  stand(round, 9, 5)
  own(round, { { x = 9, y = 5 } })
  round:stomp()
  equal(round.lives, 3, "Lives after the Stomp")
  boss.mood, boss.wait = "landing", math.huge
  equal(saw(round, 0.5, {}, "lost_life"), true, "a Life lost once pushed out")
end

tests["a Stomp you filled sends out no Shockwave, whether it hurt or not"] = function()
  for _, armor in ipairs({ 0, 1 }) do
    local round, boss = boss_round()
    round.board.armor = armor
    stand(round, 16, 5)
    own(round, boss:cells())
    round:stomp()
    equal(round.wave, nil, "Shockwave with the armor at " .. armor)
  end
end

tests["the Shockwave can be outrun, and stepping into its front hurts"] = function()
  local round = boss_round()
  stand(round, 16, 4)
  round:stomp()
  run(round, 0.3, { move_y = -1 })
  equal(lives_after_wave(round), 3, "Lives after leaving its path")
  round = boss_round()
  stand(round, 18, 5)
  round:stomp()
  equal(saw(round, 1, { move_x = -1 }, "lost_life"), true, "a Life lost by running at it")
end

tests["one Stomp never costs two Lives"] = function()
  local round, boss = boss_round(3, 1) -- the first Cell is in the path of its Shockwave
  boss.mood = "aloft"
  stand(round, 4, 2)
  round:stomp()
  equal(round.lives, 2, "Lives after the Stomp")
  round.players[1].invulnerable = 0
  boss.mood, boss.wait = "landing", math.huge
  run(round, 2.5)
  equal(round.lives, 2, "Lives after its Shockwave")
end

tests["Hunters and Dashers still take a Shield first on the Boss's Board"] = function()
  local round = boss_round()
  stand(round, 3, 9)
  round.players[1].shields = 1
  add_hunter(round, 2.5, 8.5)
  round:update(DT, intent())
  equal(round.players[1].shields .. "," .. round.lives, "0,3", "Shields and Lives")
end

tests["when the Boss takes a Life, the screen says with what"] = function()
  local function texts(round, seconds)
    local juice, said = Feedback.new(), {}
    for _ = 1, util.round(seconds / DT) do
      round:update(DT, intent({ move_x = round.walks and 1 or 0 }))
      Feedback.update(juice, round, DT)
      for _, float in ipairs(juice.floats) do said[float.text] = true end
    end
    return said
  end
  for text, spot in pairs({ ["STOMPED! -1 LIFE"] = { 9, 5 }, ["SHOCKWAVE! -1 LIFE"] = { 16, 5 } }) do
    local round, boss = boss_round()
    boss.mood, boss.wait = "aloft", 0.01
    stand(round, spot[1], spot[2])
    equal(texts(round, 2)[text], true, text)
  end
  local round = boss_round()
  round.walks = true
  stand(round, 5, 5)
  equal(texts(round, 1)["TOUCHED IT! -1 LIFE"], true, "by touch")
end

tests["you are told to spend your Shards once the Door is found, but not after the Boss or for two"] = function()
  local function is_told(definition, shards, player_count)
    local round, juice = Round.new(definition, player_count), Feedback.new()
    round.spawn_wait, round.calm = math.huge, true
    for _ = 1, shards do round.players[1].bar:advance() end
    round.board:hide_door(function(x, y) return x == 9 and y == 9 end)
    round.board:claim(9, 9)
    round:update(DT, intent(), intent())
    Feedback.update(juice, round, DT)
    return juice.hinted.spend or false
  end
  equal(is_told(Boards[1], 1), true, "with a Shard")
  equal(is_told(Boards[1], 0), false, "with none")
  equal(is_told(Boards[3], 1), false, "on the last Board")
  equal(is_told(Boards[1], 1, 2), false, "for two, who keep nothing")
end

tests["being pushed off by the Stomper never Crushes a Dasher"] = function()
  local round = boss_round(8, 1)
  round.boss.mood = "aloft"
  stand(round, 8, 1)
  own(round, { { x = 8, y = 1 }, { x = 7, y = 1 } })
  add_dasher(round, 7, 1).mood = "resting"
  round:stomp()
  equal(saw(round, 0.3, {}, "crushed"), false, "crushed")
end

tests["the Stomper hops one Cell at a time, on the Board, never onto you or a Dasher"] = function()
  local round, boss = boss_round()
  boss.wait = 0
  local dasher = add_dasher(round, 13, 5)
  local hops = 0
  for i = 1, 60 * 60 do
    boss.roam_left = 100
    -- You keep getting in its way.
    if i % 90 == 0 and not round:is_under_boss(round.players[1]) then
      local x, y = boss:cells_centre()
      local ahead = Tuning.stomper_side / 2 + 0.5
      stand(round, util.clamp(math.ceil(x + ahead * boss.dx), 1, 18), util.clamp(math.ceil(y + ahead * boss.dy), 1, 10))
    end
    local x, y = boss.x, boss.y
    round.players[1].invulnerable = 1
    round:update(DT, intent())
    local moved = math.abs(boss.x - x) + math.abs(boss.y - y)
    if moved > 0 then
      hops = hops + 1
      equal(moved, 1, "length of a hop")
      equal(round:is_under_boss(round.players[1]), false, "you are under it")
      for _, cell in ipairs(boss:cells()) do
        equal(round.board:has(cell.x, cell.y), true, "on the board")
        equal(dasher:is_in_cell(cell.x, cell.y), false, "onto the Dasher")
      end
    end
  end
  equal(hops > 40, true, "it keeps hopping")
end

tests["small hops leave your Ground alone"] = function()
  local round, boss = boss_round()
  own_first(round, 180)
  boss.wait = 0
  run(round, 2.5)
  equal(boss.mood, "roaming", "mood")
  equal(round.board.owned_count, 180, "cells owned")
end

tests["the Stomper goes for the Noise it hears, but not onto a finished area"] = function()
  local round, boss = boss_round()
  own(round, cells_of_area(3, 1))
  round.board:erase({ { x = 6, y = 4 } }) -- the last Cell is in a corner of the area
  own(round, { { x = 15, y = 9 }, { x = 16, y = 9 } })
  stand(round, 6, 4)
  run(round, 1.7, { capture = true })
  equal(round.board:owns(6, 4), true, "last Cell captured")
  until_mood(round, "aloft")
  equal(boss:covers(6, 4), true, "its shadow is on the Noise")
  equal(owned_at(round, boss:cells()), 12, "Cells of yours under it")
  run(round, 3.4)
  equal(boss.toughness, 3, "toughness")
end

tests["the Stomper lands on Cells that are all yours only if you fill them in time or own it all"] = function()
  for _ = 1, 20 do
    local round, boss = boss_round()
    own_first(round, 18 * 6)
    boss.heard = { x = 4.5, y = 2.5 } -- finished all around
    until_mood(round, "aloft")
    local owned = owned_at(round, boss:cells())
    equal(owned > 0 and owned < #boss:cells(), true, "partly your Ground")
  end
  local round, boss = boss_round()
  own(round, boss:cells())
  round.board:erase({ { x = 9, y = 5 } })
  boss.heard = { x = 8.5, y = 4.5 }
  until_mood(round, "aloft")
  equal(boss.x .. "," .. boss.y, "8,4", "cell of its shadow")
  own(round, boss:cells())
  until_mood(round, "landing")
  equal(boss.toughness, 2, "toughness once you filled the gap")
  round, boss = boss_round()
  own_first(round, 180)
  until_mood(round, "landing")
  equal(boss.toughness, 2, "toughness when you own it all")
end

tests["the Stomper's shadow avoids an area you finish while it leaps, or are about to finish"] = function()
  local round, boss = boss_round()
  own(round, cells_of_area(4, 1))
  round.board:erase({ { x = 5, y = 2 } })
  boss.heard = { x = 4.5, y = 1.5 }
  until_mood(round, "leaping")
  equal(boss.target_x .. "," .. boss.target_y, "4,1", "where it means to land")
  round.board:claim(5, 2)
  until_mood(round, "aloft")
  equal(owned_at(round, boss:cells()) < #boss:cells(), true, "not on the area finished meanwhile")

  round, boss = boss_round()
  own(round, cells_of_area(4, 1))
  round.board:erase({ { x = 5, y = 2 } })
  boss.heard = { x = 4.5, y = 1.5 }
  stand(round, 5, 2)
  boss.roam_left = 0.1
  until_mood(round, "aloft", { capture = true })
  equal(boss.x == 4 and boss.y == 1, false, "on the area under way")
end

tests["without Noise the Stomper goes for your Ground, wherever that is"] = function()
  for _ = 1, 20 do
    local round, boss = boss_round()
    stand(round, 1, 10)
    round.board:erase({ { x = 1, y = 1 } })
    own(round, { { x = 16, y = 8 } })
    until_mood(round, "aloft")
    equal(boss:covers(16, 8), true, "its shadow is on your Ground")
  end
  local round, boss = boss_round()
  round.board:erase({ { x = 1, y = 1 } })
  stand(round, 14, 9)
  until_mood(round, "aloft")
  equal(boss:covers(14, 9), true, "its shadow is on you when you own nothing")
end

tests["a Noise too far away doesn't reach the Stomper"] = function()
  local round, boss = boss_round(14, 4)
  stand(round, 2, 5)
  run(round, 1, { capture = true })
  equal(boss.heard, nil, "heard")
end

tests["the shadow stays where it is while you move"] = function()
  local round, boss = boss_round()
  until_mood(round, "aloft")
  local x, y = boss.x, boss.y
  until_mood(round, "landing", { move_x = 1, capture = true })
  equal(boss.x .. "," .. boss.y, x .. "," .. y, "cell it lands on")
end

tests["a shot Stuns the Stomper once between two Stomps, longer with each Rank"] = function()
  for rank = 1, 3 do
    local round, boss = boss_round()
    stand(round, 5, 5)
    round.players[1].ranks.laser = rank
    round.players[1].invulnerable = math.huge
    local left
    equal(saw(round, 1, { aim_x = 1 }, "stunned"), true, "stunned at Rank " .. rank)
    left = boss.roam_left
    run(round, rank - 0.1, { aim_x = 1 })
    equal(boss.mood, "stunned", "mood near the end at Rank " .. rank)
    equal(boss.roam_left, left, "time to its next Stomp")
    run(round, 0.2, { aim_x = 1 })
    equal(boss.mood, "roaming", "mood after it at Rank " .. rank)
    equal(saw(round, 1, { aim_x = 1 }, "deflected"), true, "a later shot does nothing")
    equal(boss.toughness, 3, "toughness")
    until_mood(round, "landing")
    equal(boss.was_stunned, false, "can be stunned again after a Stomp")
  end
end

tests["shots pass under the Stomper while it is in the air"] = function()
  local round, boss = boss_round()
  boss.mood = "aloft"
  boss.wait = 10
  stand(round, 5, 5)
  round.players[1].ranks.laser = 1
  run(round, 1, { aim_x = 1 })
  equal(boss.mood, "aloft", "mood")
end

tests["a Stomp spares the Hunters it lands on, because they fly"] = function()
  local round, boss = boss_round()
  boss.mood = "aloft"
  local hunter, dasher = add_hunter(round, 8.5, 4.5), add_dasher(round, 11, 7)
  round:stomp()
  equal(dasher.dead, true, "the Dasher destroyed")
  equal(#round.monsters, 1, "Monsters left")
  equal(round.monsters[1], hunter, "the one left")
end

tests["a Stomp destroys Dashers below, and those on their way there stay out"] = function()
  local round, boss = boss_round()
  boss.mood = "aloft"
  local below, coming = add_dasher(round, 9, 5), add_dasher(round, 3, 5)
  coming.goal_x, coming.mood = 17.5, "dashing"
  round:stomp()
  boss.mood = "stunned"
  boss.wait = math.huge
  equal(below.dead, true, "the one below")
  equal(#round.monsters, 1, "Monsters left")
  for _ = 1, 120 do
    round:update(DT, intent())
    for _, cell in ipairs(boss:cells()) do equal(coming:is_in_cell(cell.x, cell.y), false, "under it") end
  end
end

tests["a dash ends at the Stomper"] = function()
  local round = boss_round()
  local dasher = add_dasher(round, 3, 5)
  local x, y = dasher:dash_end(round)
  equal(x .. "," .. y, "6.5,4.5", "where it ends")
end

tests["the Stomper keeps its damage when you lose a Life, and your first Cell is yours again"] = function()
  local round, boss = boss_round()
  own(round, boss:cells())
  round:stomp()
  round.board:erase({ { x = 1, y = 1 } })
  own(round, { { x = 15, y = 9 } })
  stand(round, 6, 5)
  round.players[1].invulnerable = 0
  equal(saw(round, 1, { move_x = 1 }, "lost_life"), true, "a Life lost")
  equal(cell_of(round.players[1]), "1,1", "cell")
  equal(round.board:owns(1, 1), true, "first Cell")
  equal(round.board:owns(15, 9), true, "the rest of your Ground")
  equal(boss.toughness, 2, "toughness")
end

tests["the third Stomp on your Ground destroys the Boss, and its Door is where it fell"] = function()
  local round, boss = boss_round()
  add_dasher(round, 3, 9)
  add_hunter(round, 14.5, 1.5)
  own_first(round, 180)
  round:update(DT, intent())
  equal(round.outcome, nil, "outcome when you own it all")
  for _ = 1, 2 do
    own(round, boss:cells())
    round:stomp()
  end
  equal(round.calm, false, "calm after two")
  equal(round.board.door, nil, "Door after two")
  own(round, boss:cells())
  boss.mood = "aloft"
  boss.wait = 0
  stand(round, 7, 5, 2) -- half under it, and not Safe
  round.board:erase({ { x = 7, y = 5 }, { x = 17, y = 9 } })
  round:warn_of_monster(Dasher)
  equal(#round.warnings, 1, "arrivals announced")
  round:update(DT, intent())
  equal(round.boss.mood, "destroyed", "mood")
  equal(round.players[1].size, 2, "size")
  equal(#round.monsters + #round.warnings, 0, "Monsters left")
  local door = round.board.door
  equal(boss:covers(door.x, door.y), true, "Door in the crater")
  round.spawn_wait = 0
  run(round, 130)
  equal(#round.monsters + #round.warnings, 0, "Monsters after it")
  equal(#round.ghosts, 0, "Ghost")
  equal(round.players[1].size, 2, "size after a while")
  equal(round.outcome, nil, "outcome before you leave")
  leave(round)
  equal(round.outcome, "cleared", "outcome")
end

tests["the shadow always leaves any Form time for one Capture"] = function()
  equal(#Tuning.stomper_shadow, Tuning.stomper_toughness, "shadow times")
  for _, time in ipairs(Tuning.stomper_shadow) do
    for size = Forms.DOT, Forms.SQUARE do
      equal(time > Tuning.capture_seconds(size, 0), true, "longer than the Capture of a " .. Forms.name(size))
    end
  end
end

-- A round at the Goal, with you on (2, 2) and the Door on (x, y), not found yet.
local function door_round(x, y, definition)
  local round = Round.new(definition or Boards[1])
  round.spawn_wait = math.huge
  round.board.shards = {}
  own_first(round, round.board.floor_count * 6 // 10)
  stand(round, 2, 2)
  round:update(DT, intent())
  round.board.door = { x = x, y = y }
  return round
end

-- The detail of the first event of that name, while you hold still.
local function detail_of(round, seconds, changes, name)
  for _ = 1, util.round(seconds / DT) do
    round:update(DT, intent(changes))
    for _, event in ipairs(round.events) do
      if event.name == name then return event.detail end
    end
  end
end

tests["the Door hides on floor that isn't yours, away from you"] = function()
  for _, definition in ipairs({ Boards[1], PIT_BOARD }) do
    for seed = 1, 40 do
      math.randomseed(seed)
      local round = Round.new(definition)
      own_first(round, 107 * round.board.floor_count // 180)
      stand(round, 9, 8, 5)
      round:update(DT, intent())
      equal(round.board.door, nil, "Door before the Goal")
      own_first(round, 110)
      round:update(DT, intent())
      local door = round.board.door
      equal(round.board:has_floor(door.x, door.y), true, "floor")
      equal(round.board:owns(door.x, door.y), false, "yours")
      equal(util.vec_dist(door, { x = 9, y = 8 }) >= 4, true, "4 Cells away")
    end
  end
end

tests["with nothing far enough left, the Door hides nearby"] = function()
  local round = quiet_round()
  own_first(round, 179)
  stand(round, 17, 10)
  round:update(DT, intent())
  equal(round.board.door.x .. "," .. round.board.door.y, "18,10", "Door")
end

tests["each Capture tells how close the Door is, from its nearest Cell"] = function()
  for _, case in ipairs({ { 1, 1, "cold" }, { 12, 1, "warm" }, { 15, 1, "hot" }, { 11, 1, "cold" }, { 11, 5, "warm" } }) do
    local round = door_round(18, 9)
    stand(round, case[1], 9, case[2])
    equal(detail_of(round, 2.5, { capture = true }, "searched").warmth, case[3], "column " .. case[1])
  end
end

tests["the Capture that reaches the Goal gives the first reading"] = function()
  local round = quiet_round()
  own_first(round, 107)
  stand(round, 1, 10)
  equal(detail_of(round, 2, { capture = true }, "searched") ~= nil, true, "a reading")
end

-- A Round with everything captured and nothing else around.
local function empty_round(definition)
  local round = Round.new(definition)
  round.monsters, round.boss, round.spawn_wait = {}, nil, 1e9
  own_first(round, 180)
  return round
end

-- Does a whole press there leave that Round? It can be asked again for other spots, as nothing else of it changes.
local function can_leave_from(round, size, spot, door_x, door_y)
  round.outcome = nil
  round.board.door = { x = door_x, y = door_y }
  stand(round, spot.x, spot.y, size)
  round.players[1].rotation = spot.rotation
  round.players[1].has_let_go, round.players[1].leaving = true, 0.99
  round:update_leaving(DT, round.players[1], intent({ capture = true }), false)
  return round.outcome == "cleared"
end

tests["any part of any Form finds the Door, and the Shard under it"] = function()
  for size = Forms.DOT, Forms.SQUARE do
    for i in ipairs(Forms.cells(size, 0, 9, 9)) do
      local cell = Forms.cells(size, 0, 9, 9)[i]
      local round = door_round(cell.x, cell.y)
      round.board.owned, round.board.owned_count = {}, 0
      round.board.shards[round.board:index(cell.x, cell.y)] = true
      stand(round, 9, 9, size)
      run(round, 2.5, { capture = true })
      equal(round.board:is_door_found(), true, Forms.name(size) .. " finds it")
      equal(round.players[1].bar.lit ~= nil and round.players[1].bar.lit > 0, true, "Shard")
      equal(round.outcome, nil, "outcome while the button is still held")
    end
  end
end

tests["you leave with a new press, held on the Door"] = function()
  local round = door_round(9, 9)
  stand(round, 9, 9)
  run(round, 5, { capture = true })
  equal(round.outcome, nil, "outcome of one long press")
  run(round, 0.1)
  run(round, 0.8, { capture = true })
  equal(round.outcome, nil, "outcome of a short press")
  run(round, 0.1)
  run(round, 0.8, { capture = true })
  equal(round.outcome, nil, "outcome of a second one: nothing was kept")
  equal(round.players[1]:noise(), 0, "Noise")
  run(round, 0.3, { capture = true })
  equal(round.outcome, "cleared", "outcome of a whole press")
end

tests["what is left to capture goes before leaving"] = function()
  local round = door_round(9, 9)
  round.board:claim(9, 9)
  stand(round, 9, 9, 2)
  run(round, 0.1)
  run(round, 3, { capture = true })
  equal(round.board:owns(10, 9), true, "the Cell beside the Door")
  equal(round.outcome, nil, "outcome of the press that captured it")
  run(round, 0.1)
  run(round, 1.1, { capture = true })
  equal(round.outcome, "cleared", "outcome of the next")
end

tests["you can't leave from beside the Door"] = function()
  local round = door_round(9, 9)
  round.board:claim(9, 9)
  round.board:claim(10, 9)
  stand(round, 10, 9)
  run(round, 2, { capture = true })
  equal(round.outcome, nil, "outcome")
end

tests["any Form can walk to a Door on any Cell and leave, whatever the Board"] = function()
  local STEPS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
  for place, definition in ipairs(every_board) do
    for size = Forms.DOT, Forms.SQUARE do
      local round = Round.new(definition)
      local board, player = round.board, round.players[1]
      local to_leave = empty_round(definition)
      -- Walk and turn everywhere, and note a spot from which each Cell is covered.
      local spots, seen, queue = {}, {}, {}
      local function arrive()
        local key = board:index(player.x, player.y) .. "/" .. player.rotation
        if seen[key] then return end
        seen[key] = true
        local spot = { x = player.x, y = player.y, rotation = player.rotation }
        table.insert(queue, spot)
        for _, cell in ipairs(player:cells()) do spots[board:index(cell.x, cell.y)] = spot end
      end
      local start = { x = round.players[1].start_x, y = round.players[1].start_y }
      stand(round, start.x, start.y, size)
      player.obstacle = nil -- a Boss has left when there is a Door
      player.x, player.y, player.rotation = Forms.fit(board, size, 0, start.x, start.y)
      arrive()
      for _, spot in ipairs(queue) do
        for _, step in ipairs(STEPS) do
          player:stand_at(spot.x, spot.y)
          player.rotation = spot.rotation
          if player:start_step(board, step[1], step[2]) then arrive() end
        end
        player:stand_at(spot.x, spot.y)
        if player:turn(board, 1) then arrive() end
      end
      for y = 1, Board.ROWS do
        for x = 1, Board.COLS do
          if board:has_floor(x, y) then
            local what = Forms.name(size) .. " at " .. x .. "," .. y .. " of Board " .. place
            local spot = spots[board:index(x, y)]
            if not spot then error("out of reach: " .. what) end
            equal(can_leave_from(to_leave, size, spot, x, y), true, what)
          end
        end
      end
    end
  end
end

tests["a step, a shot or a Hit stops you from leaving"] = function()
  local function halfway()
    local round = door_round(9, 9)
    round.board:claim(9, 9)
    stand(round, 9, 9)
    run(round, 0.5, { capture = true })
    equal(round.players[1].leaving > 0, true, "leaving")
    return round
  end
  local round = halfway()
  run(round, DT, { capture = true, move_x = 1 })
  equal(round.players[1].leaving, 0, "leaving after a step")
  round = halfway()
  round.players[1].ranks.laser = 1
  run(round, DT, { capture = true, aim_x = 1 })
  equal(round.players[1].leaving, 0, "leaving after a shot")
  round = halfway()
  round:hurt_player(round.players[1])
  equal(round.players[1].leaving, 0, "leaving after a Hit")
end

tests["you can capture everything for more Shards, and still leave"] = function()
  local round = door_round(9, 9)
  local before = round.players[1].bar.lit or 0
  for y = 1, 10 do
    for x = 1, 18 do
      if not round.board:owns(x, y) then
        stand(round, x, y)
        round.players[1].ranks.capture = 3
        run(round, 0.7, { capture = true })
      end
    end
  end
  equal(round.board:share(), 1, "Share")
  equal(round.players[1].bar.lit ~= before, true, "Shards collected")
  round.ghosts, round.overtime = {}, 0
  leave(round)
  equal(round.outcome, "cleared", "outcome")
end

tests["after the Goal one more Monster can come every so often, up to four"] = function()
  local round = door_round(18, 10)
  for _, case in ipairs({ { 0, 4, 3 }, { 0.9, 4, 3 }, { 1.1, 5, 3 }, { 2.1, 5, 4 }, { 3.1, 6, 4 }, { 4.1, 6, 5 }, { 5.8, 6, 5 } }) do
    round.overtime = case[1] * Tuning.extra_interval
    equal(round:most_of(1), case[2], "Dashers after " .. case[1] .. " intervals")
    equal(round:most_of(2), case[3], "Hunters after " .. case[1] .. " intervals")
  end
  round.board.door, round.overtime = nil, nil
  equal(round:most_of(1) .. "," .. round:most_of(2), "4,3", "without the Goal")
end

tests["World 1 shares its extra Monsters out over Dashers and Hunters, Dashers first"] = function()
  local most = { { "4,3", "5,3", "5,4", "6,4", "6,5" }, { "5,4", "6,4", "6,5", "7,5", "7,6" } }
  for place, by_extra in ipairs(most) do
    local round = door_round(18, 10, Boards[place])
    for extra = 0, 4 do
      round.overtime = (extra + 0.1) * Tuning.extra_interval
      equal(("%d,%d"):format(round:most_of(1), round:most_of(2)), by_extra[extra + 1], "board " .. place .. " with " .. extra .. " extra")
    end
    -- And nothing else comes, however long you wait.
    round.players[1].invulnerable, round.spawn_wait = math.huge, 0
    for _ = 1, 40 / DT do
      round.overtime = 4 * Tuning.extra_interval
      round:update(DT, intent())
    end
    equal(count_monsters(round), by_extra[5], "Monsters on board " .. place .. " in the end")
  end
end

tests["exploder: it comes on the second Board of World 2 and not on the first, and takes its turn after the Goal"] = function()
  for place, expected in ipairs({ "5,4 5,4,2", "6,4 6,4,2", "6,5 6,5,2", "7,5 6,5,3", "7,6 7,5,3" }) do
    local counts = {}
    for i, definition in ipairs({ World2[1], World2[2] }) do
      local round, most = door_round(18, 10, definition), {}
      round.overtime = (place - 0.9) * Tuning.extra_interval
      for kind = 1, #round.kinds do most[kind] = ("%d"):format(round:most_of(kind)) end
      counts[i] = table.concat(most, ",")
    end
    equal(table.concat(counts, " "), expected, "the most of each kind with " .. place - 1 .. " extra")
  end
end

tests["the Ghost comes some time after the Goal, found or not, with a warning"] = function()
  for _, found in ipairs({ false, true }) do
    local round = door_round(18, 10)
    if found then round.board:claim(18, 10) end
    round.board:claim(2, 2)
    equal(saw(round, (Tuning.ghost_times[1] - Tuning.hurry_lead) - 1, {}, "hurry"), false, "an early warning")
    equal(saw(round, 2, {}, "hurry"), true, "the warning")
    equal(#round.ghosts, 0, "Ghost before its time")
    equal(saw(round, Tuning.hurry_lead, {}, "ghost_came"), true, "Ghost")
    equal(round.ghosts[1].x .. "," .. round.ghosts[1].y, "17.5,9.5", "where it comes in")
  end
end

-- A round with the Ghost in it at (x, y), about to look for you.
local function ghost_round(x, y, definition)
  local round = door_round(18, 10, definition)
  round.overtime = Tuning.ghost_times[1]
  add_ghost(round, x, y)
  round.ghosts[1].wait = 0
  return round
end

tests["the Ghost never moves diagonally, pauses, and gets faster"] = function()
  local round = ghost_round(17.5, 9.5, PIT_BOARD)
  round.lives = 99
  local speeds, last_mood = {}, "pausing"
  for i = 1, 60 * 40 do
    -- Always somewhere else, across the pits and never reached.
    if i % 90 == 0 then stand(round, i % 180 == 0 and 2 or 16, i % 360 < 180 and 2 or 9) end
    round.players[1].invulnerable = 1
    local x, y = round.ghosts[1].x, round.ghosts[1].y
    round:update(DT, intent())
    local dx, dy = math.abs(round.ghosts[1].x - x), math.abs(round.ghosts[1].y - y)
    equal(dx == 0 or dy == 0, true, "along one axis")
    if round.ghosts[1].mood == "sliding" and last_mood == "sliding" then
      speeds[round.ghosts[1].slides] = math.max(speeds[round.ghosts[1].slides] or 0, dx + dy)
    end
    last_mood = round.ghosts[1].mood
  end
  equal(#speeds > 8, true, "slides")
  for i = 2, #speeds do equal(speeds[i] > speeds[i - 1], true, "faster on slide " .. i) end
end

tests["the Ghost goes where you were, not where you are"] = function()
  local round = ghost_round(17.5, 1.5)
  round:update(DT, intent())
  stand(round, 9, 9)
  while round.ghosts[1].mood == "sliding" do round:update(DT, intent()) end
  equal(round.ghosts[1].x .. "," .. round.ghosts[1].y, "1.5,1.5", "where it stops")
end

tests["the Ghost takes a Life on your own Ground, whatever you have"] = function()
  local round = ghost_round(9.5, 1.5)
  stand(round, 5, 2, Forms.SQUARE)
  round.players[1].shields = 4
  equal(round.players[1]:is_hidden(round.board), true, "Hidden")
  local door = round.board.door
  equal(saw(round, 5, {}, "lost_life"), true, "a lost Life")
  equal(round.lives, 2, "Lives")
  equal(round.players[1].size, Forms.DOT, "size")
  equal(round.players[1].shields, 0, "Shields")
  equal(#round.ghosts, 0, "Ghost after it")
  equal(round.overtime < 1, true, "the clock starts again")
  equal(round.board.door, door, "the Door stays")
end

-- Seconds until the Round tells of `name`, while you stand still on your Ground.
local function seconds_until(round, name)
  for i = 1, util.round(100 / DT) do
    if saw(round, DT, {}, name) then return util.round(i * DT) end
  end
end

tests["each Life the Ghost takes makes it come back sooner, with its warning, on that Board"] = function()
  local round = door_round(18, 10)
  round.lives = 9
  for visit, expected in ipairs({ 60, 30, 15, 15 }) do
    equal(seconds_until(round, "hurry"), expected - 10, "the warning before visit " .. visit)
    equal(seconds_until(round, "ghost_came"), 10, "from the warning to visit " .. visit)
    round.players[1].invulnerable = 0
    equal(saw(round, 20, {}, "lost_life"), true, "a lost Life")
    round.overtime = 0
  end
  equal(door_round(18, 10):ghost_time(), 60, "on another Board")
end

tests["a Life lost to anything else starts the Ghost's clock again as long as it was"] = function()
  local round = door_round(18, 10)
  round.ghost_lives, round.overtime = 1, 25
  round:hurt_player(round.players[1], nil, "hunter")
  equal(round.lives, 2, "Lives")
  equal(round.overtime, 0, "the clock")
  equal(round:ghost_time(), 30, "until the Ghost")
end

tests["the Ghost can't hurt you while you are Invulnerable, and nothing stops it"] = function()
  local round = ghost_round(3.5, 1.5)
  round.players[1].invulnerable = 1.4
  round.players[1].ranks.laser = 1
  run(round, 1.3, { aim_x = 1 })
  equal(round.lives, 3, "Lives while Invulnerable")
  equal(#round.ghosts, 1, "Ghost after your shots")
  run(round, 0.3)
  equal(round.lives, 2, "Lives after")
end

-- Hold until a Capture finishes.
local function finish_capture(round)
  if not saw(round, 3, { capture = true }, "captured") then error("no Capture finished", 2) end
end

tests["score: a Capture gives 10 Points for each new Cell"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  finish_capture(round)
  equal(round.points, 10, "Points of a Dot on a new Cell")
  stand(round, 6, 5, 2)
  own(round, { { x = 7, y = 5 } })
  finish_capture(round)
  equal(round.points, 20, "Points once a Line took one new Cell and one of yours")
end

tests["score: a Cell gives Points once per Board, even if you lose it"] = function()
  local round = quiet_round()
  stand(round, 5, 5)
  finish_capture(round)
  round.board:erase({ { x = 5, y = 5 }, { x = 1, y = 1 } })
  finish_capture(round)
  equal(round.points, 10, "Points after taking it back")
  stand(round, 1, 1)
  finish_capture(round)
  equal(round.points, 10, "Points after taking back the Cell you started on")
end

tests["score: a Capture while a Monster is after you is Daring and gives double"] = function()
  local cases = {
    { add_hunter, "roaming", 10 }, { add_hunter, "curious", 10 }, { add_hunter, "angry", 20 },
    { add_dasher, "roaming", 10 }, { add_dasher, "lining_up", 20 }, { add_dasher, "aiming", 20 },
    { add_dasher, "dashing", 20 }, { add_dasher, "resting", 10 },
  }
  for _, case in ipairs(cases) do
    local round = quiet_round()
    stand(round, 3, 5)
    local monster = case[1](round, 17, 9)
    monster.mood = case[2]
    monster.update = function() end -- it stays as it is
    finish_capture(round)
    equal(round.points, case[3], "Points while a " .. monster.kind .. " is " .. case[2])
  end
end

tests["score: a Capture of only new Cells is Full and gives half as much again, but not for a Dot"] = function()
  for size, points in ipairs({ 10, 30, 45, 60, 135 }) do
    local round = quiet_round()
    stand(round, 9, 5, size)
    finish_capture(round)
    equal(round.points, points, "Points of a " .. Forms.name(size))
  end
  local round = pit_round()
  stand(round, 4, 3, 2) -- its other half leans over the pit
  finish_capture(round)
  equal(round.points, 15, "Points of a Line leaning over a pit")
end

tests["score: every Capture is Daring while the Ghost is there"] = function()
  local round = ghost_round(17.5, 9.5)
  round.ghosts[1].update = function() end -- it stays there
  stand(round, 14, 8)
  finish_capture(round)
  equal(round.points, 20, "Points of a Dot")
end

tests["score: a Cell past the Goal gives as much as any other"] = function()
  local round = door_round(18, 10)
  stand(round, 14, 8)
  finish_capture(round)
  equal(round.points, 10, "Points of a Dot")
end

tests["score: Daring and Full combine"] = function()
  local round = quiet_round()
  stand(round, 5, 5, 4)
  local hunter = add_hunter(round, 17, 9)
  hunter.mood, hunter.update = "angry", function() end
  finish_capture(round)
  equal(round.points, 120, "Points of a Zigzag")
end

-- A quiet round with your ground along the top wall, you below it, and a Dasher
-- against the wall above you. Stepping up crushes it.
local function crush_round()
  local round = quiet_round()
  for x = 1, Board.COLS do own(round, { { x = x, y = 1 }, { x = x, y = 2 } }) end
  stand(round, 9, 2)
  return round
end

local function crush(round, mood)
  stand(round, 9, 2)
  local dasher = add_dasher(round, 9, 1)
  dasher.mood, dasher.update = mood or "resting", function() end
  if not saw(round, 0.3, { move_y = -1 }, "crushed") then error("not crushed", 2) end
end

local function shoot(round)
  stand(round, 9, 2)
  round.players[1].ranks.laser = 1
  round.players[1].reload = 0
  local dasher = add_dasher(round, 11, 2)
  dasher.update = function() end
  if not saw(round, 1, { aim_x = 1 }, "killed") then error("not shot", 2) end
  round.shots = {}
end

tests["spree: each kill raises the Multiplier by one, a Crush by two, up to five"] = function()
  local round = crush_round()
  equal(round.spree.multiplier, 1, "at the start")
  shoot(round)
  equal(round.spree.multiplier, 2, "after a shot")
  crush(round)
  equal(round.spree.multiplier, 4, "after a Crush")
  crush(round)
  equal(round.spree.multiplier, 5, "after another")
end

tests["spree: a double Crush takes you from one to five"] = function()
  local round = crush_round()
  crush(round)
  crush(round)
  equal(round.spree.multiplier, 5, "Multiplier")
end

tests["spree: a Crush in the middle of a dash takes the Multiplier straight to five"] = function()
  local round = crush_round()
  crush(round, "dashing")
  equal(round.spree.multiplier, 5, "Multiplier")
end

tests["spree: a Dasher really dashing along a wall can be crushed for five"] = function()
  local round = crush_round()
  local dasher = add_dasher(round, 1, 1)
  dasher.mood, dasher.goal_x = "dashing", 17.5
  run(round, 0.52)
  saw(round, 0.3, { move_y = -1 }, "crushed")
  equal(round.spree.multiplier, 5, "Multiplier")
end

tests["spree: a Drop counts like a Crush, also in the middle of a dash"] = function()
  for mood, multiplier in pairs({ resting = 3, dashing = 5 }) do
    local round = pit_round()
    own(round, { { x = 3, y = 3 }, { x = 4, y = 3 } })
    stand(round, 3, 3)
    local dasher = add_dasher(round, 4, 3)
    dasher.mood, dasher.update = mood, function() end
    equal(saw(round, 0.3, { move_x = 1 }, "dropped"), true, "dropped")
    equal(round.spree.multiplier, multiplier, "Multiplier after dropping it " .. mood)
  end
end

tests["spree: the Multiplier multiplies the Points of a Capture"] = function()
  local round = crush_round()
  crush(round)
  stand(round, 9, 5)
  finish_capture(round)
  equal(round.points, 30, "Points of a Dot at three")
end

tests["spree: six seconds without a kill or new Cells cost one step, and the timer starts again"] = function()
  local round = crush_round()
  crush(round)
  run(round, 5.9)
  equal(round.spree.multiplier, 3, "after 5.9 s")
  run(round, 0.2)
  equal(round.spree.multiplier, 2, "after 6.1 s, Hidden all along")
  run(round, 5.8)
  equal(round.spree.multiplier, 2, "after 11.9 s")
  run(round, 0.2)
  equal(round.spree.multiplier, 1, "after 12.1 s")
  run(round, 7)
  equal(round.spree.multiplier, 1, "it goes no lower")
end

tests["spree: a kill or a Capture of new Cells refills the timer, one of old Cells doesn't"] = function()
  local round = crush_round()
  round.players[1].ranks.capture = 3 -- 0.6 s
  crush(round)
  crush(round)
  run(round, 5)
  crush(round) -- already at five
  run(round, 5)
  equal(round.spree.multiplier, 5, "5 s after a kill at five")
  stand(round, 9, 5)
  finish_capture(round)
  run(round, 5)
  equal(round.spree.multiplier, 5, "5 s after a Capture")
  round.board:erase({ { x = 9, y = 5 } })
  finish_capture(round)
  run(round, 1)
  equal(round.spree.multiplier, 4, "a Capture of a Cell that has paid didn't refill it")
end

tests["spree: any Hit ends it and takes no Points, also on a Shield"] = function()
  for _, case in ipairs({ { "a Shield", 2, 2 }, { "a Piece", 2, 0 }, { "a Life", 1, 0 } }) do
    local round = crush_round()
    stand(round, 9, 5)
    finish_capture(round)
    crush(round)
    stand(round, 9, 8, case[2])
    round.players[1].shields = case[3]
    add_hunter(round, 8.5, 7.5)
    round:update(DT, intent())
    equal(round.stats.hits, 1, "hits")
    equal(round.spree.multiplier, 1, "Multiplier after losing " .. case[1])
    equal(round.points, 10, "Points after losing " .. case[1])
  end
end

tests["score: a Stomp that hurts the Stomper gives as much as 16 Cells, times the Multiplier"] = function()
  local round, boss = boss_round()
  round:stomp()
  equal(round.points, 0, "Points of a Stomp on floor")
  own(round, boss:cells())
  round.board.armor = 1
  round:stomp()
  equal(round.points, 0, "Points while its armor is closed")
  round.board.armor = 0
  own(round, boss:cells())
  round:stomp()
  equal(round.points, 160, "Points of a Stomp that hurt it")
  own(round, boss:cells())
  add_dasher(round, 9, 5)
  round:stomp()
  equal(round.points, 320, "Points of the next one")
  equal(round.spree.multiplier, 2, "Multiplier after it landed on a Dasher")
  own(round, boss:cells())
  round:stomp()
  equal(round.points, 640, "Points of one at two")
end

tests["score: the Run adds up its Boards, and each starts at a Multiplier of one"] = function()
  local game = Run.new(1)
  equal(game:score(), 0, "Score of a new Run")
  game.round.points, game.round.spree.multiplier = 120, 4
  equal(game:score(), 120, "Score on board 1")
  clear(game)
  game:advance()
  equal(game.round.points, 0, "Points of board 2")
  equal(game.round.spree.multiplier, 1, "Multiplier on board 2")
  game.round.points = 30
  equal(game:score(), 150, "Score on board 2")
  lose(game)
  equal(game:score(), 150, "Score after losing the Run")
end

tests["score: buying on the Power Bar changes neither Points nor Multiplier"] = function()
  local round = crush_round()
  crush(round)
  round.players[1].bar:advance()
  round:update(DT, intent({ buy = true }))
  equal(round.players[1].size, 2, "size")
  equal(round.points .. "," .. round.spree.multiplier, "0,3", "Points and Multiplier")
end

tests["score: Cells you get for free give no Points later"] = function()
  local round = quiet_round()
  round.board:erase(round.players[1]:cells())
  finish_capture(round)
  equal(round.points, 0, "Points of the Cell you start on")
  round = boss_round()
  round.board:erase({ { x = 1, y = 1 } })
  stand(round, 17, 9)
  round.players[1].invulnerable = 0
  round:hurt_player(round.players[1])
  run(round, 2)
  round.board:erase({ { x = 1, y = 1 } })
  finish_capture(round)
  equal(round.points, 0, "Points of the Cell you start again on")
end

tests["score: a Capture you give up gives nothing and doesn't refill the timer"] = function()
  local round = crush_round()
  crush(round)
  stand(round, 9, 5)
  run(round, 5)
  run(round, 0.9, { capture = true })
  run(round, 0.2)
  equal(round.points .. "," .. round.spree.multiplier, "0,2", "Points and Multiplier")
end

tests["spree: it is announced when it rises, drops and ends, and not when it is at its highest"] = function()
  local round = crush_round()
  crush(round)
  equal(saw(round, 6.1, {}, "spree_down"), true, "a drop to two announced")
  equal(saw(round, 6.1, {}, "spree_over"), true, "its end announced")
  crush(round, "dashing")
  stand(round, 9, 2)
  local dasher = add_dasher(round, 9, 1)
  dasher.update = function() end
  equal(saw(round, 0.3, { move_y = -1 }, "spree_up"), false, "a rise past five announced")
  equal(round.monsters[1], nil, "Monsters left")
end

tests["spree: a Monster crushed as the Stomper lands on it counts once"] = function()
  local round = boss_round()
  add_dasher(round, 9, 5).dead = true -- it leaves the list at the end of the update
  round:stomp()
  equal(round.spree.multiplier, 1, "Multiplier")
end

tests["the time and the Hits of a Run add up over its Boards"] = function()
  local game = Run.new(1)
  game.round.stats.time, game.round.stats.hits = 60, 2
  game:advance()
  game.round.stats.time, game.round.stats.hits = 30, 1
  equal(game:totals().time, 90, "time")
  equal(game:totals().hits, 3, "Hits")
  equal(game.round.stats.hits, 1, "Hits of this Board")
end

tests["title: the name is written, then its letters are captured in turn"] = function()
  equal(Title.moment(0).written, 0, "letters at first")
  local seen, before = {}, nil
  local title = Title.new()
  for _ = 1, 40 / DT do
    Title.update(title, DT)
    local moment = Title.moment(title.time)
    if moment.is_loud and moment.letter ~= before then
      before = moment.letter
      seen[before] = true
    end
    for _, monster in ipairs(title.monsters) do
      equal(monster.at >= 0 and monster.at <= 320, true, "a Monster on the screen")
    end
  end
  for place = 1, 8 do equal(seen[place], true, "letter " .. place .. " captured") end
end

tests["victory: every form comes to the Door, waits and leaves"] = function()
  for _, width in ipairs({ 16, 32, 48 }) do
    equal(Victory.front(0, width) < 0, true, "off the screen at first")
    local waiting = Victory.front(1.5, width)
    equal(Victory.front(2.4, width), waiting, "its place while it waits")
    local last = Victory.front(Victory.GONE - DT, width)
    equal(last > waiting and last - width > 230, true, "in the light at the end")
    equal(Victory.front(Victory.GONE, width), nil, "gone")
  end
end

-- Which section of its song a row is in.
local function section_at(sections, row)
  for name, section in pairs(sections) do
    if row >= section.enter and row <= section.last then return name end
  end
end

tests["every song can be played, and has the sections the game asks for"] = function()
  for _, name in ipairs({ "title", "board", "stomper", "jingle_start", "jingle_board", "jingle_world", "jingle_over", "jingle_record" }) do
    song.compile(require("songs." .. name))
  end
  local board, stomper = Music.sections("board"), Music.sections("stomper")
  for _, name in ipairs({ "layer_1", "layer_2", "layer_3", "layer_4", "search", "hurry", "ghost" }) do
    equal(board[name] ~= nil, true, "board has " .. name)
  end
  equal(stomper.closed ~= nil and stomper.open ~= nil, true, "stomper has both")
  equal(stomper.open.enter < stomper.open.first, true, "the armor opens on a row of its own")
end

tests["the music loops in its section, and changes section on the next bar"] = function()
  local sections = {
    a = { enter = 0, first = 0, last = 3 },
    b = { enter = 4, first = 4, last = 7 },
    c = { enter = 8, first = 9, last = 10 },
  }
  for _, case in ipairs({
    { 0, "a", 1 }, { 3, "a", 0 }, -- on and around
    { 1, "b", 6 }, { 3, "b", 4 }, { 7, "a", 0 }, -- at the same bar
    { 2, "c", 8 }, { 8, "c", 9 }, { 10, "c", 9 }, -- in on its own row, once
    { 8, "a", 0 }, { 10, "a", 2 }, -- and out again
  }) do
    equal(Music.next_row(sections, case[1], case[2]), case[3], ("from row %d to %s"):format(case[1], case[2]))
  end
end

tests["whatever section is wanted, the song gets there and stays"] = function()
  for _, name in ipairs({ "board", "stomper" }) do
    local sections = Music.sections(name)
    for from in pairs(sections) do
      for to, target in pairs(sections) do
        local row = Music.next_row(sections, sections[from].last, to)
        for _ = 1, 10 do
          equal(section_at(sections, row), to, ("%s from %s"):format(name, from))
          row = Music.next_row(sections, row, to)
        end
        equal(row >= target.first, true, "past its way in")
      end
    end
  end
end

tests["the music of a board follows your share, then the clock after the goal"] = function()
  local round = Round.new(Boards[1])
  local share = 0
  round.board.share = function() return share end
  local function expect(section, what)
    local name, actual = Music.of(round)
    equal(name, "board", what)
    equal(actual, section, what)
  end
  for _, case in ipairs({ { 0, 1 }, { 0.19, 1 }, { 0.2, 2 }, { 0.4, 3 }, { 0.49, 3 }, { 0.5, 4 } }) do
    share = case[1]
    expect("layer_" .. case[2], "at a share of " .. share)
  end
  round.overtime = 0
  expect("search", "after the goal")
  round.overtime = (Tuning.ghost_times[1] - Tuning.hurry_lead)
  expect("hurry", "at the warning")
  round.ghosts = { {} }
  expect("ghost", "with the ghost")
  round.ghosts, round.overtime = {}, 0
  expect("search", "once it took a life")
end

tests["the Stomper has its own music until it is destroyed"] = function()
  local round = Round.new(Boards[3])
  local armored = true
  round.is_boss_armored = function() return armored end
  local name, section = Music.of(round)
  equal(name .. " " .. section, "stomper closed", "armor closed")
  armored = false
  name, section = Music.of(round)
  equal(name .. " " .. section, "stomper open", "armor open")
  round.calm = true
  name, section = Music.of(round)
  equal(name .. " " .. section, "board layer_1", "destroyed")
end

tests["two players start in opposite corners, and each does only what their own intent says"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  equal(#round.players, 2, "players")
  equal(cell_of(first), "1,1", "first start corner")
  equal(cell_of(second), "18,10", "second start corner")
  run(round, 0.5, { move_x = 1 }, { move_y = -1 })
  equal(first.x > 1 and first.y == 1, true, "the first went right")
  equal(second.x == 18 and second.y < 10, true, "the second went up")
  first.size, second.size = 2, 2
  round:update(DT, intent(), intent({ turn = 1 }))
  equal(first.rotation .. "," .. second.rotation, "0,1", "only the second turned")
end

tests["each of two players starts on a Cell of Ground"] = function()
  local round = quiet_round(2)
  equal(round.board.owned_count, 2, "Cells of Ground")
  for number, player in ipairs(round.players) do
    equal(player:is_safe(round.board), true, "player " .. number .. " is Safe")
  end
end

tests["a step into your Partner is refused, and nobody is shoved"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  first:place(5, 5)
  second:place(6, 5)
  run(round, 0.5, { move_x = 1, tap_x = 1 })
  equal(cell_of(first), "5,5", "the first, going right")
  equal(cell_of(second), "6,5", "the second")
  run(round, 0.5, {}, { move_x = -1 })
  equal(cell_of(second), "6,5", "the second, going left")
  second.size, second.rotation = 2, 1 -- a Line that also covers the Cell below
  first:place(5, 6)
  run(round, 0.5, { move_x = 1 })
  equal(cell_of(first), "5,6", "the first, beside the other Piece")
  run(round, 0.1, { move_x = 1, move_y = 1 })
  equal(cell_of(first), "5,7", "the first, sliding past on a diagonal")
end

-- Whose steps their Partner refused in this update: "1 goes 1,0" for each, in order.
local function blocked_steps(round)
  local steps = {}
  for _, event in ipairs(round.events) do
    if event.name == "blocked" then
      table.insert(steps, ("%d goes %d,%d"):format(event.player, event.detail.dx, event.detail.dy))
    end
  end
  return table.concat(steps, " and ")
end

tests["a step refused because of your Partner says whose it was, and which way"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  local function after(changes, partner_changes)
    round:update(DT, intent(changes), intent(partner_changes))
    return blocked_steps(round)
  end
  first:place(1, 5)
  second:place(2, 5)
  equal(after(), "", "standing still")
  equal(after({ move_x = 1 }), "1 goes 1,0", "the first")
  equal(after({ move_x = 1 }), "1 goes 1,0", "again, while they push")
  equal(after(nil, { move_x = -1 }), "2 goes -1,0", "the second")
  equal(after({ move_x = 1 }, { move_x = -1 }), "1 goes 1,0 and 2 goes -1,0", "both")
  equal(after({ move_x = -1 }), "", "the edge of the Board")
  equal(after({ move_x = 1, move_y = 1 }), "", "sliding past on a diagonal")
  first:place(1, 10)
  second:place(2, 10)
  equal(after({ move_x = 1, move_y = 1 }), "1 goes 1,0", "a diagonal with the edge on the other side")
  first:place(1, 5)
  second:place(3, 5)
  local seen = ""
  for _ = 1, 30 do seen = seen == "" and after({ move_x = 1 }) or seen end
  equal(seen, "1 goes 1,0", "a second step, right after the first")
end

tests["a Turn into your Partner is refused"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  first:place(5, 5)
  first.size = 2
  second:place(5, 6)
  round:update(DT, intent({ turn = 1 }), intent())
  equal(first.rotation, 0, "rotation towards the Partner")
  round:update(DT, intent({ turn = -1 }), intent())
  equal(first.rotation, 3, "rotation the other way")
  equal(cell_of(second), "5,6", "the Partner")
end

tests["you can step onto a Cell as soon as your Partner starts to leave it"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  first:place(6, 5)
  second:place(5, 5)
  round:update(DT, intent({ move_x = 1 }), intent({ move_x = 1 }))
  equal(first:is_moving(), true, "the first is still on its way")
  equal(cell_of(first) .. " " .. cell_of(second), "7,5 6,5", "both, after one frame")
end

tests["if two players step onto the same Cell in one frame, player 1 gets it"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  first:place(5, 5)
  second:place(7, 5)
  round:update(DT, intent({ move_x = 1 }), intent({ move_x = -1 }))
  equal(cell_of(first) .. " " .. cell_of(second), "6,5 7,5", "cells")
end

tests["two players capture in different places at once, and either's Ground makes both Safe"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  first:place(5, 5)
  second:place(12, 5)
  run(round, 1.7, { capture = true }, { capture = true })
  equal(round.board:owns(5, 5) and round.board:owns(12, 5), true, "both Captures are done")
  first:place(12, 5)
  second:place(5, 5)
  equal(first:is_safe(round.board) and second:is_safe(round.board), true, "each is Safe on the other's Ground")
end

tests["a Run for two plays all of World 1, where each keeps a Power of their own twice, and ends there"] = function()
  local game = Run.new(2)
  local first, second = game.round.players[1], game.round.players[2]
  local function buy_all()
    for _, player in ipairs({ first, second }) do
      for power in pairs(player.ranks) do player.ranks[power] = Tuning.max_rank end
      equal(player:has_choice(), true, "Ranks to lose")
    end
  end
  buy_all()
  game.round.lives = 4
  game.round.outcome = "cleared"
  equal(game:outcome(), "board_cleared", "after Board 1")
  game:advance("speed", "laser")
  equal(#game.round.players, 2, "players")
  equal(ranks_of(first) .. " " .. ranks_of(second), "311 113", "Ranks on Board 2")
  buy_all()
  game.round.lives = 3
  game.round.outcome = "cleared"
  equal(game:outcome(), "board_cleared", "after Board 2")
  game:advance("capture", "speed")
  equal(game.round.boss.kind, "stomper", "the Boss of Board 3")
  equal(ranks_of(first) .. " " .. ranks_of(second), "232 322", "Ranks on Board 3")
  equal(game.round.lives, 3, "Lives on Board 3")
  game.round.outcome = "cleared"
  equal(game:outcome(), "run_cleared", "after Board 3")
end

tests["for two, no Life lost to the Stomper takes a Secured Rank from either"] = function()
  local game = Run.new(2)
  for _, player in ipairs(game.round.players) do player.ranks = { speed = 2, capture = 3, laser = 1 } end
  for _ = 1, 2 do
    game.round.outcome = "cleared"
    game:advance("capture", "capture")
  end
  local round = game.round
  for _, player in ipairs(round.players) do player.ranks = { speed = 2, capture = 3, laser = 1 } end
  for _ = 1, 2 do
    for number, player in ipairs(round.players) do
      player:place(7 + number, 5)
      player.invulnerable = 0
    end
    round:stomp()
  end
  equal(round.lives, 1, "Lives")
  equal(ranks_of(round.players[1]) .. " " .. ranks_of(round.players[2]), "221 221", "Ranks")
end

tests["a Capture silences only the laser of whoever makes it"] = function()
  for number = 1, 2 do
    local round = quiet_round(2)
    round.players[1]:place(5, 3)
    round.players[2]:place(5, 7)
    local player, partner = round.players[number], round.players[3 - number]
    player.ranks.laser, partner.ranks.laser = 1, 1
    local both, cover = { capture = true, aim_x = 1 }, { aim_x = 1 }
    local shots = 0
    for _ = 1, util.round(1.5 / DT) do
      round:update(DT, intent(number == 1 and both or cover), intent(number == 2 and both or cover))
      for _, event in ipairs(round.events) do
        if event.name == "fired" then
          equal(event.player, partner.number, "who fired")
          shots = shots + 1
        end
      end
    end
    equal(shots, 3, "shots of the Partner")
    equal(player.capturing, true, "still capturing")
    run(round, 0.2, number == 1 and both or cover, number == 2 and both or cover)
    equal(round.board:owns(5, number == 1 and 3 or 7), true, "the Capture is done")
  end
end

tests["a Shockwave that took a Life from one player can still take one from the other"] = function()
  local round = Round.new(Boards[3], 2)
  local boss, first, second = round.boss, round.players[1], round.players[2]
  round.spawn_wait = math.huge
  boss.x, boss.y, boss.from_x, boss.from_y = 8, 4, 8, 4
  first:place(13, 5)
  second:place(18, 5)
  round:stomp()
  boss.mood, boss.wait = "landing", math.huge
  run(round, 2.5)
  equal(round.lives, 3, "Lives")
  equal(cell_of(first) .. " " .. cell_of(second), "1,1 18,10", "cells")
end

tests["each of two players has a Capture and a Noise of their own"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  first:place(5, 5)
  second:place(12, 5)
  run(round, 0.5, {}, { capture = true })
  equal(first.capturing, false, "the first captures")
  equal(second.capturing, true, "the second captures")
  equal(first:noise(), 0, "Noise of the first")
  equal(second:noise(), 4, "Noise of the second")
  run(round, 1.2, { capture = true }, { capture = true })
  equal(round.board:owns(12, 5), true, "the second is done")
  equal(round.board:owns(5, 5), false, "the first, who began later, is done")
  equal(first.capturing, true, "the first goes on")
end

tests["each of two players makes their own progress towards leaving"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  first:place(5, 5)
  second:place(9, 9)
  round.board.door = { x = 9, y = 9 }
  own(round, { { x = 5, y = 5 }, { x = 9, y = 9 } })
  run(round, 0.5, { capture = true }, { capture = true })
  equal(first.leaving, 0, "leaving away from the Door")
  equal(second.leaving > 0, true, "leaving on the Door")
  round:hurt_player(first)
  equal(second.leaving > 0, true, "leaving after a Hit on the other")
end

tests["two players lose Lives from one stock, and each goes back to their own corner"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  local lives = round.lives
  first:place(5, 5)
  second:place(12, 5)
  round:hurt_player(second)
  equal(round.lives, lives - 1, "Lives after a Hit on the second")
  equal(cell_of(first), "5,5", "cell of the first")
  equal(cell_of(second), "18,10", "cell of the second")
  round:hurt_player(first)
  equal(round.lives, lives - 2, "Lives after a Hit on the first")
  equal(cell_of(first), "1,1", "cell of the first after it")
  round.lives = 1
  round:hurt_player(second)
  equal(round.outcome, "lost", "outcome without a Life left")
end

tests["two players go on to the next Board together, with what is left of their Lives"] = function()
  local before = Round.new(Boards[1], 2)
  local first, second = before.players[1], before.players[2]
  second.ranks.speed = 2
  second:place(5, 5)
  before.lives = 2
  local round = Round.after(Boards[2], before)
  equal(#round.players, 2, "players")
  equal(round.players[1] == first and round.players[2] == second, true, "the same players")
  equal(second:rank("speed"), 2, "Rank of the second")
  equal(cell_of(second), "18,10", "cell of the second")
  equal(round.lives, 2, "Lives")
end

tests["a shot flies as far as the Rank of the player who fired it takes it"] = function()
  for shooter = 1, 2 do
    local round = quiet_round(2)
    round.players[1]:place(5, 3)
    round.players[2]:place(5, 7)
    round.players[1].ranks.laser = 3
    round.players[2].ranks.laser = 1
    local hunter = add_hunter(round, 14.5, round.players[shooter].y - 0.5)
    hunter.update = function() end -- it stays in line
    local aim = { aim_x = 1 }
    round:update(DT, intent(shooter == 1 and aim or {}), intent(shooter == 2 and aim or {}))
    equal(#round.shots, 1, "shots")
    equal(round.shots[1].shooter, round.players[shooter], "who fired")
    run(round, 0.8)
    equal(hunter.toughness, shooter == 1 and 2 or 3, "Toughness of one 9 Cells away, shot by player " .. shooter)
  end
end

tests["a Hunter shot from out of its sight comes to whoever fired, also past their Partner"] = function()
  for shooter = 1, 2 do
    local round = quiet_round(2)
    round.players[shooter]:place(2, 5)
    round.players[3 - shooter]:place(9, 10)
    own(round, { { x = 9, y = 10 } }) -- Hidden
    local hunter = add_hunter(round, 7.5, 4.5)
    hunter.pulled = true -- it stays there until the shot has hit it
    round.players[shooter].ranks.laser = 1
    local aim = { aim_x = 1 }
    round:update(DT, intent(shooter == 1 and aim or {}), intent(shooter == 2 and aim or {}))
    run(round, 0.6)
    equal(hunter.mood, "curious", "mood")
    equal(hunter.target_x .. "," .. hunter.target_y, "1.5,4.5", "where it goes")
  end
end

tests["Blight gives away only whoever is on it, and Monsters go for them"] = function()
  for number = 1, 2 do
    local round = Round.new(World3[1], 2)
    round.spawn_wait = math.huge
    local player, partner = round.players[number], round.players[3 - number]
    player:place(1, 7)
    partner:place(14, 7)
    own(round, { { x = 1, y = 7 }, { x = 14, y = 7 } }) -- both Hidden
    local hunter, dasher = add_hunter(round, 17.5, 4.5), add_dasher(round, 18, 7)
    round.board:blight(1, 7, {})
    round:update(DT, intent(), intent())
    equal(count_events(round, "given_away"), 1, "times it was told")
    equal(hunter.prey, player, "who the Hunter is after")
    equal(dasher.prey, player, "who the Dasher is after")
    round:update(DT, intent(), intent())
    equal(count_events(round, "given_away"), 0, "times it was told again")
  end
end

tests["the Gatekeeper's gate drags whoever is in its reach, but never into their Partner"] = function()
  local round = Round.new(GATE_BOARD, 2)
  round.spawn_wait, round.collapse.wait = math.huge, math.huge
  local boss, first, second = round.boss, round.players[1], round.players[2]
  boss.mood, boss.wait = "pulling", math.huge
  first:place(2, 5)
  second:place(boss.x + 1, 9)
  run(round, 0.1)
  equal(first.dragged, false, "the first, too far away")
  equal(second.dragged, true, "the second")
  second:place(boss.x + 1, 9)
  first:place(boss.x + 1, 8)
  first.invulnerable = math.huge -- so it isn't pulled
  run(round, 0.5)
  equal(cell_of(second), boss.x + 1 .. ",9", "the second, behind their Partner")
end

tests["a Shard lights the next Slot only for the player who captures its Cell or picks it up"] = function()
  for number = 1, 2 do
    local round = quiet_round(2)
    round.players[1]:place(5, 5)
    round.players[2]:place(12, 5)
    local player, partner = round.players[number], round.players[3 - number]
    round.board.shards[round.board:index(player.x, player.y)] = true
    run(round, 1.7, { capture = true }, { capture = true })
    equal(player.bar:slot(), "piece", "lit by the Capture of player " .. number)
    equal(partner.bar:slot(), nil, "lit for the Partner")
    round.drops = { { x = player.x + 1, y = 5 } }
    run(round, 0.2, number == 1 and { move_x = 1 }, number == 2 and { move_x = 1 })
    equal(#round.drops, 0, "Shards on the floor")
    equal(player.bar:slot(), "speed", "lit by the Shard player " .. number .. " picks up")
    equal(partner.bar:slot(), nil, "lit for the Partner")
  end
end

tests["buying changes only the player who does it"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  first:place(5, 5)
  second:place(12, 5)
  for lit, slot in ipairs({ "piece", "speed", "capture", "laser", "shield" }) do
    first.bar.lit, second.bar.lit = lit, lit
    round:update(DT, intent(), intent({ buy = true }))
    equal(first.bar:slot(), slot, "lit for the first")
    equal(second.bar:slot(), nil, "lit for the second")
  end
  local function has(player)
    local speed, capture, laser = player:rank("speed"), player:rank("capture"), player:rank("laser")
    return table.concat({ player.size, speed, capture, laser, player.shields }, ",")
  end
  equal(has(first), "1,0,0,0,0", "what the first has")
  equal(has(second), "2,1,1,1,1", "what the second has")
end

-- How many hidden Shards are within that many steps of the Cell (x, y).
local function shards_near(board, x, y, reach)
  local count = 0
  for _, cell in ipairs(hidden_cells(board)) do
    if math.abs(cell.x - x) + math.abs(cell.y - y) <= reach then count = count + 1 end
  end
  return count
end

tests["for two, three shards start hidden near each corner"] = function()
  for _ = 1, 50 do
    local board = Round.new(Boards[1], 2).board
    equal(#hidden_cells(board), 6, "shards")
    equal(shards_near(board, 1, 1, 3), 3, "near player 1")
    equal(shards_near(board, 18, 10, 3), 3, "near player 2")
  end
end

tests["for two, every four Cells captured by either hide a new shard, away from both"] = function()
  for seed = 1, 30 do
    math.randomseed(seed)
    local round = quiet_round(2)
    local first, second = round.players[1], round.players[2]
    first:place(4, 5)
    second:place(14, 5)
    first.size = 2
    run(round, 1.7, { capture = true })
    equal(#hidden_cells(round.board), 0, "shards after two Cells")
    second.size = 2
    run(round, 1.7, {}, { capture = true })
    local cells = hidden_cells(round.board)
    equal(#cells, 1, "shards after four Cells")
    for number, player in ipairs(round.players) do
      local x, y = player:centre()
      local distance = util.vec_dist({ x = cells[1].x - 0.5, y = cells[1].y - 0.5 }, { x = x, y = y })
      equal(distance >= 4, true, "far from player " .. number)
    end
  end
end

-- Do any two bodies share a Cell?
local function bodies_overlap(round)
  for _, cell in ipairs(round.players[1]:cells()) do
    if round.players[2]:covers(cell.x, cell.y) then return true end
  end
  return false
end

tests["growing beside your Partner shifts you to a place that fits, and never them"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  first:place(1, 1)
  second:place(2, 1)
  buy(round, "piece")
  equal(first.size, 2, "size in the corner")
  equal(first:covers(1, 1) and first:covers(1, 2), true, "a Line down the wall")
  first:place(8, 5)
  first.size = 4
  second:place(9, 4)
  buy(round, "piece")
  equal(first.size, 5, "size of the Square")
  equal(cell_of(first), "7,5", "Pivot, one step away from the Partner")
  equal(cell_of(second), "9,4", "the Partner")
  equal(bodies_overlap(round), false, "a Cell under both")
end

tests["with no room beside your Partner the purchase is refused and the lit Slot stays"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  first:place(1, 1)
  first.size, first.rotation = 4, 1 -- a Zigzag down the left wall
  first.x, first.y = 2, 2
  second:place(3, 3)
  equal(bodies_overlap(round), false, "a Cell under both")
  local before = cell_of(first) .. "," .. first.rotation
  buy(round, "piece")
  equal(round.events[1].name, "refused", "event")
  equal(round.events[1].player, 1, "who is refused")
  equal(first.bar:slot(), "piece", "lit")
  equal(first.size, 4, "size")
  equal(cell_of(first) .. "," .. first.rotation, before, "place")
  second:place(12, 5)
  round:update(DT, intent({ buy = true }), intent())
  equal(first.size, 5, "size once the Partner is gone")
end

-- Who the first event of that name concerns, while the two do that.
local function who(round, seconds, name, changes, partner_changes)
  for _ = 1, util.round(seconds / DT) do
    round:update(DT, intent(changes), intent(partner_changes))
    for _, event in ipairs(round.events) do
      if event.name == name then return event.player end
    end
  end
  error("no event called " .. name, 2)
end

tests["an event that concerns a player says which one"] = function()
  local doings = {
    { "turned", { turn = 1 } }, { "charging", { capture = true } }, { "captured", { capture = true } },
    { "scored", { capture = true } }, { "shard", { capture = true } }, { "refused", { buy = true } },
    { "fired", { aim_x = 1 } }, { "leaving", { capture = true } }, { "got_out", { capture = true } },
  }
  for number = 1, 2 do
    for _, doing in ipairs(doings) do
      local name, changes = doing[1], doing[2]
      local round = quiet_round(2)
      round.players[1]:place(5, 5)
      round.players[2]:place(12, 5)
      local player = round.players[number]
      player.size, player.ranks.laser = 2, 1
      round.board.shards[round.board:index(player.x, player.y)] = true
      if name == "leaving" or name == "got_out" then
        own(round, player:cells())
        round.board.door = { x = player.x, y = player.y }
      end
      equal(who(round, 3, name, number == 1 and changes, number == 2 and changes), number, name)
    end
  end
end

tests["a Monster hurts only the player it touches, and the event says who"] = function()
  for number = 1, 2 do
    local round = quiet_round(2)
    round.players[1]:place(5, 5)
    round.players[2]:place(12, 5)
    local player, partner = round.players[number], round.players[3 - number]
    add_hunter(round, player.x - 0.5, player.y - 0.5)
    equal(who(round, 0.1, "lost_life"), number, "who lost a Life")
    equal(player.invulnerable > 0, true, "Invulnerable")
    equal(partner.invulnerable, 0, "the other's time Invulnerable")
  end
end

tests["what happens to the Round concerns no player"] = function()
  local round = quiet_round(2)
  round.spawn_wait = 0
  equal(who(round, 0.1, "warning"), nil, "a warning")
end

-- A quiet round for two with player 1 at (x1, y1) and player 2 at (x2, y2).
local function round_for_two(x1, y1, x2, y2)
  local round = quiet_round(2)
  round.players[1]:place(x1, y1)
  round.players[2]:place(x2, y2)
  return round, round.players[1], round.players[2]
end

-- Does it get closer to that player than to the other while the two do that?
local function goes_for(round, monster, player, seconds, changes, partner_changes)
  local x, y = player:centre()
  local before = util.vec_dist(monster, { x = x, y = y })
  run(round, seconds, changes, partner_changes)
  return util.vec_dist(monster, { x = x, y = y }) < before - 0.1
end

tests["a Hunter keeps the player it is after, though their Partner is nearer and louder"] = function()
  local round, _, second = round_for_two(3, 5, 9, 5)
  local hunter = add_hunter(round, 5.4, 4.5) -- 2.9 cells from the first, 3.1 from the second
  round:update(DT, intent(), intent())
  equal(hunter.mood, "angry", "mood")
  second:place(7, 6) -- now 1.4 cells away
  second.size = 4
  equal(goes_for(round, hunter, round.players[1], 0.3, {}, { capture = true }), true, "still after the first")
  equal(hunter.mood, "angry", "mood after the Noise")
end

tests["a Hunter that loses the player it is after can turn to their Partner"] = function()
  local round, first, second = round_for_two(3, 5, 9, 5)
  local hunter = add_hunter(round, 5.4, 4.5)
  round:update(DT, intent(), intent())
  own(round, { { x = 3, y = 5 } })
  equal(first:is_hidden(round.board), true, "the first is Hidden")
  equal(goes_for(round, hunter, second, 0.5), true, "after the second")
  equal(hunter.mood, "angry", "mood")
end

tests["a Hunter without a target takes the nearest player it sees, though another is nearer but Hidden"] = function()
  local round, first, second = round_for_two(3, 5, 9, 5)
  equal(goes_for(round, add_hunter(round, 5.8, 4.5), second, 0.3), true, "after the nearest")
  round, first, second = round_for_two(4, 5, 9, 5)
  own(round, { { x = 4, y = 5 } })
  equal(first:is_hidden(round.board), true, "the first is Hidden")
  equal(goes_for(round, add_hunter(round, 5.2, 4.5), second, 0.3), true, "after the one it sees")
end

tests["a Hunter hears either player, also when the other is nearer and silent"] = function()
  local round, _, second = round_for_two(4, 5, 13, 5)
  own(round, { { x = 4, y = 5 } })
  second.size = 4 -- heard 7 cells away
  local hunter = add_hunter(round, 7.5, 4.5)
  equal(goes_for(round, hunter, second, 0.3, {}, { capture = true }), true, "towards the Noise")
  equal(hunter.mood, "curious", "mood")
end

tests["a curious Hunter that sees a player goes for them instead of the Noise"] = function()
  local round, first, second = round_for_two(1, 5, 11, 5)
  second.size = 4
  local hunter = add_hunter(round, 5.5, 4.5)
  run(round, 0.1, {}, { capture = true })
  equal(hunter.mood, "curious", "mood while it only hears")
  first:place(3, 5)
  equal(goes_for(round, hunter, first, 0.5, {}, { capture = true }), true, "towards the one it sees")
  equal(hunter.mood, "angry", "mood")
end

tests["a Dasher takes the nearest player it notices and lines up with them only"] = function()
  local round, _, second = round_for_two(8, 7, 11, 10)
  local dasher = add_dasher(round, 5, 5)
  dasher.dx = 1
  round:update(DT, intent(), intent())
  equal(dasher.mood, "lining_up", "mood")
  second:place(6, 6) -- nearer, and heard
  run_until(round, dasher, "aiming", 2)
  equal(dasher.x == 7.5 or dasher.y == 6.5, true, "in line with the first")
  equal(dasher.target_x .. "," .. dasher.target_y, "7.5,6.5", "the Cell it aims at")
end

tests["a Dasher hears a player though their Partner is nearer and silent"] = function()
  local round, _, second = round_for_two(4, 5, 12, 6)
  own(round, { { x = 4, y = 5 } })
  second.size = 5
  local dasher = add_dasher(round, 6, 6)
  round:update(DT, intent(), intent({ capture = true }))
  equal(dasher.mood, "lining_up", "mood")
  equal(dasher.target_x > 10, true, "it lines up with the one it hears")
end

tests["a Dasher that aims never changes its line, whatever your Partner does"] = function()
  local round, first, second = round_for_two(5, 5, 12, 9)
  local dasher = add_dasher(round, 9, 5)
  run_until(round, dasher, "aiming", 1, { capture = true })
  first:place(5, 9)
  second:place(10, 6)
  second.size = 4
  for _ = 1, util.round(2 / DT) do
    round:update(DT, intent(), intent({ capture = true }))
    if dasher.mood == "resting" then break end
    equal(dasher.y, 4.5, "its row")
  end
  equal(dasher.x .. "," .. dasher.y, "0.5,4.5", "where it stops")
end

-- The most Dashers and Hunters at each step of Board 1's Pressure, for that many players.
local function most_monsters(player_count)
  local round, counts = quiet_round(player_count), {}
  for _, share in ipairs({ 0, 0.2, 0.3, 0.4, 0.5 }) do
    round.board.share = function() return share end
    table.insert(counts, round:most_of(1) .. "+" .. round:most_of(2))
  end
  return table.concat(counts, " ")
end

tests["two players meet one more Dasher, and one more Hunter once those come"] = function()
  equal(most_monsters(1), "2+0 2+1 3+1 3+2 4+3", "alone")
  equal(most_monsters(2), "3+0 3+2 4+2 4+3 5+4", "for two")
end

tests["Monsters arrive away from both players"] = function()
  local round, first, second = round_for_two(5, 5, 14, 6)
  for _ = 1, 100 do
    round.warnings, round.spawn_wait = {}, 0
    round:update_spawns(DT)
    local warning = round.warnings[1]
    for number, player in ipairs({ first, second }) do
      local x, y = player:centre()
      equal(util.vec_dist(warning, { x = x, y = y }) >= 6, true, "far from player " .. number)
    end
  end
end

local function add_dasher_at(round, x, y) return add_dasher(round, x + 0.5, y + 0.5) end

tests["you Crush a Monster against your Partner, but only on your Ground"] = function()
  for _, add in ipairs({ add_hunter, add_dasher_at }) do
    for number = 1, 2 do
      for _, owned in ipairs({ true, false }) do
        local round = round_for_two(5, 5, 7, 5)
        own(round, { { x = 5, y = 5 }, { x = 7, y = 5 } })
        if owned then own(round, { { x = 6, y = 5 } }) end
        local monster = add(round, 5.5, 4.5)
        monster.update = function() end
        local crusher
        for _ = 1, util.round(0.3 / DT) do
          round:update(DT, intent(number == 1 and { move_x = 1 }), intent(number == 2 and { move_x = -1 }))
          for _, event in ipairs(round.events) do
            if event.name == "crushed" then crusher = event.player end
          end
        end
        equal(crusher, owned and number or nil, "who Crushed the " .. monster.kind)
        equal(#round.monsters, owned and 0 or 1, "Monsters left")
        equal(round.spree.multiplier, owned and 3 or 1, "Multiplier")
        if owned then equal(round.stats.hits, 0, "Hits") end
      end
    end
  end
end

tests["a Monster with a Cell free between it and your Partner is only pushed"] = function()
  local round = round_for_two(5, 5, 8, 5)
  for x = 5, 8 do own(round, { { x = x, y = 5 } }) end
  local hunter = add_hunter(round, 5.5, 4.5)
  hunter.update = function() end
  run(round, 0.1, { tap_x = 1 })
  equal(#round.monsters, 1, "Monsters left")
end

tests["a Monster thrown towards your Partner by your step never goes through them"] = function()
  -- By direction: away from the edge, along it, and into the corner where only one way out is left.
  for _, case in ipairs({
    { 5, 5, 1, 0 }, { 5, 5, 0, 1 }, { 9, 5, -1, 0 }, { 5, 9, 0, -1 }, { 5, 10, 1, 0 }, { 5, 1, 1, 0 }, { 16, 10, 1, 0 },
  }) do
    for _, add in ipairs({ add_hunter, add_dasher_at }) do
      for size = 1, 4 do
        local x, y, dx, dy = table.unpack(case)
        local round, first, second = round_for_two(x, y, x + 2 * dx, y + 2 * dy)
        second.size, first.shields = size, 1
        if not round.board:has_all(second:cells()) or second:covers(x + dx, y + dy) then second.size = 1 end
        local monster = add(round, x + dx - 0.5, y + dy - 0.5)
        monster.mood = monster.kind == "dasher" and "resting" or "angry"
        monster.wait = math.huge
        monster.prey = first
        local what = ("%s, a Partner of size %d, from %d,%d"):format(monster.kind, second.size, x, y)
        round:update(DT, intent({ move_x = dx, move_y = dy }), intent())
        for _ = 1, util.round(0.5 / DT) do
          round:update(DT, intent(), intent())
          equal(round:touched_players(monster.x, monster.y)[1], nil, what .. ": who it is in")
          equal(second.invulnerable, 0, what .. ": the Partner's time Invulnerable")
        end
        equal(first.invulnerable > 0, true, what .. ": it was thrown")
      end
    end
  end
end

tests["a Monster thrown back by one body never lands in the other"] = function()
  for _, add in ipairs({ add_hunter, add_dasher_at }) do
    for gap = 1, 2 do
      for size = 1, 5 do
        local round, first, second = round_for_two(5, 5, 6 + gap + (size == 5 and 1 or 0), 5)
        second.size = size
        first.invulnerable = math.huge -- so only the second can be hurt
        local monster = add(round, 5.5, 4.5)
        monster.mood = monster.kind == "dasher" and "dashing" or "angry"
        monster.prey, monster.goal_x = first, 4.5
        local thrown = false
        for _ = 1, util.round(0.5 / DT) do
          round:update(DT, intent(), intent())
          equal(round:touches_body(monster.x, monster.y), false, "in a body")
          if monster.kind == "dasher" then thrown = thrown or monster.mood == "resting" end
          if monster.kind == "hunter" then thrown = thrown or monster.vx > 0 end
        end
        equal(thrown, true, "thrown back")
        equal(round.stats.hits, 0, ("Hits by a %s with a gap of %d and size %d"):format(monster.kind, gap, size))
      end
    end
  end
end

tests["two players share five Lives, and one alone has three"] = function()
  equal(Run.new(1).round.lives, 3, "Lives alone")
  equal(Run.new(2).round.lives, 5, "Lives for two")
end

tests["a Run for two ends with the fifth Life, whoever loses it"] = function()
  local round, first, second = round_for_two(5, 5, 12, 5)
  for hit = 1, 5 do
    equal(round.outcome, nil, "outcome before Life " .. hit .. " is lost")
    local player = hit % 2 == 0 and second or first
    player:place(9, 5)
    player.invulnerable = 0
    local x, y = player:centre()
    round.monsters = {}
    add_hunter(round, x, y)
    round:update(DT, intent(), intent())
  end
  equal(round.outcome .. " " .. round.lives, "lost 0", "outcome and Lives")
end

tests["the last Life is lost only once, even if both are hurt at the same time"] = function()
  local round = round_for_two(5, 5, 6, 5)
  round.lives = 1
  add_hunter(round, 5, 4.5) -- between the two
  round:update(DT, intent(), intent())
  equal(round.outcome .. " " .. round.lives, "lost 0", "outcome and Lives")
  equal(round.stats.hits, 1, "Hits")
end

tests["a lost Life puts you on the nearest free spot if your Partner is in your corner"] = function()
  for number, corner in ipairs({ { 1, 1 }, { 18, 10 } }) do
    for size = 1, 5 do
      local round = quiet_round(2)
      local player, partner = round.players[number], round.players[3 - number]
      player:place(9, 5)
      local inward = number == 1 and 1 or -1
      partner:place(corner[1] + (size == 5 and inward or 0), corner[2] + (size == 5 and inward or 0))
      partner.size, partner.rotation = size == 4 and 3 or size, number == 1 and 0 or 2
      round:hurt_player(player)
      equal(partner:covers(player.x, player.y), false, "on top of the Partner")
      equal(math.abs(player.x - corner[1]) + math.abs(player.y - corner[2]),
        ({ 1, 1, 2, 2, 3 })[size], "steps from the corner with a Partner of size " .. size)
      equal(player.size, 1, "size")
      equal(player.invulnerable > 0, true, "Invulnerable")
    end
  end
end

tests["a Hit on either player ends the Spree, and kills and Captures by either feed it"] = function()
  for number = 1, 2 do
    local round = round_for_two(5, 5, 12, 5)
    local player = round.players[number]
    local function both(changes) return intent(number == 1 and changes), intent(number == 2 and changes) end
    player.ranks.laser = 1
    local dasher = add_dasher(round, player.x + 2, player.y)
    dasher.update = function() end
    for _ = 1, util.round(0.5 / DT) do round:update(DT, both({ aim_x = 1 })) end
    equal(round.spree.multiplier, 2, "Multiplier after a kill by player " .. number)
    round.spree.left = 2
    for _ = 1, util.round(1.7 / DT) do round:update(DT, both({ capture = true })) end
    equal(round.points, 20, "Points of the Capture")
    equal(round.spree.left > 5, true, "the Capture refills the Spree")
    round.players[3 - number].shields = 1
    round:hurt_player(round.players[3 - number])
    equal(round.spree.multiplier, 1, "Multiplier after a Hit on the other")
  end
end

tests["a Capture is Daring while a Monster is after either player"] = function()
  for number = 1, 2 do
    local round = round_for_two(3, 5, 15, 5)
    local prey = round.players[number]
    prey.invulnerable = math.huge
    local hunter = add_hunter(round, prey.x + 1, 4.5)
    run(round, 1, { capture = true })
    equal(hunter.mood, "angry", "mood")
    run(round, 0.7, { capture = true })
    equal(round.points, 20, "Points of a Dot while it is after player " .. number)
  end
end

-- A round for two on Ground of their own, after the Goal and with the Door found on (9, 9).
local function door_round_for_two(x1, y1, x2, y2)
  local round, first, second = round_for_two(x1, y1, x2, y2)
  own(round, { { x = x1, y = y1 }, { x = x2, y = y2 }, { x = 9, y = 9 } })
  round.board.door, round.overtime = { x = 9, y = 9 }, 0
  return round, first, second
end

tests["two players leave one by one, and the Board is cleared when both are out"] = function()
  for number = 1, 2 do
    local round = door_round_for_two(5, 5, 12, 5)
    local leaver, stayer = round.players[number], round.players[3 - number]
    leaver:place(9, 9)
    run(round, 1.1, { capture = true }, { capture = true })
    equal(leaver.is_out, true, "is the one on the Door out?")
    equal(stayer.is_out, false, "is the other out?")
    equal(round.outcome, nil, "outcome with one out")
    run(round, 0.5, { move_x = 1 }, { move_x = 1 })
    equal(cell_of(leaver), "9,9", "cell of the one who is out")
    equal(stayer.x > 5, true, "the other goes on")
    stayer:place(9, 9)
    run(round, 1.1, { capture = true }, { capture = true })
    equal(round.outcome, "cleared", "outcome with both out")
  end
end

tests["whoever is out isn't solid, for their Partner or a Monster"] = function()
  local round, first, second = door_round_for_two(9, 9, 8, 9)
  run(round, 1.1, { capture = true })
  equal(first.is_out, true, "is the first out?")
  own(round, { { x = 10, y = 9 } })
  add_hunter(round, 8.5, 8.5).update = function() end
  run(round, 0.1)
  equal(#round.monsters, 1, "Monsters on the Door")
  equal(round.monsters[1].x .. "," .. round.monsters[1].y, "8.5,8.5", "where it is, with no body to throw it back")
  round.monsters = {}
  run(round, 0.05, {}, { move_x = 1 })
  equal(cell_of(second), "9,9", "cell of the second after a step onto the Door")
  second.bar.lit = 1
  second:place(8, 9)
  run(round, DT, {}, { buy = true })
  equal(second:covers(9, 9), true, "grown over the Door")
end

tests["whoever is out is no longer the edge that a Monster is Crushed against"] = function()
  local round, first, second = door_round_for_two(9, 9, 7, 9)
  own(round, { { x = 8, y = 9 } })
  run(round, 1.1, { capture = true })
  equal(first.is_out, true, "is the first out?")
  add_hunter(round, 7.5, 8.5)
  for _ = 1, 12 do
    round:update(DT, intent(), intent({ move_x = 1 }))
    for _, event in ipairs(round.events) do equal(event.name ~= "crushed", true, "no Crush") end
  end
  equal(#round.monsters, 1, "Monsters")
end

tests["a Monster that was after whoever is out looks for their Partner instead"] = function()
  local round, first, second = door_round_for_two(9, 9, 16, 2)
  first.exposed = math.huge -- it sees them on their Ground
  local hunter, dasher = add_hunter(round, 9.5, 6), add_dasher(round, 12, 7)
  dasher.dx = -1
  hunter.update, dasher.update = function() end, function() end -- both wait
  run(round, 0.9, { capture = true })
  hunter.update, dasher.update = nil, nil
  round:update(DT, intent({ capture = true }), intent())
  equal(hunter.mood, "angry", "mood of the Hunter")
  equal(dasher.mood, "lining_up", "mood of the Dasher")
  while not first.is_out do round:update(DT, intent({ capture = true }), intent()) end
  round:update(DT, intent(), intent())
  equal(hunter.mood, "curious", "mood of the Hunter with the first out")
  equal(dasher.mood, "roaming", "mood of the Dasher with the first out")
  equal(util.vec_dist({ x = hunter.target_x, y = hunter.target_y }, hunter) < 0.1, true, "it stops where it is")
  second:place(10, 6)
  round:update(DT, intent(), intent())
  equal(hunter.mood, "angry", "mood of the Hunter with the second in sight")
  equal(hunter.prey, second, "whom it is after")
end

tests["nothing hurts whoever is out, or finds a Shard under them"] = function()
  local round, first, second = door_round_for_two(9, 9, 2, 2)
  run(round, 1.1, { capture = true })
  table.insert(round.drops, { x = 9, y = 9 })
  round.board:erase({ { x = 9, y = 9 } })
  add_hunter(round, 8.5, 8.5)
  add_ghost(round, 8.5, 8.5, 2)
  run(round, 0.3)
  equal(round.lives, 5, "Lives")
  equal(round.stats.hits, 0, "Hits")
  equal(first.bar.lit, 0, "lit Slot of whoever is out")
  equal(#round.drops, 1, "Shards on the floor")
end

tests["new Monsters, Shards and the Ghost keep their distance only from whoever is still there"] = function()
  local round, first, second = door_round_for_two(9, 9, 2, 2)
  run(round, 1.1, { capture = true })
  local near_door = { warning = false, shard = false }
  for _ = 1, 200 do
    round.warnings = {}
    round:warn_of_monster(Hunter)
    local spot = round.warnings[1]
    near_door.warning = near_door.warning or util.vec_dist(spot, { x = 8.5, y = 8.5 }) < Tuning.spawn_distance
    round.board.shards = {}
    round:hide_new_shards({ {}, {}, {}, {} }) -- four Cells
    local shard = hidden_cells(round.board)[1]
    near_door.shard = near_door.shard or util.vec_dist(shard, { x = 9, y = 9 }) < Tuning.shard_distance
    equal(util.vec_dist(shard, second) >= Tuning.shard_distance, true, "a shard away from the second")
  end
  equal(near_door.warning, true, "a Monster near the Door")
  equal(near_door.shard, true, "a shard near the Door")
  round.overtime = Tuning.ghost_times[1]
  round:update(DT, intent(), intent())
  equal(round.ghosts[1].x .. "," .. round.ghosts[1].y, "17.5,9.5", "where the Ghost comes in")
end

tests["the Door hides away from both players, whoever reaches the Goal"] = function()
  for seed = 1, 40 do
    math.randomseed(seed)
    local round, first, second = round_for_two(4, 8, 14, 9)
    own_first(round, 107)
    second.size = 2
    if seed % 2 == 0 then
      run(round, 1.7, { capture = true })
    else
      run(round, 1.7, {}, { capture = true })
    end
    local door = round.board.door
    for number, player in ipairs(round.players) do
      local x, y = player:centre()
      local distance = util.vec_dist({ x = door.x - 0.5, y = door.y - 0.5 }, { x = x, y = y })
      equal(distance >= 4, true, "far from player " .. number)
    end
  end
end

tests["a Capture by either player tells how close the Door is"] = function()
  for number = 1, 2 do
    local round = round_for_two(4, 9, 15, 9)
    round.board.door, round.overtime = { x = 17, y = 9 }, 0
    equal(who(round, 1.7, "searched", { capture = number == 1 }, { capture = number == 2 }), number, "who searched")
    for _, event in ipairs(round.events) do
      if event.name == "searched" then
        equal(event.detail.warmth, number == 1 and "cold" or "hot", "how close player " .. number .. " is")
      end
    end
    equal(round.board:is_door_found(), false, "found")
  end
end

tests["the Run ends if the last Life is lost while your Partner is out"] = function()
  for number = 1, 2 do
    local round = door_round_for_two(5, 5, 12, 5)
    local leaver, stayer = round.players[number], round.players[3 - number]
    leaver:place(9, 9)
    run(round, 1.1, { capture = true }, { capture = true })
    round.lives = 1
    round.board:erase({ { x = stayer.x, y = stayer.y } })
    add_hunter(round, stayer.x - 0.5, stayer.y - 0.5)
    run(round, 0.1)
    equal(round.outcome, "lost", "outcome")
  end
end

tests["each player has a Ghost that comes after them alone, until they are out"] = function()
  local round, first, second = door_round_for_two(9, 9, 13, 3)
  round.lives, round.overtime = 9, Tuning.ghost_times[1]
  round:update(DT, intent(), intent())
  equal(#round.ghosts, 2, "Ghosts")
  local a, b = round.ghosts[1], round.ghosts[2]
  equal(util.vec_dist(a, b) > 5, true, "they come in far from each other")
  equal(a.player.number .. b.player.number, "12", "whom they are after")
  for i = 1, 60 * 20 do
    -- Each stands nearer to the other's Ghost than to their own, where they can.
    if i % 60 == 0 then first:place(i % 120 == 0 and 3 or 15, 9) second:place(i % 120 == 0 and 15 or 3, 3) end
    first.invulnerable, second.invulnerable = 1, 1
    local slides = { a.slides, b.slides }
    round:update(DT, intent(), intent())
    for number, ghost in ipairs({ a, b }) do
      local player = round.players[number]
      if ghost.slides > slides[number] then
        equal(ghost.to_x == player.x - 0.5 or ghost.to_y == player.y - 0.5, true, "level with their player")
      end
    end
  end
  first:place(9, 9)
  equal(who(round, 1.1, "got_out", { capture = true }), 1, "who is out")
  equal(#round.ghosts, 1, "Ghosts with the first out")
  equal(round.ghosts[1], b, "the one that is left")
end

tests["the Ghost's touch costs a shared Life and starts its clock again for both"] = function()
  for case, touched_by in ipairs({ 1, 2, 2, 1 }) do -- their own, then that of their Partner
    local number = (case - 1) % 2 + 1
    local round = door_round_for_two(5, 5, 12, 5)
    local player = round.players[number]
    round.overtime = Tuning.ghost_times[1]
    add_ghost(round, player.x - 0.5, player.y - 0.5, touched_by)
    equal(who(round, 0.1, "lost_life"), number, "who is touched")
    equal(round.lives, 4, "Lives")
    equal(#round.ghosts, 0, "Ghost")
    equal(round.overtime < 1, true, "the clock starts again")
    round.players[3 - number].invulnerable = 0
    run(round, 1)
    equal(round.lives, 4, "Lives a second later")
  end
end

-- A quiet round against the Gatekeeper, whose body has its top left Cell on (x, y). It has just
-- started to pace, and no patch shakes unless you say so. You are on your first Cell.
local function gate_round(x, y, definition)
  local round = Round.new(definition or GATE_BOARD)
  round.spawn_wait = math.huge
  round.collapse.wait = math.huge
  round.board.shards = {}
  round.board.armor = 0 -- open
  local boss = round.boss
  while boss.mood ~= "pacing" do round:update(DT, intent()) end
  boss.x, boss.y, boss.from_x, boss.from_y, boss.glide = x or 14, y or 4, x or 14, y or 4, 1
  return round, boss
end

-- Let time pass as long as `test()` says so.
local function run_while(round, test)
  local time = 0
  while test() do
    round:update(DT, intent())
    time = time + DT
    if time > 60 then error("it never ends", 2) end
  end
end

local TOP, BOTTOM = GATE_BOARD.collapse.bridges[1], GATE_BOARD.collapse.bridges[2]

-- Its gate opens now, right where it is.
local function open_gate(round)
  local boss = round.boss
  boss.heard = { x = boss.x + 0.5, y = boss.y + 0.5 }
  until_mood(round, "pulling")
end

-- It heard a Capture at that spot, in cells from the top left corner.
local function call(round, x, y) round.boss.heard = { x = x, y = y } end

-- The bridge it steps onto next.
local function bridge_taken(round)
  for _ = 1, 30 / DT do
    round:update(DT, intent())
    local boss = round.boss
    if boss.x > 5 and boss.x < 12 then return boss.y == TOP.y and "top" or "bottom" end
  end
  return "none"
end

tests["gatekeeper: it comes in the hall you aren't in, and starts to pace after 3 s"] = function()
  local round = Round.new(GATE_BOARD)
  equal(round.boss.kind, "gatekeeper", "Boss")
  run(round, 2.9)
  equal(round.boss.mood, "arriving", "mood")
  run(round, 0.2)
  equal(round.boss.mood, "pacing", "mood")
  equal(round.boss.x >= 12, true, "in the right hall")
end

tests["gatekeeper: it hears a Capture anywhere and crosses the nearest bridge to it"] = function()
  for row, expected in pairs({ [2] = "top", [9] = "bottom" }) do
    local round = gate_round(14, row == 2 and 2 or 7)
    stand(round, 2, row)
    run(round, 0.1, { capture = true })
    equal(bridge_taken(round), expected, "bridge")
    equal(round.boss.bridge, expected == "top" and TOP or BOTTOM, "the bridge it shows")
  end
end

tests["gatekeeper: it keeps to 3 Cells per second, then 3.5 and 4"] = function()
  for i, speed in ipairs({ 3, 3.5, 4 }) do
    local round, boss = gate_round(12, 2)
    boss.toughness = 4 - i
    call(round, 2.5, 3.5)
    run_while(round, function() return boss.x == 12 end)
    local time = 0
    while boss.x > 5 and time < 5 do
      round:update(DT, intent())
      time = time + DT
    end
    equal(math.abs(time - 6 / speed) < 0.2, true, "six Cells in " .. time)
  end
end

tests["gatekeeper: a new Capture turns it around, but not on a bridge"] = function()
  local round, boss = gate_round(12, 2)
  call(round, 2.5, 3.5)
  run_while(round, function() return boss.x > 11 end)
  call(round, 17.5, 3.5)
  local farthest = boss.x
  for _ = 1, 3 / DT do
    round:update(DT, intent())
    farthest = math.min(farthest, boss.x)
  end
  equal(farthest, 5, "it finished crossing")
  round, boss = gate_round(16, 2)
  call(round, 2.5, 3.5)
  run_while(round, function() return boss.x > 14 end)
  call(round, 17.5, 3.5)
  run(round, 2)
  equal(boss.x >= 14, true, "it turned around")
end

tests["gatekeeper: it avoids a bridge that is all yours, unless there is no other way"] = function()
  for _, case in ipairs({ { false, false, "top" }, { true, false, "bottom" }, { true, true, "top" } }) do
    local round = gate_round(14, 2)
    if case[1] then own(round, patch_cells(TOP)) end
    if case[2] then own(round, patch_cells(BOTTOM)) end
    call(round, 2.5, 3.5)
    equal(bridge_taken(round), case[3], "bridge")
  end
  local round = gate_round(14, 2)
  own(round, patch_cells(TOP))
  let_fall(round, BOTTOM)
  round.boss.x, round.boss.y = 14, 2
  call(round, 2.5, 3.5)
  equal(bridge_taken(round), "top", "with the other bridge gone")
end

-- Lure it onto the top bridge, all yours or without `missing` of its Cells.
local function lure(round, missing)
  local boss = round.boss
  boss.x, boss.y, boss.from_x, boss.from_y = 12, 2, 12, 2
  own(round, patch_cells(BOTTOM))
  own(round, patch_cells(TOP))
  if missing then round.board:erase({ missing }) end
  call(round, 2.5, 3.5)
end

-- Its whole body has just arrived on the top bridge.
local function put_on_bridge(boss)
  boss.x, boss.from_x, boss.y, boss.from_y, boss.glide = 9, 9, 2, 2, 1
  boss.crossing, boss.bridge, boss.mood = true, TOP, "walking"
end

tests["gatekeeper: a bridge that is all yours falls under its whole body, and comes back without your color"] = function()
  local round, boss = gate_round()
  lure(round)
  run_while(round, function() return boss.x > 10 end)
  run(round, 0.2)
  equal(boss.toughness, 3, "toughness with a part of it still off the bridge")
  local fell = saw(round, 1, {}, "gatekeeper_fell")
  equal(fell, true, "it fell")
  equal(boss.toughness, 2, "toughness")
  equal(boss:is_on_floor(), false, "on the floor")
  for _, cell in ipairs(patch_cells(TOP)) do equal(round.board:has_floor(cell.x, cell.y), false, "floor") end
  run(round, 7.8)
  equal(round.board:has_floor(8, 2), false, "floor just before 8 s")
  equal(saw(round, 0.4, {}, "bridge_returned"), true, "the bridge is back")
  equal(round.board:has_floor(8, 2), true, "floor")
  equal(owned_at(round, patch_cells(TOP)), 0, "Cells of yours on it")
  equal(owned_at(round, patch_cells(BOTTOM)), 12, "Cells of yours on the other")
end

tests["gatekeeper: a bridge with one Cell missing holds"] = function()
  local round, boss = gate_round()
  round.board.capture = function() end
  lure(round, { x = 11, y = 4 })
  equal(bridge_taken(round), "top", "bridge")
  run(round, 4)
  equal(boss.toughness, 3, "toughness")
  equal(boss.x <= 5, true, "on the other side")
end

tests["gatekeeper: below a Share of 30% its Armor is closed, and your bridge holds it"] = function()
  for cells, toughness in pairs({ [49] = 3, [50] = 2 }) do -- of 164
    local round, boss = gate_round()
    round.board.armor = GATE_BOARD.armor
    lure(round)
    own_first(round, cells)
    local held = 0
    for _ = 1, 4 / DT do
      round:update(DT, intent())
      held = held + count_events(round, "gatekeeper_held")
    end
    equal(boss.toughness, toughness, "toughness with " .. cells .. " Cells")
    equal(held, toughness == 3 and 1 or 0, "told that the bridge held")
  end
end

tests["gatekeeper: a Capture that finishes the bridge under it lets it fall at once"] = function()
  local round, boss = gate_round()
  lure(round, { x = 11, y = 4 })
  round.players[1].ranks.laser = 3
  run_while(round, function() return boss.x > 9 end)
  boss:struck(round, round.players[1])
  run(round, 0.5)
  equal(boss.toughness, 3, "toughness before")
  round.board:claim(11, 4)
  run(round, 0.1)
  equal(boss.toughness, 2, "toughness")
end

-- It has fallen through the top bridge and is back up in the right hall, with the other
-- bridge all yours but for `missing`, and heard you on the left.
local function fallen_once(missing)
  local round, boss = gate_round()
  stand(round, 2, 6)
  lure(round)
  run_while(round, function() return boss.toughness == 3 end)
  if missing then round.board:erase({ missing }) end
  run_while(round, function() return boss.mood ~= "pacing" end)
  boss.x, boss.y, boss.from_x, boss.from_y, boss.glide = 12, 6, 12, 6, 1
  call(round, 2.5, 7.5)
  return round, boss
end

tests["gatekeeper: while the bridge it fell through is gone, it doesn't start onto the other if that is all yours"] = function()
  local round, boss = fallen_once()
  local steps = boss.step_count
  while not round.board:has_floor(TOP.x, TOP.y) do
    round:update(DT, intent())
    equal(boss.x >= 12, true, "in its hall")
  end
  equal(boss.step_count > steps + 3, true, "it paces")
  equal(bridge_taken(round), "top", "the bridge that is back")
  run_while(round, function() return boss.x > 5 end)
  equal(boss.toughness, 2, "toughness")
end

tests["gatekeeper: it still hears you and opens its gate in its hall while it can't cross"] = function()
  local round = fallen_once()
  call(round, 16, 6)
  equal(saw(round, 4, {}, "gate_opened"), true, "the gate")
  equal(round.board:has_floor(TOP.x, TOP.y), false, "the bridge is still gone")
end

tests["gatekeeper: after a fall it crosses at once by a bridge that isn't all yours"] = function()
  local round = fallen_once({ x = 11, y = 9 })
  equal(bridge_taken(round), "bottom", "bridge")
  equal(round.board:has_floor(TOP.x, TOP.y), false, "the other is still gone")
end

tests["gatekeeper: on its own Board it crosses both bridges, and falls through them until it is destroyed"] = function()
  local bridges = World2[3].collapse.bridges
  for _, bridge in ipairs(bridges) do
    local round, boss = gate_round(14, 4, World2[3])
    round.players[1].invulnerable = math.huge
    stand(round, 1, 1)
    for fall = 1, 3 do
      local toughness = boss.toughness
      run_while(round, function()
        for _, patch in ipairs(bridges) do own(round, patch_cells(patch)) end
        call(round, boss.x > 9 and 3.5 or 15.5, bridge.y + 1)
        return boss.toughness == toughness
      end)
      equal(boss.toughness, 3 - fall, "toughness after fall " .. fall)
    end
    run(round, GONE + 1)
    equal(round.calm and round.board.door ~= nil, true, "calm, with a Door")
  end
end

tests["gatekeeper: 3 s after a fall it is back up in the hall you aren't in"] = function()
  for _, column in ipairs({ 3, 16 }) do
    for seed = 1, 20 do
      math.randomseed(seed)
      local round, boss = gate_round()
      stand(round, column, 9)
      lure(round)
      run_while(round, function() return boss.toughness == 3 end)
      run(round, 2.8)
      equal(boss:is_on_floor(), false, "too early")
      equal(saw(round, 0.3, {}, "climbed"), true, "it has climbed up")
      equal(column == 3 and boss.x >= 12 or column == 16 and boss.x <= 5, true, "in the other hall")
    end
  end
end

tests["gatekeeper: you on its bridge take the usual Hit, and Dashers and Exploders are Dropped"] = function()
  local round, boss = gate_round()
  local far = add_dasher(round, 9, 3)
  local exploder = Exploder.new(7.5, 2.5)
  far.update, exploder.update = function() end, function() end
  table.insert(round.monsters, exploder)
  lure(round)
  put_on_bridge(boss)
  stand(round, 8, 4)
  round:update(DT, intent())
  equal(boss.toughness, 2, "toughness")
  equal(round.stats.hits, 1, "Hits")
  equal(#round.monsters, 0, "Monsters left")
  round, boss = gate_round()
  lure(round)
  put_on_bridge(boss)
  stand(round, 8, 4, 2)
  round.players[1].rotation = 2
  round:update(DT, intent())
  equal(round.lives .. "," .. round.players[1].size, "3,1", "Lives and Size")
  equal(round.board:has_floor(round.players[1].x, round.players[1].y), true, "floor under you")
end

-- Beat it by its own rules, and stop as the last bridge falls.
local function beaten_round()
  local round, boss = gate_round()
  boss.toughness = 1
  lure(round)
  run_while(round, function() return boss.toughness > 0 end)
  return round, boss
end

tests["gatekeeper: after its third fall everything is calm, and the Door is under that bridge once it is back"] = function()
  local round, boss = beaten_round()
  equal(boss.mood, "destroyed", "mood")
  equal(round.calm, true, "calm")
  run(round, 7.8)
  equal(round.board.door, nil, "Door while the bridge is gone")
  run(round, 0.4)
  local door = round.board.door
  equal(door ~= nil and door.x >= 8 and door.x <= 11 and door.y >= 2 and door.y <= 4, true, "Door under it")
  leave(round)
  equal(round.outcome, "cleared", "outcome")
end

tests["gatekeeper: what shakes or is gone at its end is there again, and nothing falls after it"] = function()
  local round, boss = gate_round()
  boss.toughness = 1
  let_fall(round, { x = 2, y = 5, w = 4, h = 3 })
  lure(round)
  put_on_bridge(boss)
  round.collapse:shake_for({}, { x = 15, y = 5, w = 3, h = 3 }, 1)
  round.collapse.wait = 0.5
  round:update(DT, intent())
  equal(round.calm, true, "calm")
  for _ = 1, 20 / DT do
    round:update(DT, intent())
    equal(count_events(round, "collapsed") + count_events(round, "shook"), 0, "new Collapses")
  end
  equal(fallen_cells(round), "", "fallen Cells")
end

tests["gatekeeper: it trembles for 1 s, then the gate is open for 2.5 s"] = function()
  local round, boss = gate_round(14, 5)
  call(round, 14.5, 5.5)
  until_mood(round, "trembling")
  local warned = until_mood(round, "pulling")
  equal(math.abs(warned - 1) < 0.05, true, "warning of " .. warned)
  local open = until_mood(round, "pacing")
  equal(math.abs(open - 2.5) < 0.05, true, "open for " .. open)
  equal(boss.x .. "," .. boss.y, "14,5", "where it heard you")
end

tests["gatekeeper: the open gate drags you in, and going through it costs a Life, on your Ground and with Shields"] = function()
  local round, boss = gate_round(14, 5)
  own_first(round, 180)
  stand(round, 15, 9, 2)
  open_gate(round)
  stand(round, 15, 9, 2)
  round.players[1].shields = 2
  local killer
  for _ = 1, 1.5 / DT do
    round:update(DT, intent())
    for _, event in ipairs(round.events) do if event.name == "lost_life" then killer = event.detail end end
  end
  equal(killer, "gate", "what took a Life")
  equal(round.lives, 2, "Lives")
  equal(boss.mood, "pacing", "the gate shut")
  equal(round.players[1].x .. "," .. round.players[1].y, "1,1", "where you start again")
end

tests["gatekeeper: the pull goes along the row or the column on which you are farther from it"] = function()
  for _, case in ipairs({ { 12, 5, "13,5" }, { 14, 10, "14,9" }, { 17, 10, "17,9" }, { 18, 5, "17,5" } }) do
    local round = gate_round(14, 5)
    stand(round, 1, 1)
    open_gate(round)
    stand(round, case[1], case[2])
    round:update(DT, intent())
    equal(cell_of(round.players[1]), case[3], "from " .. case[1] .. "," .. case[2])
    equal(round.players[1].dragged, true, "dragged")
  end
  local round = gate_round(14, 5) -- its middle is on (15, 6)
  open_gate(round)
  stand(round, 15, 1)
  round:update(DT, intent())
  equal(cell_of(round.players[1]), "15,2", "5 Cells away")
  stand(round, 9, 8)
  run(round, 0.5)
  equal(cell_of(round.players[1]), "9,8", "out of the circle")
end

tests["gatekeeper: being dragged over a Pit or a fallen patch costs a Life"] = function()
  for _, fallen in ipairs({ false, true }) do
    local round = gate_round(fallen and 14 or 5, fallen and 5 or 6)
    stand(round, 18, 1)
    open_gate(round)
    if fallen then round.board:let_fall({ { x = 15, y = 9 } }) end
    stand(round, fallen and 15 or 9, fallen and 10 or 4)
    local detail = detail_of(round, 1.5, {}, "lost_life")
    equal(detail, "gate_pit", "what took a Life")
    equal(round.lives, 2, "Lives")
  end
end

tests["gatekeeper: Invulnerable you aren't pulled, and lose no second Life"] = function()
  local round = gate_round(14, 5)
  open_gate(round)
  stand(round, 15, 9)
  round.players[1].invulnerable = math.huge
  run(round, 2)
  equal(cell_of(round.players[1]), "15,9", "where you are")
  equal(round.stats.hits, 0, "Hits")
end

tests["gatekeeper: steps away from the open gate are slower, and Speed helps"] = function()
  local times = {}
  for rank = 0, 3 do
    local round = gate_round(3, 2)
    stand(round, 16, 9)
    open_gate(round)
    stand(round, 6, 3)
    round.players[1].ranks.speed = rank
    round:update(DT, intent({ move_x = 1 }))
    times[rank] = 0
    while round.players[1].pull do
      round:update(DT, intent({ move_x = 1 }))
      times[rank] = times[rank] + DT
      if times[rank] > 2.5 then break end
    end
    equal(round.stats.hits, 0, "Hits")
    if rank > 0 then equal(times[rank] < times[rank - 1], true, "faster with Rank " .. rank) end
  end
  equal(times[0] > 3 / 6, true, "slower than usual: " .. times[0])
end

tests["gatekeeper: Dashers and Hunters are swallowed, and Dashers Dropped on the way"] = function()
  local round = gate_round(14, 5)
  add_dasher(round, 15, 9)
  add_hunter(round, 17.5, 9.5)
  table.insert(round.monsters, Exploder.new(17.5, 5.5))
  local far = add_dasher(round, 2, 9)
  open_gate(round)
  local eaten = 0
  for _ = 1, 2.4 / DT do
    round:update(DT, intent())
    eaten = eaten + count_events(round, "swallowed")
  end
  equal(eaten, 3, "swallowed")
  equal(#round.monsters == 1 and round.monsters[1] == far, true, "only the far one is left")
  round = gate_round(12, 6) -- its middle is on (13, 7)
  open_gate(round)
  add_dasher(round, 11, 4)
  equal(saw(round, 2, {}, "dropped"), true, "Dropped into the Pit")
end

tests["gatekeeper: a Monster that isn't swallowed goes on when the gate shuts"] = function()
  local round, boss = gate_round(14, 5)
  open_gate(round)
  boss.wait = 0.1
  local dasher = add_dasher(round, 15, 10)
  run(round, 0.05)
  equal(dasher.pulled, true, "pulled")
  run(round, 0.2)
  equal(dasher.pulled, nil, "pulled")
  run(round, 1)
  equal(dasher.x % 1 .. "," .. dasher.y % 1, "0.5,0.5", "on the middle of a Cell")
end

tests["gatekeeper: it stops beside you and warns you, also if you go on with your Captures, for every Form"] = function()
  for size = Forms.DOT, Forms.SQUARE do
    for seed = 1, 4 do
      math.randomseed(seed)
      local round = Round.new(World2[3])
      round.spawn_wait, round.collapse.wait = math.huge, math.huge
      stand(round, 4, 5, size)
      local warned = false
      for _ = 1, 20 / DT do
        round.board.owned, round.board.owned_count = {}, 0 -- so that you go on with the Noise
        round:update(DT, intent({ capture = true }))
        warned = warned or count_events(round, "gate_warning") > 0
        if warned or round.stats.hits > 0 then break end
      end
      equal(round.stats.hits, 0, "Hits before the warning, as " .. Forms.name(size))
      equal(warned, true, "the warning, as " .. Forms.name(size))
    end
  end
end

tests["gatekeeper: its touch costs a Life, but only a push when you are Safe"] = function()
  for _, safe in ipairs({ true, false }) do
    local round = gate_round(14, 5)
    if safe then own_first(round, 180) end
    stand(round, 15, 6, 2)
    local detail = detail_of(round, 0.05, {}, "lost_life")
    equal(detail, not safe and "touch" or nil, "what took a Life")
    equal(round:is_under_boss(round.players[1]), false, "under it")
  end
end

tests["gatekeeper: a shot Stuns it once between two openings, and never while the gate is open"] = function()
  for rank = 1, 3 do
    local round, boss = gate_round(14, 5)
    round.players[1].ranks.laser = rank
    boss:struck(round, round.players[1])
    run(round, rank - 0.1)
    equal(boss.mood, "stunned", "mood near the end at Rank " .. rank)
    run(round, 0.2)
    equal(boss.mood, "pacing", "mood after it")
    boss:struck(round, round.players[1])
    equal(boss.mood, "pacing", "mood after another shot")
    open_gate(round)
    boss:struck(round, round.players[1])
    equal(boss.mood, "pulling", "mood while the gate is open")
    until_mood(round, "pacing")
    boss:struck(round, round.players[1])
    equal(boss.mood, "stunned", "mood after the next one")
    equal(boss.toughness, 3, "toughness")
  end
end

tests["gatekeeper: after 6 s without a Noise it opens the gate in the hall where you own most, each time elsewhere"] = function()
  for _, case in ipairs({ { x = 13, name = "right" }, { x = 3, name = "left" } }) do
    local round, boss = gate_round(14, 5)
    own(round, patch_cells({ x = case.x, y = 7, w = 3, h = 3 }))
    stand(round, case.x == 13 and 1 or 18, 1)
    local quiet, x, y = 0, nil, nil
    while boss.mood == "pacing" and quiet < 10 do
      round:update(DT, intent())
      quiet = quiet + DT
    end
    equal(quiet >= 5.9 and quiet < 6.5, true, "patience of " .. quiet)
    for _ = 1, 4 do
      until_mood(round, "pulling")
      equal(boss.x >= 12 and "right" or boss.x <= 5 and "left", case.name, "hall")
      equal(boss.x == x and boss.y == y, false, "the same spot again")
      x, y = boss.x, boss.y
      until_mood(round, "pacing")
    end
  end
end

-- Finish a Capture on (x, y) right now.
local function finish_capture(round, x, y)
  stand(round, x, y)
  round.board:erase({ { x = x, y = y } })
  round.board:capture({ { x = x, y = y } }, 0.999)
  round:update(DT, intent({ capture = true }))
  equal(count_events(round, "captured"), 1, "Captures finished")
end

tests["gatekeeper: a Capture finished while it trembles or its gate is open is answered afterwards, the last one first"] = function()
  for _, mood in ipairs({ "trembling", "pulling" }) do
    local round, boss = gate_round(15, 7)
    stand(round, 1, 1)
    call(round, 15.5, 7.5)
    until_mood(round, mood)
    finish_capture(round, 3, 9)
    finish_capture(round, 3, 3)
    stand(round, 1, 10)
    equal(boss.mood, mood, "mood")
    if mood == "trembling" then until_mood(round, "pulling") end
    equal(boss.x .. "," .. boss.y, "15,7", "where the gate opens")
    until_mood(round, "pacing")
    until_mood(round, "trembling")
    equal(boss.x .. "," .. boss.y, "2,2", "where it goes next")
    until_mood(round, "pacing")
    run(round, 1)
    equal(boss.mood, "pacing", "each Capture is answered once")
  end
end

tests["gatekeeper: a Capture finished while it falls, is gone or climbs is answered afterwards"] = function()
  for _, mood in ipairs({ "falling", "gone", "climbing" }) do
    local round, boss = gate_round()
    stand(round, 2, 9)
    lure(round)
    until_mood(round, mood)
    finish_capture(round, 16, 3)
    stand(round, 18, 10) -- out of its way
    equal(boss.mood, mood, "mood")
    until_mood(round, "trembling")
    equal(boss.x .. "," .. boss.y, "15,2", "where it goes, after " .. mood)
  end
end

tests["gatekeeper: a Capture you give up while it trembles brings it nowhere"] = function()
  local round, boss = gate_round(15, 7)
  stand(round, 3, 3)
  call(round, 15.5, 7.5)
  until_mood(round, "trembling")
  run(round, 0.5, { capture = true })
  until_mood(round, "pacing")
  run(round, 2)
  equal(boss.mood, "pacing", "mood")
end

tests["gatekeeper: with no way across it paces in its hall until there is one"] = function()
  local round, boss = gate_round(14, 5)
  round.collapse:drop(TOP)
  round.collapse:drop(BOTTOM)
  round.board:let_fall(patch_cells(TOP))
  round.board:let_fall(patch_cells(BOTTOM))
  call(round, 2.5, 5.5)
  for _ = 1, 7.5 / DT do
    round:update(DT, intent())
    equal(boss.mood, "pacing", "mood")
  end
  equal(bridge_taken(round) ~= "none", true, "it crosses once a bridge is back")
end

tests["gatekeeper: what it stands on, or needs on its way across, falls only once it has gone"] = function()
  local round, boss = gate_round(12, 2)
  call(round, 2.5, 3.5)
  run_while(round, function() return boss.x > 11 end)
  round.collapse:shake_for({}, { x = 8, y = 2, w = 3, h = 3 }, 0.2)
  for _ = 1, 3 / DT do
    round:update(DT, intent())
    for _, cell in ipairs(boss:cells()) do equal(round.board:has_floor(cell.x, cell.y), true, "floor under it") end
  end
  run(round, 0.2)
  equal(round.board:has_floor(8, 2), false, "floor behind it")
end

tests["gatekeeper: while its bridge is gone nothing else that would cut off more can fall"] = function()
  for row = 7, 9 do
    local round, boss = gate_round()
    lure(round)
    local exploder = add_exploder(round, 9, row) -- on the other bridge
    exploder.fall = round.collapse:shake_for(exploder, { x = 8, y = row - 1, w = 3, h = 3 }, SWELLS)
    exploder.mood = "swelling"
    put_on_bridge(boss)
    round:update(DT, intent())
    equal(boss.toughness, 2, "toughness")
    equal(saw(round, 0.1, {}, "burst") or exploder.mood == "swelling", false, "it swells on at row " .. row)
    equal(round.collapse:may_take(BOTTOM), false, "the last bridge")
    run(round, 7)
    equal(round.board:is_all_solid_ground(patch_cells(BOTTOM)), true, "the last bridge still stands")
  end
end

tests["gatekeeper: ordinary Collapses stay inside the halls"] = function()
  local round = gate_round()
  for _ = 1, 200 do
    local patch = round.collapse:pick()
    equal(patch.x + patch.w <= 8 or patch.x >= 12, true, "in a hall")
  end
end

tests["gatekeeper: each fall brings more Monsters, and the first an Exploder"] = function()
  for i, expected in ipairs({ "3,1,0", "4,2,1", "5,4,1" }) do
    local round = gate_round()
    round.boss.toughness = 4 - i
    round.boss.update = function() end
    round.spawn_wait = 0
    local most = { dasher = 0, hunter = 0, exploder = 0 }
    for _ = 1, 40 / DT do
      round:update(DT, intent())
      local count = { dasher = 0, hunter = 0, exploder = 0 }
      for _, monster in ipairs(round.monsters) do count[monster.kind] = count[monster.kind] + 1 end
      for kind, number in pairs(count) do most[kind] = math.max(most[kind], number) end
      round.players[1].invulnerable = 1
    end
    equal(most.dasher .. "," .. most.hunter .. "," .. most.exploder, expected, "after " .. i - 1 .. " falls")
  end
end

tests["gatekeeper: it never stands on your first Cell, however you call it"] = function()
  local round, boss = gate_round(4, 4)
  stand(round, 16, 9)
  call(round, 0.5, 0.5)
  for _ = 1, 6 / DT do
    round:update(DT, intent())
    equal(boss:covers(1, 1), false, "on it")
  end
end

tests["gatekeeper: it doesn't open its gate while a fallen patch shuts you in with it"] = function()
  local round, boss = gate_round(1, 4)
  stand(round, 1, 1)
  let_fall(round, { x = 4, y = 1, w = 4, h = 3 }) -- you are in the three columns left of it
  round.board:let_fall(patch_cells({ x = 4, y = 4, w = 1, h = 1 }))
  boss.x, boss.y, boss.from_x, boss.from_y = 1, 4, 1, 4
  for _ = 1, 7 / DT do
    call(round, 1.5, 4.5)
    round:update(DT, intent())
    equal(boss.mood == "trembling", false, "it trembles")
  end
  equal(saw(round, 5, {}, "gate_warning"), true, "it does once the floor is back")
end

tests["gatekeeper: after you lost a Life it hears nothing for a moment"] = function()
  local round, boss = gate_round(14, 5)
  boss:life_lost(round)
  stand(round, 3, 8)
  run(round, 1.4, { capture = true })
  equal(boss.heard, nil, "what it heard at once")
  run(round, 2)
  stand(round, 5, 8)
  run(round, 0.2, { capture = true })
  equal(boss.heard ~= nil, true, "what it heard later")
end

-- The steps of the shortest way out of the gate's reach, over floor and around its body.
local function way_out(round, x, y)
  local boss, board = round.boss, round.board
  local cx, cy = boss:cells_centre()
  local seen, queue, place = { [board:index(x, y)] = true }, { { x = x, y = y } }, 1
  while queue[place] do
    local spot = queue[place]
    place = place + 1
    if util.vec_dist({ x = spot.x - 0.5, y = spot.y - 0.5 }, { x = cx, y = cy }) > Tuning.gatekeeper_reach then
      local steps = {}
      while spot.before do
        table.insert(steps, 1, { x = spot.x - spot.before.x, y = spot.y - spot.before.y })
        spot = spot.before
      end
      return steps
    end
    for _, side in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
      local nx, ny = spot.x + side[1], spot.y + side[2]
      local i = board:index(nx, ny)
      if board:has_floor(nx, ny) and not seen[i] and not boss:covers(nx, ny) then
        seen[i] = true
        table.insert(queue, { x = nx, y = ny, before = spot })
      end
    end
  end
end

-- From every Cell in reach of its gate at (left, top), walk out from the moment it trembles.
-- Its reach stays the same for you and it stays where it is, whatever you do.
local function escape_all(left, top)
  local round, boss = gate_round(left, top, World2[3])
  local reach, player, tried = Tuning.gatekeeper_reach, round.players[1], 0
  for y = 1, Board.ROWS do
    for x = 1, Board.COLS do
      local far = util.vec_dist({ x = x - 0.5, y = y - 0.5 }, { x = left + 0.5, y = top + 0.5 }) > reach
      if not far and round.board:has_floor(x, y) and not boss:covers(x, y) then
        tried = tried + 1
        boss.mood, boss.wait, boss.target = "trembling", Tuning.gatekeeper_warning, nil
        round.players[1].pull = nil
        stand(round, x, y)
        local steps, what = way_out(round, x, y), ("%d,%d with its body at %d,%d"):format(x, y, left, top)
        equal(steps ~= nil, true, "a way out from " .. what)
        local time = 0
        for _, side in ipairs(steps) do
          local to_x, to_y = player.x + side.x, player.y + side.y
          while cell_of(player) ~= to_x .. "," .. to_y do
            round:update(1 / 30, intent({ move_x = side.x, move_y = side.y }))
            time = time + 1 / 30
            equal(round.stats.hits, 0, "Hits from " .. what)
            if time > 5 then error("stuck from " .. what) end
          end
        end
        equal(time < 3.5, true, "out before it shuts, from " .. what)
      end
    end
  end
  return tried
end

-- All the texts and hints that show within that time.
local function texts_during(round, juice, seconds, command)
  local said = {}
  for _ = 1, util.round(seconds / DT) do
    round:update(DT, intent(command))
    Feedback.update(juice, round, DT)
    if juice.hint then said[juice.hint.text] = true end
    for _, float in ipairs(juice.floats) do said[float.text] = true end
  end
  return said
end

tests["gatekeeper: the screen says what took a Life"] = function()
  for text, spot in pairs({ ["OUT THROUGH THE GATE! -1 LIFE"] = { 15, 9 }, ["PULLED OFF THE FLOOR! -1 LIFE"] = { 11, 6 } }) do
    local round = gate_round(14, 5)
    open_gate(round)
    stand(round, spot[1], spot[2])
    if spot[1] == 11 then round.board:let_fall({ { x = 12, y = 6 } }) end
    equal(texts_during(round, Feedback.new(), 1.5)[text], true, text)
  end
  local round = gate_round(14, 5)
  stand(round, 15, 6)
  equal(texts_during(round, Feedback.new(), 0.2)["TOUCHED IT! -1 LIFE"], true, "by touch")
end

tests["gatekeeper: the screen explains its hearing, its gate, its Armor and its falls"] = function()
  local round, juice = gate_round(14, 5), Feedback.new()
  call(round, 16, 8)
  local said = texts_during(round, juice, 4)
  equal(said["IT HEARS EVERY CAPTURE AND COMES FOR YOU!"], true, "hearing")
  equal(said["THE GATE OPENS! LEAVE THE RED CIRCLE!"], true, "the warning")
  equal(said["WALK AGAINST THE PULL OR YOU'RE OUT!"], true, "the pull")

  round, juice = gate_round(), Feedback.new()
  lure(round)
  said = texts_during(round, juice, 13)
  equal(said["IT FELL! 1 OF 3"], true, "the fall")
  equal(said["THE BRIDGE IS BACK, BUT NOT YOURS ANY MORE!"], true, "the bridge")

  round, juice = gate_round(), Feedback.new()
  round.board.armor = 0.3
  lure(round)
  own_first(round, 40)
  said = texts_during(round, juice, 4)
  equal(said["ARMORED"], true, "a bridge that holds")
  equal(said["CAPTURE 30% TO OPEN THE GATEKEEPER'S ARMOR!"], true, "why")
  own_first(round, 60)
  said = texts_during(round, juice, 0.1)
  equal(said["ARMOR OPEN! LURE IT ONTO A BRIDGE ALL YOURS!"], true, "its Armor open")
end

-- One test for each column it can stand on, as the engine stops a frame that takes too long.
for left = 1, 16 do
  if left <= 5 or left >= 12 then
    tests["gatekeeper: you get out of its gate from every Cell without Speed, column " .. left] = function()
      local tried = 0
      for top = 1, Board.ROWS - 2 do
        if left > 1 or top > 1 then tried = tried + escape_all(left, top) end
      end
      equal(tried > 100, true, "Cells tried")
    end
  end
end

-- The cross of 3-1, where nothing arrives and the first Heart only comes when a test says so.
local function blight_round()
  local round = Round.new(World3[1])
  round.spawn_wait = math.huge
  round.board.shards = {}
  round.blight.wait = math.huge
  return round
end

-- Your Ground from (left, top) to (right, bottom).
local function own_area(round, left, top, right, bottom)
  for y = top, bottom do
    for x = left, right do round.board:claim(x, y) end
  end
end

local function count_blight(round)
  local count = 0
  for y = 1, Board.ROWS do
    for x = 1, Board.COLS do
      if round.board:is_blight(x, y) then count = count + 1 end
    end
  end
  return count
end

tests["3-1: a cross of 120 Cells, and you start on the first Cell of its left arm"] = function()
  local round = blight_round()
  equal(round.board.floor_count, 120, "Cells")
  equal(round.players[1].x .. "," .. round.players[1].y, "1,4", "where you start")
  equal(round.board:owns(1, 4), true, "that Cell is yours")
end

tests["3-1: a lost Life puts you back at its start"] = function()
  local round = blight_round()
  stand(round, 9, 5)
  round:hurt_player(round.players[1])
  equal(round.lives, Tuning.lives[1] - 1, "lives")
  equal(round.players[1].x .. "," .. round.players[1].y, "1,4", "where you start again")
end

-- Both arms and the middle are yours down to row 5, and you stand far away from the Heart at (12, 5).
local function heart_round()
  local round = blight_round()
  own_area(round, 6, 4, 18, 5)
  stand(round, 1, 7)
  round.blight:beat_at(12, 5)
  return round
end

tests["heart: the first warning waits until you own 12 Cells, and is on the edge of your Ground"] = function()
  local round = blight_round()
  round.blight.wait = 0
  own_area(round, 1, 4, 11, 4)
  equal(saw(round, 3, nil, "heart_warned"), false, "a warning with 11 Cells")
  own_area(round, 1, 5, 11, 6)
  stand(round, 14, 7)
  equal(saw(round, 3, nil, "heart_warned"), true, "a warning with 33")
  local heart = round.blight.heart
  equal(round.board:owns(heart.x, heart.y), true, "on your Ground")
  local at_edge = heart.x == 11 or heart.y == 6 or heart.y == 4 and heart.x > 5
  equal(at_edge, true, ("(%d, %d) is next to free floor"):format(heart.x, heart.y))
end

tests["heart: it warns for 3 s, then takes its Cell"] = function()
  local round = blight_round()
  own_area(round, 6, 4, 11, 5)
  stand(round, 1, 7)
  round.blight:warn_at(8, 5)
  run(round, 2.9)
  equal(count_blight(round), 0, "Blight during the warning")
  run(round, 0.2)
  equal(round.board:is_blight(8, 5), true, "the Heart's Cell is Blight")
  equal(round.board:owns(8, 5), false, "it isn't yours any more")
end

tests["heart: Blight creeps over about 20 Cells of your Ground in 15 s, then the Heart withers"] = function()
  local round = heart_round()
  local before = round.board.owned_count
  run(round, 14.9)
  equal(round.blight.heart ~= nil, true, "the Heart after 14.9 s")
  equal(saw(round, 0.2, nil, "withered"), true, "it withers")
  equal(round.blight.heart, nil, "the Heart after 15.1 s")
  local taken = count_blight(round)
  equal(taken >= 18 and taken <= 24, true, taken .. " Cells taken")
  equal(before - round.board.owned_count, taken - 1, "Ground lost since its own Cell")
  run(round, 5)
  equal(count_blight(round), taken, "Blight 5 s later")
end

tests["heart: the next one comes 15 to 20 s after it is gone, one at a time"] = function()
  local round = heart_round()
  own_area(round, 6, 6, 18, 6)
  run(round, 15.1)
  equal(saw(round, 14.5, nil, "heart_warned"), false, "a warning too soon")
  equal(saw(round, 5.5, nil, "heart_warned"), true, "a warning")
end

tests["heart: they come sooner after one another as your Share grows"] = function()
  local steps = { { rows = 5, least = 15, most = 20 }, { rows = 7, least = 12, most = 16 }, { rows = 10, least = 8, most = 12 } }
  for _, step in ipairs(steps) do
    for _ = 1, 5 do
      local round = blight_round()
      own_area(round, 10, 1, 13, step.rows) -- 4 Cells in each row, out of 120 with your start: 18%, 24% and 34%
      if step.rows == 10 then own_area(round, 6, 1, 9, 3) end -- 44%
      stand(round, 1, 7)
      round.blight:lose_heart()
      equal(saw(round, step.least - 0.1, nil, "heart_warned"), false, step.rows .. " rows, before " .. step.least .. " s")
      equal(saw(round, step.most - step.least + 0.2, nil, "heart_warned"), true, step.rows .. " rows, by " .. step.most .. " s")
    end
  end
end

tests["heart: the time to the next one goes by while you own too little for it"] = function()
  local round = heart_round()
  round.blight:lose_heart()
  round.board:erase({ { x = 6, y = 4 }, { x = 7, y = 4 }, { x = 8, y = 4 }, { x = 9, y = 4 }, { x = 10, y = 4 }, { x = 11, y = 4 } })
  round.board:erase({ { x = 6, y = 5 }, { x = 7, y = 5 }, { x = 8, y = 5 }, { x = 9, y = 5 }, { x = 10, y = 5 }, { x = 11, y = 5 } })
  round.board:erase({ { x = 14, y = 4 }, { x = 15, y = 4 }, { x = 16, y = 4 } })
  equal(round.board.owned_count < 12, true, "less than 12 Cells")
  equal(saw(round, 21, nil, "heart_warned"), false, "a warning with so few")
  own_area(round, 6, 4, 11, 5)
  equal(saw(round, 0.1, nil, "heart_warned"), true, "a warning with enough again")
end

tests["heart: Blight takes neither free floor nor Pits nor the Cell you start on"] = function()
  local round = blight_round()
  own_area(round, 1, 4, 5, 4)
  stand(round, 14, 7)
  round.blight:beat_at(4, 4)
  run(round, 14)
  equal(count_blight(round), 4, "Blight")
  equal(round.board:owns(1, 4), true, "your start")
end

tests["heart: Blight can't take the Cells under your body, so you can block a passage"] = function()
  local round = blight_round()
  own_area(round, 6, 4, 12, 4)
  round.blight:beat_at(12, 4)
  stand(round, 9, 4)
  run(round, 14)
  equal(round.board:owns(9, 4), true, "the Cell under you")
  equal(count_blight(round), 3, "Blight, all on the far side of you")
end

tests["heart: one you stand on waits until you step off"] = function()
  local round = blight_round()
  own_area(round, 6, 4, 11, 5)
  stand(round, 8, 5)
  round.blight:warn_at(8, 5)
  run(round, 5)
  equal(count_blight(round), 0, "Blight while you stand there")
  stand(round, 1, 7)
  run(round, 0.1)
  equal(round.board:is_blight(8, 5), true, "Blight once you are gone")
end

tests["heart: it leaves a Door you have found alone"] = function()
  local round = blight_round()
  own_area(round, 6, 4, 9, 4)
  stand(round, 1, 7)
  round.board.door = { x = 8, y = 4 }
  round.blight:beat_at(9, 4)
  run(round, 14)
  equal(round.board:is_door_found(), true, "the Door is still found")
  equal(count_blight(round), 1, "Blight")
end

tests["heart: Boards that name none have none"] = function()
  equal(Round.new().blight, nil, "on board 1")
  equal(Round.new(World2[1]).blight, nil, "on 2-1")
end

tests["blight: you aren't Safe on it, and your Share falls"] = function()
  local round = heart_round()
  local before = round.board:share()
  stand(round, 12, 5)
  equal(round.players[1]:is_safe(round.board), false, "Safe on the Heart")
  run(round, 0.8)
  equal(round.board:share() < before, true, "a smaller Share")
end

tests["blight: a Door that can be found stays so when your Share falls"] = function()
  local round = blight_round()
  own_area(round, 6, 1, 13, 8)
  own_area(round, 14, 4, 18, 5)
  stand(round, 1, 7)
  run(round, DT)
  equal(round.board.door ~= nil, true, "a Door at the Goal")
  round.blight:beat_at(9, 5)
  run(round, 5)
  equal(round.board:is_goal_reached(), false, "still at the Goal")
  equal(round.board.door ~= nil, true, "still a Door")
end

tests["blight: while any part of you is on it, Monsters come from the far end of the Board"] = function()
  for _, on_blight in ipairs({ true, false }) do
    local round = blight_round()
    own_area(round, 6, 4, 12, 4)
    round.blight:beat_at(9, 4)
    round.blight.heart.pace = math.huge
    stand(round, on_blight and 8 or 6, 4, 2) -- a Line covers its Cell and the one to its right
    round.players[1].invulnerable = math.huge
    local hunter, dasher = add_hunter(round, 17.5, 6.5), add_dasher(round, 18, 7)
    run(round, 2 * DT)
    equal(hunter.mood == "angry", on_blight, "the Hunter comes")
    equal(dasher.mood == "lining_up" or dasher.mood == "aiming", on_blight, "the Dasher comes")
  end
end

tests["blight: off it again, the Hunter that came loses you"] = function()
  local round = blight_round()
  own_area(round, 6, 4, 12, 4)
  round.blight:beat_at(9, 4)
  round.blight.heart.pace = math.huge
  stand(round, 9, 4)
  local hunter = add_hunter(round, 17.5, 6.5)
  run(round, 0.1)
  equal(hunter.mood, "angry", "on Blight")
  stand(round, 7, 4)
  run(round, 0.1)
  equal(hunter.mood, "curious", "on your Ground")
end

tests["blight: an Exploder comes for you too"] = function()
  local round = Round.new(EXPLODER_BOARD)
  round.spawn_wait, round.collapse.wait = math.huge, math.huge
  stand(round, 3, 3)
  round.board:blight(3, 3, {})
  local exploder = Exploder.new(17.5, 8.5)
  table.insert(round.monsters, exploder)
  run(round, 2 * DT)
  equal(exploder.mood, "coming", "the Exploder")
end

tests["blight: you capture it like free floor, but it gives no Points again"] = function()
  local round = heart_round()
  run(round, 15.1)
  local cell
  for x = 6, 18 do
    if round.board:is_blight(x, 5) then cell = x end
  end
  stand(round, cell, 5)
  run(round, 1.7, { capture = true })
  equal(round.board:owns(cell, 5), true, "yours again")
  equal(round.board:is_blight(cell, 5), false, "still Blight")
  equal(round.points, 0, "Points")
end

-- Stand on the Heart and capture it, which takes a Dot without Ranks 1.6 s.
local function purge(round)
  stand(round, 12, 5)
  round.players[1].invulnerable = math.huge
  run(round, 1.7, { capture = true })
end

tests["purge: capturing the Heart gives back all it took"] = function()
  local round = heart_round()
  local before = round.board.owned_count + 1 -- with the Heart's Cell
  run(round, 6)
  equal(count_blight(round) > 5, true, "Blight after 6 s")
  purge(round)
  equal(count_blight(round), 0, "Blight after the Purge")
  equal(round.board.owned_count, before, "Ground")
  equal(round.blight.heart, nil, "the Heart")
  equal(round.points, 0, "Points")
end

tests["purge: Cells taken more than 10 s ago stay Blight"] = function()
  local round = heart_round()
  run(round, 12)
  local taken = count_blight(round)
  purge(round)
  local left = count_blight(round)
  equal(left >= 4 and left <= 6, true, left .. " Cells have set of " .. taken)
end

tests["purge: once the Heart has withered, capturing its Cell gives back nothing else"] = function()
  local round = heart_round()
  run(round, 15.1)
  local taken = count_blight(round)
  purge(round)
  equal(count_blight(round), taken - 1, "Blight")
end

tests["purge: it destroys every Monster on the fresh Blight, two steps each, and no other"] = function()
  local round = heart_round()
  run(round, 6)
  local on = {}
  for y = 4, 5 do
    for x = 6, 18 do
      if round.board:is_blight(x, y) and math.abs(x - 12) > 1 then table.insert(on, { x = x, y = y }) end
    end
  end
  stand(round, 12, 5)
  round.players[1].invulnerable = math.huge
  run(round, 1.55, { capture = true })
  local hunter, dasher = add_hunter(round, on[1].x - 0.5, on[1].y - 0.5), add_dasher(round, on[#on].x, on[#on].y)
  local far = add_hunter(round, 9.5, 9.5)
  run(round, 0.1, { capture = true })
  equal(hunter.dead, true, "the Hunter on it")
  equal(dasher.dead, true, "the Dasher on it")
  equal(far.dead, nil, "the Hunter elsewhere")
  equal(#round.monsters, 1, "Monsters left")
  equal(round.spree.multiplier, 5, "the Multiplier, from one")
end

tests["purge: a Monster on Blight that has set lives"] = function()
  local round = heart_round()
  run(round, 11)
  local old
  for x = 11, 13, 2 do
    if round.board:is_blight(x, 5) then old = x end
  end
  local dasher = add_dasher(round, old, 5)
  dasher.pulled = true -- it stays there
  round.board.blighted[round.board:index(old, 5)].age = 11
  purge(round)
  equal(dasher.dead, nil, "the Dasher")
end

tests["purge: the wait for the next Heart follows the Share it gives back"] = function()
  local round = heart_round() -- 27 Cells, a Share of 22%, but less before the Purge
  run(round, 3)
  purge(round)
  stand(round, 1, 7)
  equal(saw(round, 11.8, nil, "heart_warned"), false, "too soon")
  equal(saw(round, 4.4, nil, "heart_warned"), true, "a warning")
end

tests["purge: it can take you to the Goal"] = function()
  local round = blight_round()
  own_area(round, 6, 1, 13, 8)
  own_area(round, 14, 4, 18, 4)
  own_area(round, 14, 5, 15, 5)
  equal(round.board:is_goal_reached(), true, "72 Cells are the Goal")
  round.blight:beat_at(12, 5)
  stand(round, 1, 7)
  run(round, 5)
  equal(round.board.door, nil, "a Door before it")
  purge(round)
  equal(round.board.door ~= nil, true, "a Door after it")
end

tests["purge: a Shard that hid under Blight is yours"] = function()
  local round = heart_round()
  run(round, 3)
  for x = 11, 13, 2 do
    if round.board:is_blight(x, 5) then round.board.shards[round.board:index(x, 5)] = true end
  end
  local hidden = 0
  for _ in pairs(round.board.shards) do hidden = hidden + 1 end
  purge(round)
  equal(hidden > 0, true, "a Shard under Blight")
  equal(round.players[1].bar.lit, hidden, "lit Slot")
end

-- The winding path of 3-2, where nothing arrives and no Heart comes.
local function winding_round()
  local round = Round.new(World3[2])
  round.spawn_wait = math.huge
  round.board.shards = {}
  round.blight.wait = math.huge
  return round
end

local function add_blighter(round, x, y)
  local blighter = Blighter.new(x - 0.5, y - 0.5)
  table.insert(round.monsters, blighter)
  return blighter
end

local function cell_under(monster) return math.floor(monster.x) + 1, math.floor(monster.y) + 1 end

tests["3-2: one winding path of 152 Cells, with Hearts"] = function()
  local round = winding_round()
  equal(round.board.floor_count, 152, "Cells")
  equal(round.players[1].x .. "," .. round.players[1].y, "1,1", "where you start")
  equal(round.blight ~= nil, true, "Hearts")
end

tests["blighter: it walks to your Ground and leaves a trail of Blight there"] = function()
  local round = winding_round()
  own_area(round, 14, 4, 18, 6)
  local before = round.board.owned_count
  local blighter = add_blighter(round, 14, 9)
  run(round, 12)
  local taken = count_blight(round)
  equal(taken >= 4, true, taken .. " Cells of Blight")
  local lost = before - round.board.owned_count
  equal(lost >= 4 and lost <= taken, true, lost .. " Cells of Ground lost")
  equal(round.board:blight_taker(cell_under(blighter)), nil, "what took the Cell it is on")
end

tests["blighter: it hurries over Blight to what it can still take"] = function()
  local round = winding_round()
  for y = 1, 10 do
    for x = 14, 18 do round.board:blight(x, y, {}) end
  end
  local before = count_blight(round)
  add_blighter(round, 14, 9) -- 9 steps away from the nearest free Cell
  run(round, 5)
  equal(count_blight(round) > before, true, "more Blight after 5 s")
end

tests["blighter: a Cell turns only as it steps off it"] = function()
  local round = winding_round()
  own_area(round, 14, 5, 18, 5)
  local blighter = add_blighter(round, 14, 5)
  local x, y = cell_under(blighter)
  for _ = 1, 600 do
    run(round, DT)
    local now_x, now_y = cell_under(blighter)
    if now_x ~= x or now_y ~= y then
      equal(round.board:is_blight(x, y), true, "the Cell it left")
      equal(round.board:owns(now_x, now_y), true, "the Cell it is on is still yours")
      return
    end
  end
  error("it never moved")
end

tests["blighter: it takes free floor too, but never the Cell you start on or a Door you have found"] = function()
  local round = winding_round()
  own_area(round, 1, 1, 3, 1)
  round.board.door = { x = 3, y = 1 }
  stand(round, 18, 10)
  add_blighter(round, 5, 1)
  run(round, 60)
  equal(round.board:owns(1, 1), true, "your start")
  equal(round.board:is_door_found(), true, "the Door is still found")
  equal(round.board:is_blight(2, 1), true, "Blight on your Ground")
  equal(count_blight(round) > 20, true, count_blight(round) .. " Cells of Blight")
end

tests["blighter: it starts to spread Blight where it arrives, a Cell each second"] = function()
  local round = winding_round()
  add_blighter(round, 16, 9)
  run(round, 10)
  local taken = count_blight(round)
  equal(taken >= 8 and taken <= 11, true, taken .. " Cells in 10 s")
end

tests["blighter: it goes for your Ground when that is near, past free floor"] = function()
  for _, case in ipairs({ { x = 9, eats = true }, { x = 1, eats = false } }) do
    local round = winding_round()
    stand(round, 18, 10)
    own_area(round, case.x, 9, case.x, 9)
    add_blighter(round, 11, 9) -- 2 steps from the one, 10 from the other
    run(round, 6)
    equal(round.board:is_blight(case.x, 9), case.eats, "Blight at " .. case.x)
  end
end

tests["blighter: what comes back when it is destroyed is yours only if it was"] = function()
  local round = winding_round()
  own_area(round, 14, 5, 14, 5)
  local blighter = add_blighter(round, 18, 9)
  round.board:blight(14, 5, blighter)
  round.board:blight(15, 5, blighter)
  round.board.shards[round.board:index(15, 5)] = true
  local before = round.board.owned_count
  round:kill(blighter)
  equal(round.board:owns(14, 5), true, "your Cell is yours")
  equal(round.board:owns(15, 5), false, "the free one isn't")
  equal(round.board:is_blight(15, 5), false, "nor is it Blight")
  equal(round.board.owned_count, before + 1, "Ground")
  equal(round.board:shows_shard(15, 5), true, "its Shard is still hidden there")
end

tests["blighter: free floor it has spread over still gives Points"] = function()
  local round = winding_round()
  round.board:blight(9, 9, {})
  stand(round, 9, 9)
  round.players[1].invulnerable = math.huge
  run(round, 1.7, { capture = true })
  equal(round.points, 10, "Points")
end

tests["blighter: it leaves the Cells under your body to you"] = function()
  local round = winding_round()
  own_area(round, 14, 1, 14, 1)
  local blighter = add_blighter(round, 14, 1)
  stand(round, 14, 1)
  run(round, 2)
  equal(blighter.x ~= 13.5 or blighter.y ~= 0.5, true, "it is gone from there")
  equal(round.board:owns(14, 1), true, "the Cell under you")
end

tests["blighter: it runs from you when you come within 4 Cells, even if you are Hidden"] = function()
  for _, case in ipairs({ { x = 9, runs = true }, { x = 7, runs = false } }) do
    local round = winding_round()
    own_area(round, 6, 9, 11, 9)
    stand(round, case.x, 9)
    equal(round.players[1]:is_hidden(round.board), true, "Hidden")
    local blighter = add_blighter(round, 13 - 1, 9)
    run(round, DT)
    equal(blighter.mood == "fleeing", case.runs, "running from " .. 12 - case.x .. " Cells away")
  end
end

tests["blighter: it runs from a Noise it hears"] = function()
  local round = winding_round()
  stand(round, 5, 8, 4)
  local blighter = add_blighter(round, 11, 9)
  run(round, 2 * DT)
  equal(blighter.mood, "roaming", "without a Noise")
  run(round, 2 * DT, { capture = true })
  equal(blighter.mood, "fleeing", "with one")
end

tests["blighter: running, it gets farther away, and a little slower than you do without Speed"] = function()
  local round = winding_round()
  stand(round, 5, 9)
  local blighter = add_blighter(round, 6, 9)
  local seconds, left = 0, blighter.x
  while round.players[1].x < 11 and seconds < 5 do
    run(round, DT, { move_x = 1 })
    seconds = seconds + DT
    if seconds < 0.5 then left = blighter.x end
  end
  equal(left > 6.5, true, "it moved away from you")
  equal(Tuning.blighter_flee_speed < Tuning.speed[1], true, "it is slower than you")
  equal(Tuning.blighter_flee_speed > 0.75 * Tuning.speed[1], true, "but only a little")
end

tests["blighter: it calms down once you are far away and silent"] = function()
  local round = winding_round()
  stand(round, 5, 9)
  local blighter = add_blighter(round, 7, 9)
  run(round, 0.1)
  equal(blighter.mood, "fleeing", "near you")
  stand(round, 5, 1)
  run(round, 1)
  equal(blighter.mood, "roaming", "far from you")
end

tests["blighter: its touch is harmless"] = function()
  local round = winding_round()
  stand(round, 9, 9)
  local blighter = add_blighter(round, 9, 9)
  run(round, 0.5)
  equal(round.stats.hits, 0, "Hits")
  equal(round:touches_body(blighter.x, blighter.y), false, "your body is still solid")
end

local function count_kind(round, kind)
  local count = 0
  for _, monster in ipairs(round.monsters) do
    if monster.kind == kind and not monster.dead then count = count + 1 end
  end
  return count
end

tests["blighter: it takes two shots to destroy"] = function()
  local round = winding_round()
  local blighter = add_blighter(round, 6, 9)
  blighter.pulled = true -- it stays there
  for shot = 1, 2 do
    equal(blighter.dead, nil, "dead before shot " .. shot)
    table.insert(round.shots, { x = 5, y = 8.5, dx = 1, dy = 0, left = 3 })
    run(round, 0.2)
  end
  equal(blighter.dead, true, "dead after two")
end

tests["blighter: a shot from far away makes it run"] = function()
  local round = winding_round()
  stand(round, 1, 9)
  local blighter = add_blighter(round, 8, 9)
  run(round, DT)
  equal(blighter.mood, "roaming", "before")
  table.insert(round.shots, { x = 7, y = 8.5, dx = 1, dy = 0, left = 3 })
  run(round, 3 * DT)
  equal(blighter.mood, "fleeing", "after")
end

-- A Blighter that eats a big piece of your Ground, far from you.
local function laying_round()
  local round = winding_round()
  own_area(round, 14, 1, 18, 10)
  stand(round, 1, 10)
  return round, add_blighter(round, 16, 5)
end

tests["blighter: it lays its first egg at once, on the Blight it leaves, and the next 5 s later"] = function()
  local round = laying_round()
  equal(saw(round, 1.5, nil, "laid"), true, "an egg")
  local egg = round.monsters[#round.monsters]
  equal(egg.kind, "egg", "what it laid")
  equal(round.board:is_blight(cell_under(egg)), true, "it is on Blight")
  equal(saw(round, 4.4, nil, "laid"), false, "another one too soon")
  equal(saw(round, 1.8, nil, "laid"), true, "the second")
end

tests["blighter: it lays nothing where it leaves no Blight"] = function()
  local round = winding_round()
  for y = 1, 10 do
    for x = 14, 18 do round.board:blight(x, y, {}) end
  end
  add_blighter(round, 16, 10)
  equal(saw(round, 2.5, nil, "laid"), false, "an egg on old Blight")
end

tests["blighter: it lays no more while there are nine larvae, eggs included"] = function()
  local round, most = laying_round(), 0
  for _ = 1, 30 do
    run(round, 1)
    for _, monster in ipairs(round.monsters) do monster.pulled = monster.kind == "larva" end -- none gets to you
    most = math.max(most, count_kind(round, "larva") + 3 * count_kind(round, "egg"))
  end
  equal(most, 9, "the most larvae, eggs included")
end

local function add_egg(round, x, y)
  round.board:blight(x, y, {})
  local egg = Egg.new(x - 0.5, y - 0.5)
  table.insert(round.monsters, egg)
  return egg
end

local function add_larva(round, x, y)
  local larva = Larva.new(x - 0.5, y - 0.5)
  table.insert(round.monsters, larva)
  return larva
end

tests["egg: it hatches into three larvae after 2.5 s"] = function()
  local round = winding_round()
  add_egg(round, 16, 5)
  run(round, 2.4)
  equal(count_kind(round, "larva"), 0, "larvae after 2.4 s")
  equal(saw(round, 0.2, nil, "hatched"), true, "it hatches")
  equal(count_kind(round, "larva"), 3, "larvae")
  equal(count_kind(round, "egg"), 0, "eggs")
end

tests["egg: it is gone once its Cell isn't Blight any more"] = function()
  local round = winding_round()
  add_egg(round, 16, 5)
  round.board:claim(16, 5)
  run(round, DT)
  equal(#round.monsters, 0, "Monsters")
end

tests["egg: destroying the Blighter takes the eggs on its fresh trail along"] = function()
  local round, blighter = laying_round()
  equal(saw(round, 1.5, nil, "laid"), true, "an egg")
  round:kill(blighter)
  run(round, 5)
  equal(count_kind(round, "egg") + count_kind(round, "larva"), 0, "eggs and larvae")
end

tests["egg: only your body breaks it, and it doesn't hurt you"] = function()
  local round = winding_round()
  local egg = add_egg(round, 16, 5)
  local larva = add_larva(round, 17, 5)
  table.insert(round.shots, { x = 15, y = 4.5, dx = 1, dy = 0, left = 3 })
  run(round, 0.3)
  equal(egg.dead, nil, "after a shot")
  equal(larva.toughness, Tuning.larva_toughness - 1, "the larva behind it, as shots pass over it")
  stand(round, 16, 5)
  run(round, DT)
  equal(egg.dead, true, "under you")
  equal(round.stats.hits, 0, "Hits")
end

tests["larva: it comes at you from anywhere, around Pits, a little slower than you are without Speed"] = function()
  local round = winding_round()
  stand(round, 3, 1)
  round.players[1].invulnerable = math.huge
  local larva = add_larva(round, 9, 1) -- 20 steps, as the way leads around the Pit
  run(round, 3)
  equal(larva.dead, nil, "there after 3 s")
  run(round, 3)
  equal(larva.dead, true, "there after 6 s")
  equal(Tuning.larva_speed < Tuning.speed[1], true, "slower than you")
end

tests["larva: it comes even while you are Hidden, so that you can kill it without a laser"] = function()
  local round = winding_round()
  own_area(round, 1, 8, 3, 10)
  stand(round, 2, 9)
  equal(round.players[1]:is_hidden(round.board), true, "Hidden")
  local larvae = { add_larva(round, 9, 9), add_larva(round, 9, 10), add_larva(round, 14, 1) }
  run(round, 6)
  for i, larva in ipairs(larvae) do equal(larva.dead, true, "larva " .. i) end
  equal(round.stats.hits, 0, "Hits")
end

tests["larva: its touch is a Hit and destroys it, but on your Ground it only dies"] = function()
  for _, is_safe in ipairs({ true, false }) do
    local round = winding_round()
    if is_safe then own_area(round, 9, 9, 9, 9) end
    stand(round, 9, 9)
    round.players[1].shields = 1
    local larva = add_larva(round, 11, 9)
    run(round, 1)
    equal(larva.dead, true, "the larva")
    equal(round.stats.hits, is_safe and 0 or 1, is_safe and "Hits when Safe" or "Hits")
    equal(round.players[1].shields, is_safe and 1 or 0, "Shields")
  end
end

tests["larva: it takes two shots to destroy"] = function()
  local round = winding_round()
  local larva = add_larva(round, 6, 9)
  larva.pulled = true -- it stays there
  for shot = 1, 2 do
    equal(larva.dead, nil, "dead before shot " .. shot)
    table.insert(round.shots, { x = 5, y = 8.5, dx = 1, dy = 0, left = 3 })
    run(round, 0.2)
  end
  equal(larva.dead, true, "dead after two")
end

tests["larva: moving onto it squashes it on any floor, without a Hit"] = function()
  for _, from in ipairs({ 12, 7 }) do
    local round = winding_round()
    stand(round, 8, 9)
    local larva = add_larva(round, from, 9)
    run(round, 0.5, { move_x = from > 8 and 1 or -1 })
    equal(larva.dead, true, "the larva from " .. from)
    equal(round.stats.hits, 0, "Hits")
  end
end

tests["larva: it bites while you push against a Pit, as you don't move"] = function()
  local round = winding_round()
  stand(round, 5, 5)
  add_larva(round, 3, 5)
  run(round, 1, { move_x = 1 })
  equal(round.stats.hits, 1, "Hits")
end

tests["larva: neither larvae nor eggs give Shards or raise the Multiplier, or delay what comes next"] = function()
  local round = winding_round()
  round.spawn_wait = 0.5
  for i = 1, 30 do
    local brood = i % 2 == 0 and add_larva(round, 16, 5) or add_egg(round, 16, 5)
    round:kill(brood)
    equal(brood.dead, true, "dead")
  end
  equal(#round.drops, 0, "Shards")
  equal(round.spree.multiplier, 1, "Multiplier")
  equal(round.spawn_wait, 0.5, "the wait for the next Monster")
end

tests["larva: they don't count for the Pressure"] = function()
  local round = winding_round()
  local before = {}
  for place in ipairs(round.kinds) do before[place] = round:most_of(place) end
  for x = 14, 18 do add_larva(round, x, 5) end
  for place in ipairs(round.kinds) do equal(round:most_of(place), before[place], "the most of kind " .. place) end
  for _ = 1, 20 do
    local kind = round:missing_kind()
    equal(kind.kind ~= "larva" and kind.kind ~= "egg", true, "what comes next")
  end
end

tests["blighter: in a corner of your Ground you can Crush it, and beside a Pit Drop it"] = function()
  for _, case in ipairs({ { x = 1, from = 2, fate = "crushed" }, { x = 5, from = 4, fate = "dropped" } }) do
    local round = winding_round()
    own_area(round, 1, 1, 5, 3)
    stand(round, case.from, 1)
    add_blighter(round, case.x, 1)
    equal(saw(round, 0.3, { move_x = case.x - case.from }, case.fate), true, case.fate)
    equal(#round.monsters, 0, "Monsters left")
  end
end

tests["blighter: a Purge destroys it on the Heart's fresh Blight"] = function()
  local round = winding_round()
  own_area(round, 6, 8, 12, 8)
  round.blight:beat_at(9, 8)
  round.blight.heart.pace = math.huge
  round.board:blight(10, 8, round.blight.heart)
  stand(round, 9, 8)
  local blighter = add_blighter(round, 10, 8)
  blighter.pulled = true -- it stays there
  equal(saw(round, 1.7, { capture = true }, "purged"), true, "purged")
  equal(blighter.dead, true, "the Blighter")
end

-- Set, fresh, and taken by something else: one Cell each, at 14, 15 and 16 on row 5.
local function trail_round()
  local round = winding_round()
  own_area(round, 14, 5, 16, 5)
  local blighter = add_blighter(round, 18, 9)
  for x = 14, 16 do round.board:blight(x, 5, x < 16 and blighter or {}) end
  round.board.blighted[round.board:index(14, 5)].age = Tuning.blight_set
  return round, blighter
end

tests["blighter: destroying it gives back the fresh part of its trail, and nothing else"] = function()
  local round, blighter = trail_round()
  round.board.shards[round.board:index(15, 5)] = true
  round:kill(blighter)
  equal(round.board:is_blight(14, 5), true, "what has set stays Blight")
  equal(round.board:owns(15, 5), true, "the fresh Cell is yours")
  equal(round.board:is_blight(16, 5), true, "the Blight of a Heart stays")
  equal(round.players[1].bar.lit, 1, "the Shard that hid there lights a Slot")
  equal(round.points, 0, "Points")
end

tests["blighter: its trail sets after 10 s while it is alive"] = function()
  local round = trail_round()
  equal(round.board:is_fresh_blight(15, 5), true, "at first")
  run(round, 10.1)
  equal(round.board:is_fresh_blight(15, 5), false, "10 s later")
end

tests["blighter: a trail that comes back can take you to the Goal"] = function()
  local round = winding_round()
  own_area(round, 1, 1, 5, 10)
  own_area(round, 6, 8, 7, 10)
  own_area(round, 8, 1, 10, 10)
  own_area(round, 11, 1, 11, 6)
  equal(round.board:is_goal_reached(), true, "at the Goal")
  local blighter = add_blighter(round, 18, 9)
  round.board:blight(9, 5, blighter)
  equal(round.board:is_goal_reached(), false, "still at the Goal")
  round:kill(blighter)
  run(round, DT)
  equal(round.board.door ~= nil, true, "a Door")
end

tests["blighter: there is one at a time on 3-2, two from a Share of 40%, and no more after the Goal"] = function()
  local round = winding_round()
  local function most()
    for place, kind in ipairs(round.kinds) do
      if kind.kind == "blighter" then return round:most_of(place) end
    end
  end
  equal(most(), 1, "at first")
  own_area(round, 1, 1, 5, 10)
  equal(most(), 1, "at 32%")
  own_area(round, 14, 1, 18, 3)
  equal(most(), 2, "at 42%")
  round.overtime = 100
  equal(most(), 2, "long after the Goal")
  local others = 0
  for place, kind in ipairs(round.kinds) do
    if kind.kind ~= "blighter" then others = others + round:most_of(place) end
  end
  equal(others, 9 + Tuning.most_extra, "Hunters and Dashers, with all the extra ones")
end

tests["blighter: a Heart about to come where it leaves Blight is called off, and another can come"] = function()
  local round = winding_round()
  own_area(round, 6, 8, 11, 9)
  stand(round, 18, 10)
  round.blight:warn_at(8, 8)
  local blighter = add_blighter(round, 8, 8)
  round.board:blight(8, 8, blighter)
  run(round, 3.1)
  equal(round.blight.heart, nil, "the Heart")
  own_area(round, 1, 1, 5, 5)
  equal(saw(round, 20.5, nil, "heart_warned"), true, "the next warning")
end

tests["blighter: a Heart doesn't take the Cell it is on"] = function()
  local round = winding_round()
  own_area(round, 8, 8, 9, 8)
  stand(round, 18, 10)
  local blighter = add_blighter(round, 9, 8)
  blighter.pulled = true -- it stays there
  round.blight:beat_at(8, 8)
  run(round, 5)
  equal(round.board:owns(9, 8), true, "still your Ground")
end

-- The seconds until a Blighter is about to arrive on 3-2, where nothing else can, or nil.
local function wait_for_blighter(round, limit)
  local seconds = 0
  while seconds < limit do
    round.spawn_wait = 0
    round:update(DT, intent())
    round.monsters = {}
    for _, warning in ipairs(round.warnings) do
      if warning.kind.kind == "blighter" then return seconds end
    end
    seconds = seconds + DT
  end
end

tests["blighter: the first comes after 20 s, and the next 20 s after you have destroyed one"] = function()
  local round = winding_round()
  local first = wait_for_blighter(round, 40)
  equal(first ~= nil and first >= 19.9 and first <= 21, true, "the first after " .. tostring(first) .. " s")
  round.warnings = {}
  local blighter = add_blighter(round, 16, 5)
  round:kill(blighter)
  local next_one = wait_for_blighter(round, 40)
  equal(next_one ~= nil and next_one >= 19.9 and next_one <= 21, true, "the next after " .. tostring(next_one) .. " s")
end

-- How many Blighters arrive in two minutes on 3-2, at that Share, if you destroy each `life`
-- seconds after it came and any other Monster after 3 s.
local function blighters_in_two_minutes(share, life)
  local round = winding_round()
  round.spawn_wait = 0
  round.progress = function() return share end
  local ages, count = {}, 0
  for _ = 1, 120 / DT do
    round:update_spawns(DT)
    for _, monster in ipairs(round.monsters) do
      if not ages[monster] and monster.kind == "blighter" then count = count + 1 end
      ages[monster] = (ages[monster] or 0) + DT
      if ages[monster] > (monster.kind == "blighter" and life or 3) then round:kill(monster) end
    end
    round:remove_dead()
  end
  return count
end

tests["blighter: at least three come in two minutes, however many Monsters you destroy"] = function()
  for _, share in ipairs({ 0.1, 0.3, 0.5 }) do
    for _, life in ipairs({ 5, 20 }) do
      for _ = 1, 10 do
        local count = blighters_in_two_minutes(share, life)
        equal(count >= 3 and count <= 10, true, count .. " at a Share of " .. share .. ", each for " .. life .. " s")
      end
    end
  end
end

tests["blighter: the break doesn't hold back other Monsters"] = function()
  local round = winding_round()
  round.spawn_wait = 0
  equal(saw(round, 0.1, nil, "warning"), true, "a warning at once")
  equal(round.warnings[1].kind.kind ~= "blighter", true, "of another kind")
end

-- Chases the Blighter like a simple player: beside it, then onto it towards an edge or a Pit.
-- Returns how long it took, or nil.
local function chase(round, blighter, limit)
  local board, seconds = round.board, 0
  while seconds < limit do
    local player = round.players[1]
    local x, y = cell_under(blighter)
    -- Where a step onto it would Crush or Drop it.
    local spots = {}
    for _, side in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
      if not board:has_floor(x + side[1], y + side[2]) and board:has_floor(x - side[1], y - side[2]) then
        spots[(y - side[2]) * 1000 + x - side[1]] = side
      end
    end
    local step = spots[player.y * 1000 + player.x]
    if not step then
      Search.spread(player, function(to_x, to_y)
        return board:has_floor(to_x, to_y) and not (to_x == x and to_y == y)
      end, function(spot)
        if spots[spot.y * 1000 + spot.x] or not next(spots) and util.vec_dist(spot, { x = x, y = y }) <= 1 then
          step = spot.first
          return true
        end
      end)
    end
    round:update(DT, intent({ move_x = step and step[1] or 0, move_y = step and step[2] or 0 }))
    if blighter.dead then return seconds end
    seconds = seconds + DT
  end
end

tests["blighter: a Dot without any Power can catch it on its own Ground"] = function()
  local caught = 0
  for try = 1, 12 do
    math.randomseed(try)
    local round = winding_round()
    own_area(round, 1, 1, 18, 10)
    round.players[1].invulnerable = math.huge -- the chase alone counts: it never steps aside for larvae
    local seconds = chase(round, add_blighter(round, 10, 6), 20)
    if seconds then caught = caught + 1 end
  end
  equal(caught >= 9, true, caught .. " of 12 caught within 20 s")
end

-- With its Pivot on (x, y), after it has lost that many Forms to Shoves.
local function put_rival(rival, x, y, lost)
  rival.shoved = lost or 0
  rival:take_form()
  rival:put(x, y)
end

-- A quiet round against the Rival, which has just begun to walk, with its Pivot on (x, y). `lost` is how many Forms it has lost to Shoves.
local function rival_round(x, y, lost)
  local round = Round.new(World3[3])
  round.spawn_wait = math.huge
  round.board.shards = {}
  while round.boss.mood == "arriving" do round:update(DT, intent()) end
  put_rival(round.boss, x or 17, y or 9, lost)
  return round, round.boss
end

local function rival_at(round) return round.boss.x .. "," .. round.boss.y end

tests["3-3: four Pits of four Cells, and the Rival is a Square at the far end"] = function()
  local round = Round.new(World3[3])
  equal(round.board.floor_count, 164, "Cells")
  equal(round.boss.kind, "rival", "Boss")
  equal(round.boss.size, Forms.SQUARE, "Form")
  equal(rival_at(round), "17,9", "its Pivot")
  equal(round:is_boss_armored(), false, "Armor")
end

tests["rival: it is as strong as the Ranks you arrive with, from more than 5 on"] = function()
  local function first_capture(speed, capture, laser, bought)
    local before = Round.new()
    local player = before.players[1]
    player.ranks = { speed = speed, capture = capture, laser = laser }
    local round = Round.after(World3[3], before)
    round.spawn_wait = math.huge
    if bought then player.ranks.speed = player.ranks.speed + bought end
    while round.boss.mood == "arriving" do round:update(DT, intent()) end
    put_rival(round.boss, 17, 9)
    local time = 0
    while count_events(round, "rival_captured") == 0 and time < 10 do
      round:update(DT, intent())
      time = time + DT
    end
    return time, round.boss.calm
  end
  local weak, weak_calm = first_capture(0, 0, 0)
  local usual, usual_calm = first_capture(3, 1, 1)
  local strong, strong_calm = first_capture(2, 2, 3)
  equal(weak, usual, "its Capture, with no Ranks")
  equal(weak_calm, usual_calm, "the pause after it, with no Ranks")
  equal(math.abs(usual / strong - 1.3) < 0.03, true, "how much faster it Captures with 7 Ranks")
  equal(math.abs(usual_calm / strong_calm - 1.3) < 0.01, true, "how much sooner it acts again")
  equal(first_capture(2, 2, 2, 1), first_capture(2, 2, 2), "its Capture, when you buy a Rank during the fight")
end

tests["rival: it waits 8 s, then walks 3 Cells a second as a Square"] = function()
  local round = Round.new(World3[3])
  run(round, 7.9)
  equal(round.boss.mood, "arriving", "mood during the wait")
  run(round, 0.2)
  equal(round.boss.mood ~= "arriving", true, "off after it")
  round = rival_round()
  round.board:claim(5, 9) -- something far away to go for
  round.boss.heard = { x = 4.5, y = 8.5 }
  run(round, 2)
  equal(math.abs(17 - round.boss.x) + math.abs(9 - round.boss.y), 6, "Cells in 2 s")
end

tests["rival: it takes the Cells under it in 3.2 s, with a Heart in the middle"] = function()
  local round, rival = rival_round(9, 5)
  own_area(round, 8, 4, 10, 6)
  until_mood(round, "capturing")
  equal(rival_at(round), "9,5", "it stays where there is most to take")
  equal(saw(round, 3.1, nil, "rival_captured"), false, "too early")
  equal(saw(round, 0.2, nil, "rival_captured"), true, "after 3.2 s")
  equal(count_blight(round), 9, "Blight")
  equal(round.board:owns(9, 5), false, "your Ground there")
  equal(round.blight.heart.x .. "," .. round.blight.heart.y, "9,5", "its Heart")
end

tests["rival: smaller, it walks and captures faster"] = function()
  for size, time in pairs({ [Forms.SQUARE] = 3.2, [3] = 2.6, [Forms.DOT] = 2 }) do
    local round = rival_round(9, 5, (Forms.SQUARE - size) // 2)
    equal(round.boss.size, size, "Pieces")
    until_mood(round, "capturing")
    equal(saw(round, time - 0.1, nil, "rival_captured"), false, size .. " Pieces, too early")
    equal(saw(round, 0.2, nil, "rival_captured"), true, size .. " Pieces, in time")
    equal(count_blight(round), size == Forms.SQUARE and 9 or size, size .. " Pieces, Blight")
  end
end

tests["rival: its Heart spreads over your Ground, and the one before withers"] = function()
  local round = rival_round(9, 5)
  own_area(round, 8, 1, 10, 10)
  until_mood(round, "capturing")
  equal(saw(round, 3.3, nil, "rival_captured"), true, "a Capture")
  equal(saw(round, 1.5, nil, "blighted"), true, "it spreads")
  local first = round.blight.heart
  equal(saw(round, 12, nil, "rival_captured"), true, "the next Capture")
  equal(round.blight.heart ~= first, true, "another Heart")
end

tests["rival: no Heart comes by itself on its Board"] = function()
  local round = rival_round(17, 9)
  own_area(round, 1, 1, 18, 5)
  round.boss.update = function() end
  equal(saw(round, 40, nil, "heart_warned"), false, "a Heart")
end

tests["rival: capturing its Heart is a Purge that doesn't hurt it"] = function()
  local round, rival = rival_round(9, 5)
  own_area(round, 8, 4, 10, 6)
  until_mood(round, "capturing")
  run(round, 3.3)
  put_rival(rival, 17, 9)
  stand(round, 9, 5)
  rival.update = function() end
  equal(saw(round, 2, { capture = true }, "heart_purged"), true, "a Purge")
  equal(count_blight(round), 0, "Blight")
  equal(rival.toughness, 3, "its Forms")
end

tests["rival: it hears a Capture anywhere and comes for it"] = function()
  local round = rival_round(17, 9)
  own_area(round, 2, 1, 3, 1)
  stand(round, 4, 1)
  run(round, 1.5, { capture = true })
  equal(round.boss.heard ~= nil, true, "it heard you")
  local nearest = math.huge
  for _ = 1, 12 / DT do
    round:update(DT, intent())
    nearest = math.min(nearest, math.abs(round.boss.x - 4))
  end
  equal(nearest <= 3, true, "it comes within 3 Cells, not " .. nearest)
end

tests["rival: only its Pivot needs floor, and it never stands on your first Cell"] = function()
  local round, leaned = rival_round(9, 5), false
  own_area(round, 1, 1, 4, 10) -- too little to cost it a Form
  stand(round, 1, 1)
  local rival = round.boss
  rival.heard = { x = 1.5, y = 4.5 } -- on its way there it passes between two Pits
  for _ = 1, 40 / DT do
    round:update(DT, intent())
    equal(round.board:has_floor(rival.x, rival.y), true, "floor under its Pivot")
    equal(round.board:has_all(rival:cells()), true, "inside the edge")
    equal(rival:covers(1, 1), false, "on your first Cell")
    for _, cell in ipairs(rival:cells()) do leaned = leaned or round.board:is_pit(cell.x, cell.y) end
  end
  equal(leaned, true, "it leans over a Pit")
end

-- The Rival with its Pivot on (x, y), stunned for as long as a test lasts.
local function still_rival_round(x, y, lost)
  local round, rival = rival_round(x, y, lost)
  round.players[1].ranks.laser = 1
  rival:struck(round, round.players[1])
  rival:set_wait(math.huge)
  return round, rival
end

-- One step that way, and no other.
local function step_once(round, dx, dy)
  round:update(DT, intent({ move_x = dx, move_y = dy }))
  run(round, 0.3)
end

tests["shove: on free floor both bodies block each other"] = function()
  local round = still_rival_round(9, 5)
  stand(round, 6, 5, Forms.SQUARE)
  run(round, 0.5, { move_x = 1 })
  equal(round.players[1].x, 6, "your column")
  equal(rival_at(round), "9,5", "the Rival")
end

tests["shove: on your Ground each step pushes it back one Cell"] = function()
  local round = still_rival_round(9, 5)
  own_area(round, 5, 4, 14, 6)
  stand(round, 6, 5, Forms.SQUARE)
  step_once(round, 1, 0)
  equal(round.players[1].x, 7, "your column")
  equal(rival_at(round), "10,5", "the Rival")
  step_once(round, 1, 0)
  equal(rival_at(round), "11,5", "after another step")
end

tests["shove: every Cell where you meet has to be yours"] = function()
  local round = still_rival_round(9, 5)
  own_area(round, 8, 4, 8, 5)
  stand(round, 6, 5, Forms.SQUARE)
  step_once(round, 1, 0)
  equal(rival_at(round), "9,5", "with two of three")
  own_area(round, 8, 6, 8, 6)
  step_once(round, 1, 0)
  equal(rival_at(round), "10,5", "with all three")
end

tests["shove: you need at least its Size"] = function()
  for lost, needed in pairs({ [0] = 5, [1] = 3, [2] = 1 }) do
    for size = 1, 5 do
      local round, rival = still_rival_round(9, 5, lost)
      own_area(round, 7, 1, 11, 7) -- under the first mark
      local top = lost == 0 and 4 or 5 -- its upper row
      stand(round, 9, top - (size >= 3 and 2 or 1), size) -- from three Pieces on you reach a Cell down
      step_once(round, 0, 1)
      equal(rival.y > 5, size >= needed, size .. " Pieces against a Rival of " .. needed)
    end
  end
end

tests["shove: you can't turn or grow into it"] = function()
  local round, rival = still_rival_round(9, 5)
  stand(round, 7, 7, 2) -- a Line to the right, right below its left side
  step_once(round, 0, 0)
  equal(round.players[1]:turn(round.board, -1), true, "a turn up beside it")
  stand(round, 8, 7, 2)
  equal(round.players[1]:turn(round.board, -1), false, "a turn into it")
  stand(round, 9, 7, 4)
  round.players[1].bar.lit = 1
  round:update(DT, intent({ buy = true }))
  equal(round.players[1].size, Forms.SQUARE, "you grew")
  for _, cell in ipairs(round.players[1]:cells()) do equal(rival:covers(cell.x, cell.y), false, "a Cell of both") end
end

-- You are a Square on your Ground, next to the Rival, which is up against the right edge.
local function edge_round(lost)
  local round, rival = still_rival_round(17, 5, lost)
  if lost and lost > 0 then rival:put(18, 5) end
  if lost == 1 then rival.rotation = 1 end -- an Angle that reaches down and left
  own_area(round, 10, 3, 18, 7)
  stand(round, rival.x == 17 and 14 or lost == 1 and 15 or 16, 5, Forms.SQUARE)
  return round, rival
end

tests["shove: over the edge it loses a Form, and you earn 160 Points"] = function()
  local round, rival = edge_round()
  equal(saw(round, 0.1, { move_x = 1 }, "rival_crushed"), true, "a Crush")
  equal(rival.toughness, 2, "Forms left")
  equal(round.points, 160, "Points")
  equal(round.players[1].x, 15, "you take its place")
end

tests["shove: it falls into a Pit only with its Pivot"] = function()
  local round, rival = still_rival_round(10, 3)
  own_area(round, 6, 1, 14, 5)
  stand(round, 7, 3, Forms.SQUARE)
  step_once(round, 1, 0)
  equal(rival_at(round), "11,3", "beside the Pit")
  step_once(round, 1, 0)
  equal(rival_at(round), "12,3", "leaning over it")
  equal(rival.toughness, 3, "Forms while it leans")
  equal(saw(round, 0.1, { move_x = 1 }, "rival_fell"), true, "a fall, and not a Crush")
  equal(rival.toughness, 2, "Forms once its Pivot is over it")
end

tests["shove: it is back after 3 s as an Angle, away from you"] = function()
  local round, rival = edge_round()
  step_once(round, 1, 0)
  run(round, 2.5)
  equal(rival:is_on_floor(), false, "still gone")
  run(round, 0.4)
  equal(rival:is_on_floor(), true, "back")
  equal(rival.size, 3, "Pieces")
  local nearest = math.huge
  for _, cell in ipairs(rival:cells()) do
    for _, own in ipairs(round.players[1]:cells()) do nearest = math.min(nearest, util.vec_dist(cell, own)) end
  end
  equal(nearest >= 4, true, "distance to you, not " .. nearest)
end

tests["shove: a shot stuns it once between two Captures and stops the one it is at"] = function()
  for rank = 1, 3 do
    local round, rival = rival_round(9, 5)
    round.players[1].ranks.laser = rank
    until_mood(round, "capturing")
    run(round, 1)
    rival:struck(round, round.players[1])
    equal(rival.mood, "stunned", "mood")
    run(round, rank - 0.1)
    equal(rival.mood, "stunned", "mood just before its end")
    run(round, 0.2)
    equal(rival.mood ~= "stunned", true, "awake after " .. rank .. " s")
    rival:struck(round, round.players[1])
    equal(rival.mood ~= "stunned", true, "a second shot does nothing")
    equal(saw(round, 3, nil, "rival_captured"), false, "it has to start its Capture again")
    equal(saw(round, 1, nil, "rival_captured"), true, "and finishes it")
    rival:struck(round, round.players[1])
    equal(rival.mood, "stunned", "after its Capture")
  end
end

tests["shove: your shots hit all of its body and nothing beside it"] = function()
  local _, rival = rival_round(9, 5, 1) -- an Angle: its Pivot, the Cell to the right and the one below
  equal(rival:is_touched_by({ x = 9.5, y = 4.5 }, 0.2), true, "the Cell to the right")
  equal(rival:is_touched_by({ x = 9.5, y = 5.5 }, 0.2), false, "the corner it leaves free")
end

local function blight_area(round, left, top, right, bottom)
  for y = top, bottom do
    for x = left, right do
      if round.board:has_floor(x, y) then round.board:blight(x, y, round.boss) end
    end
  end
end

local function own_share(round, share)
  local board = round.board
  board.owned, board.owned_count = {}, 0
  for y = 1, Board.ROWS do
    for x = 1, Board.COLS do
      if board:share() < share then board:claim(x, y) end
    end
  end
end

tests["shove: on Blight the Rival Shoves you off the edge, which costs a Life"] = function()
  local round, rival = rival_round(9, 9)
  blight_area(round, 1, 8, 18, 10)
  stand(round, 6, 9)
  round.players[1].shields = 1
  equal(saw(round, 4, nil, "shoved_you"), true, "a Shove")
  equal(round.lives, Tuning.lives[1], "lives while there is room behind you")
  run(round, 5)
  equal(round.lives, Tuning.lives[1] - 1, "lives")
  equal(round.players[1].x .. "," .. round.players[1].y, "1,1", "where you start again")
  equal(rival.toughness, 3, "its Forms")
end

tests["shove: the Rival Shoves you into a Pit too"] = function()
  local round = rival_round(11, 6)
  blight_area(round, 7, 5, 12, 10)
  stand(round, 7, 7)
  run(round, 3)
  equal(round.lives, Tuning.lives[1] - 1, "lives")
end

tests["shove: off Blight the Rival can't Shove you, and neither if you are bigger"] = function()
  local round, rival = rival_round(9, 5)
  stand(round, 6, 5)
  equal(saw(round, 6, nil, "shoved_you"), false, "on free floor")
  round, rival = rival_round(9, 5, 1)
  blight_area(round, 1, 1, 18, 10)
  stand(round, 6, 5, 4)
  rival.reload = math.huge
  equal(saw(round, 6, nil, "shoved_you"), false, "an Angle against a Zigzag")
  round, rival = rival_round(9, 5, 1)
  blight_area(round, 1, 1, 18, 10)
  stand(round, 6, 5, 3)
  rival.reload = math.huge
  equal(saw(round, 6, nil, "shoved_you"), true, "an Angle against an Angle")
end

tests["shove: on your Ground the Rival can't Shove you, and on its Blight you can't Shove it"] = function()
  local round, rival = rival_round(9, 5)
  own_area(round, 1, 1, 18, 3)
  own_area(round, 1, 4, 10, 7)
  rival.reload = math.huge
  stand(round, 6, 5, Forms.SQUARE)
  equal(saw(round, 6, nil, "shoved_you"), false, "on your Ground")
  round = still_rival_round(9, 5)
  blight_area(round, 1, 1, 18, 10)
  stand(round, 6, 5, Forms.SQUARE)
  step_once(round, 1, 0)
  equal(rival_at(round), "9,5", "the Rival on its Blight")
end

tests["shove: while you are Invulnerable it moves you, but not over the edge"] = function()
  local round = rival_round(9, 9)
  blight_area(round, 1, 8, 18, 10)
  stand(round, 6, 9)
  round.players[1].invulnerable = math.huge
  run(round, 6)
  equal(round.lives, Tuning.lives[1], "lives")
  equal(round.players[1].y == 9 and round.players[1].x < 6 or round.players[1].y == 10, true, "you were moved")
end

tests["rival: its touch is harmless"] = function()
  local round = still_rival_round(9, 5)
  stand(round, 7, 5)
  run(round, 2, { move_x = 1 })
  equal(round.stats.hits, 0, "Hits")
end

tests["mark: a Share of 45% costs it a Form where it stands, and 60% another"] = function()
  local round, rival = still_rival_round(9, 9)
  stand(round, 1, 1)
  own_share(round, 0.44)
  run(round, 0.1)
  equal(rival.size, 5, "Pieces at 44%")
  own_share(round, 0.45)
  equal(saw(round, 0.1, nil, "mark_passed"), true, "told")
  equal(rival.size .. " " .. rival_at(round), "3 9,9", "Pieces at 45%, and its place")
  own_share(round, 0.6)
  run(round, 0.1)
  equal(rival.size, 1, "Pieces at 60%")
  equal(round.points, 0, "Points")
end

tests["mark: back under it, the Form returns after a tremble of 1.5 s"] = function()
  local round, rival = still_rival_round(9, 9)
  own_share(round, 0.6)
  run(round, 0.1)
  own_share(round, 0.5)
  equal(saw(round, 0.1, nil, "trembled"), true, "the tremble")
  run(round, 1.2)
  equal(rival.size, 1, "Pieces while it trembles")
  own_share(round, 0.6)
  run(round, 2)
  equal(rival.size, 1, "Pieces, back over the mark in time")
  own_share(round, 0.3)
  run(round, 1.6)
  equal(rival.size, 3, "Pieces after one tremble")
  run(round, 1.6)
  equal(rival.size, 5, "Pieces after two")
end

tests["mark: what a Shove took doesn't return with your Share, and the last Form falls only to a Shove"] = function()
  local round, rival = still_rival_round(9, 9, 1)
  own_share(round, 0.45)
  run(round, 0.1)
  equal(rival.size, 1, "Pieces after a Shove and a mark")
  own_share(round, 0.6)
  run(round, 0.1)
  equal(rival.toughness, 1, "Forms after the second mark")
  own_share(round, 0.2)
  run(round, 5)
  equal(rival.size, 3, "Pieces with neither mark")
end

tests["mark: a Form that returns finds room beside you"] = function()
  local round, rival = still_rival_round(18, 5)
  rival:put(17, 5)
  own_share(round, 0.6)
  run(round, 0.1)
  rival:put(18, 5)
  stand(round, 17, 5)
  own_share(round, 0.1)
  run(round, 4)
  equal(rival.size, 5, "Pieces")
  equal(round.board:has_all(rival:cells()), true, "inside the edge")
  equal(rival:covers(17, 5), false, "not on you")
end

-- An Angle at (9, 5) with you in its row, on free floor.
local function shooting_round(size)
  local round, rival = rival_round(9, 5, 1)
  stand(round, 14, 5, size)
  return round, rival
end

tests["laser: it shows its line for 0.6 s, then costs a Shield or a Piece and stuns you for 0.5 s"] = function()
  local round, rival = shooting_round(2)
  equal(saw(round, 0.1, nil, "rival_aimed"), true, "its line")
  equal(saw(round, 0.5, nil, "rival_fired"), false, "too early")
  equal(saw(round, 0.2, nil, "rival_fired"), true, "it fires")
  equal(round.players[1].size, 1, "your Pieces")
  equal(round.lives, Tuning.lives[1], "lives")
  local x = round.players[1].x
  run(round, 0.4, { move_x = 1, capture = true, aim_x = 1 })
  equal(round.players[1].x, x, "you can't move")
  equal(round.players[1].capturing, false, "nor capture")
  run(round, 0.3, { move_x = 1 })
  equal(round.players[1].x > x, true, "then you can")
  equal(rival.mood ~= "aiming", true, "it doesn't fire again at once")
end

tests["laser: out of its line nothing happens, and nothing at all while you are Safe"] = function()
  local round = shooting_round(1)
  until_mood(round, "aiming")
  stand(round, 14, 9)
  run(round, 1)
  equal(round.stats.hits, 0, "Hits out of its line")
  round = shooting_round(1)
  until_mood(round, "aiming")
  own_area(round, 14, 5, 14, 5)
  run(round, 0.7)
  equal(round.stats.hits, 0, "Hits while Safe")
  equal(round.players[1].stunned, 0, "stunned while Safe")
  round = shooting_round(1)
  own_area(round, 14, 5, 14, 5)
  equal(saw(round, 5, nil, "rival_aimed"), false, "it doesn't aim at you while you are Safe")
end

tests["laser: as a Square it has none"] = function()
  local round = rival_round(9, 5)
  stand(round, 14, 5)
  equal(saw(round, 8, nil, "rival_aimed"), false, "its line")
end

tests["laser: a shot of yours stops it"] = function()
  local round, rival = shooting_round(1)
  until_mood(round, "aiming")
  round.players[1].ranks.laser = 1
  rival:struck(round, round.players[1])
  equal(saw(round, 0.9, nil, "rival_fired"), false, "it fired")
end

tests["rival: after its laser no Shove costs you a Life until you aren't Invulnerable any more"] = function()
  local round = rival_round(4, 9, 1)
  blight_area(round, 1, 8, 18, 10)
  stand(round, 1, 9, 2)
  equal(saw(round, 3, nil, "rival_fired"), true, "it fires")
  equal(round.players[1].size, 1, "your Pieces")
  run(round, Tuning.invulnerable - 0.1)
  equal(round.lives, Tuning.lives[1], "lives while Invulnerable")
end

tests["rival: a lost Life never puts you back under its body"] = function()
  local round, rival = still_rival_round(3, 2)
  own_area(round, 1, 1, 9, 5)
  stand(round, 6, 2, Forms.SQUARE)
  step_once(round, -1, 0)
  equal(rival:covers(1, 1), true, "you have pushed it onto your first Cell")
  round:hurt_player(round.players[1], "shoved")
  run(round, 0.1)
  equal(rival:blocks(1, 1), false, "it is out of the way")
  run(round, 6)
  equal(rival:is_on_floor(), true, "it is back")
  equal(rival:covers(1, 1), false, "elsewhere")
  equal(rival.toughness, 3, "its Forms")
end

tests["rival: each lost Form brings more Monsters, and the first a Blighter"] = function()
  local round, rival = still_rival_round(9, 9)
  equal(round:pressure().blighter or 0, 0, "Blighters at first")
  local dashers = round:pressure().dasher
  own_share(round, 0.45)
  run(round, 0.1)
  equal(round:pressure().blighter, 1, "Blighters after one Form")
  equal(round:pressure().dasher > dashers, true, "more Dashers")
end

-- The last Shove, over the right edge.
local function beaten_rival_round()
  local round, rival = edge_round(2)
  blight_area(round, 1, 8, 12, 10)
  round:update(DT, intent({ move_x = 1 }))
  return round, rival
end

tests["end: the last Shove destroys it, and all Blight is yours but the Cell that hides the Door"] = function()
  local round, rival = beaten_rival_round()
  equal(round.calm, true, "everything is calm")
  equal(rival.toughness, 0, "its Forms")
  run(round, 0.7)
  local left = count_blight(round)
  equal(left > 1 and left < 34, true, "the wave is on its way")
  run(round, 2)
  equal(count_blight(round), 1, "Blight")
  local door = round.board.door
  equal(round.board:is_blight(door.x, door.y), true, "the Door is under it")
  equal(math.abs(door.x - 18) + math.abs(door.y - 5) <= 4, true, "near where it fell")
  equal(round.blight.heart, nil, "its Heart")
end

tests["end: the Door ends the Run"] = function()
  local game = Run.new(1, { { World3[3] } })
  game.round = beaten_rival_round()
  local round = game.round
  run(round, 2)
  stand(round, round.board.door.x, round.board.door.y)
  run(round, 2, { capture = true })
  equal(round.board:is_door_found(), true, "the Door is found")
  run(round, 0.1)
  run(round, 1.2, { capture = true })
  equal(game:outcome(), "run_cleared", "how the Run stands")
end

tests["rival: the screen explains the Shove, its marks and its laser, and what took a Life"] = function()
  local round, juice = rival_round(9, 9), Feedback.new()
  blight_area(round, 1, 8, 18, 10)
  stand(round, 6, 9)
  local said = texts_during(round, juice, 7)
  equal(said["ON BLIGHT IT CAN SHOVE YOU OFF THE FLOOR!"], true, "on Blight")
  equal(said["CRUSHED! -1 LIFE"], true, "what took a Life")

  local rival
  round, rival = still_rival_round(9, 5)
  juice = Feedback.new()
  own_area(round, 5, 4, 14, 6)
  stand(round, 7, 5, Forms.DOT)
  said = texts_during(round, juice, 0.2, { move_x = 1 })
  equal(said["TOO SMALL TO SHOVE IT! GROW, OR TAKE THE FLOOR!"], true, "too small")
  own_share(round, 0.45)
  said = texts_during(round, juice, 0.2)
  equal(said["45% IS YOURS: IT SHRINKS, AS LONG AS YOU HOLD IT!"], true, "the mark")
  equal(said["IT SHRINKS!"], true, "the mark, over it")
  own_share(round, 0.2)
  said = texts_during(round, juice, 2)
  equal(said["IT GREW BACK!"], true, "back under it")

  round, rival = shooting_round(1)
  juice = Feedback.new()
  said = texts_during(round, juice, 1)
  equal(said["OUT OF THE RED LINE, OR ONTO YOUR GROUND!"], true, "its laser")
  equal(said["STUNNED"], true, "you are stunned")

  round = edge_round()
  said = texts_during(round, Feedback.new(), 0.2, { move_x = 1 })
  equal(said["CRUSHED! 1 OF 3"], true, "a Shove")
end

tests["rival: you can tell who can Shove whom"] = function()
  local round, rival = still_rival_round(9, 5, 1)
  stand(round, 5, 5, 3)
  equal(rival:can_be_shoved(round), false, "it, on free floor")
  equal(rival:threatens(round, round.players[1]), false, "you, on free floor")
  own_area(round, 9, 5, 10, 6)
  equal(rival:can_be_shoved(round), true, "it, on your Ground")
  round.board:erase({ { x = 9, y = 5 } })
  equal(rival:can_be_shoved(round), true, "it, from the right alone")
  round.board:erase({ { x = 10, y = 5 } })
  equal(rival:can_be_shoved(round), false, "it, with no whole side on your Ground")
  blight_area(round, 5, 5, 6, 6)
  equal(rival:threatens(round, round.players[1]), true, "you, on Blight")
  stand(round, 5, 5, 2)
  equal(rival:can_be_shoved(round), false, "it, when you are too small")
  stand(round, 5, 5, 4)
  equal(rival:threatens(round, round.players[1]), false, "you, when you are bigger")
end

tests["laser: a step you tapped before the shot waits for nothing: stunned, you stay"] = function()
  local round = shooting_round(2)
  until_mood(round, "aiming")
  run(round, 0.45)
  local x = round.players[1].x
  round:update(DT, intent({ move_x = 1, tap_x = 1 }))
  round.players[1].glide = 0.01
  round.players[1].queued = { x = 1, y = 0 }
  round.boss:set_wait(DT / 2)
  round:update(DT, intent())
  equal(round.players[1].stunned > 0, true, "stunned")
  run(round, 0.4)
  equal(round.players[1].x, x + 1, "only the step you were in")
end

tests["mark: a Form owed while it falls returns only after a whole tremble"] = function()
  local round, rival = edge_round()
  rival.passed[1] = true
  rival:take_form()
  rival:put(18, 5)
  rival.rotation = 1
  stand(round, 15, 5, Forms.SQUARE)
  run(round, 1.4)
  equal(rival.size, 3, "Pieces while it trembles")
  equal(saw(round, 0.3, { move_x = 1 }, "rival_crushed"), true, "a Crush")
  until_mood(round, "returning")
  run(round, 1.1)
  equal(rival:is_on_floor(), true, "it is back")
  equal(rival.size, 1, "Pieces as it lands")
  run(round, 1.2)
  equal(rival.size, 1, "Pieces while it trembles again")
  run(round, 0.5)
  equal(rival.size, 3, "Pieces after that")
end

tests["rival: a Purge can put your Ground under it, so that you can Shove it"] = function()
  local round, rival = still_rival_round(9, 5)
  own_area(round, 7, 4, 10, 6)
  round.blight:beat_at(7, 5)
  for y = 4, 6 do
    for x = 8, 10 do round.board:blight(x, y, round.blight.heart) end
  end
  equal(rival:can_be_shoved(round), false, "on its Blight")
  stand(round, 6, 5, Forms.SQUARE)
  equal(saw(round, 3, { capture = true }, "heart_purged"), true, "a Purge")
  step_once(round, 1, 0)
  equal(rival_at(round), "10,5", "the Rival")
end

tests["rival: after a Capture it only walks for a while, less long the smaller it is"] = function()
  for size, time in pairs({ [Forms.SQUARE] = 4, [3] = 3, [Forms.DOT] = 2 }) do
    local round = rival_round(9, 5, (Forms.SQUARE - size) // 2)
    until_mood(round, "resting")
    blight_area(round, 1, 1, 18, 10)
    stand(round, 6, 5)
    for x = 12, 18 do round.board:claim(x, 1) end -- something to go for
    equal(round.boss:threatens(round, round.players[1]), false, size .. " Pieces, a Shove to fear")
    local walked_from = rival_at(round)
    local busy = false
    for _ = 1, (time - 0.1) / DT do
      round:update(DT, intent())
      local mood = round.boss.mood
      busy = busy or mood == "capturing" or mood == "aiming" or round.players[1].pushed
    end
    equal(busy, false, size .. " Pieces, anything but a walk")
    equal(rival_at(round) ~= walked_from, true, size .. " Pieces, it walked")
    run(round, 0.2)
    equal(round.boss:threatens(round, round.players[1]), true, size .. " Pieces, a Shove to fear after that")
  end
end

tests["rival: it leaves its Heart at once, and doesn't Capture where it would stand on it"] = function()
  local round, rival = rival_round(9, 5)
  own_area(round, 1, 1, 18, 5)
  until_mood(round, "resting")
  local heart, covered = round.blight.heart, 0
  for _ = 1, 4 / DT do
    round:update(DT, intent())
    if rival:covers(heart.x, heart.y) then covered = covered + DT end
  end
  equal(covered < 1.5, true, "seconds on its Heart, " .. covered)
  until_mood(round, "capturing")
  equal(rival:covers(heart.x, heart.y), false, "its next Capture is on the Heart")
end

tests["rival: its Heart takes a Cell every 1.4 s, half as fast as those that come by themselves"] = function()
  local function taken_in_7_s(place, leave)
    local round = Round.new(World3[place])
    round.spawn_wait = math.huge
    own_area(round, 6, 5, 13, 6)
    if round.boss then round.boss.update = function() end end
    leave(round)
    local before = count_blight(round)
    run(round, 7.1)
    return count_blight(round) - before
  end
  equal(taken_in_7_s(3, function(round) round:take_with_heart({ { x = 9, y = 5 } }, 9, 5) end), 5, "Cells by its Heart")
  equal(taken_in_7_s(1, function(round) round.blight:beat_at(9, 5) end), 10, "Cells by another")
end

-- What the voice is about to say after what happened in a Round, to player 1 if `number` is left out.
local function callout_of(round, event, detail, number)
  local voice = Voice.new()
  round.events = { { name = event, x = 1, y = 1, detail = detail, player = number or 1 } }
  Voice.hear(voice, round)
  return voice.waiting
end

tests["the voice says what you buy, lose and crush"] = function()
  local round = Round.new(Boards[1])
  local player = round.players[1]
  player.ranks.speed = 2
  equal(callout_of(round, "rank_up", "speed"), "speed_up", "the second Rank")
  player.ranks.speed = Tuning.max_rank
  equal(callout_of(round, "rank_up", "speed"), "speed_max", "the last Rank")
  equal(callout_of(round, "shielded"), "shield_up", "a Shield bought")
  equal(callout_of(round, "lost_shield"), "shield_down", "a Shield lost")
  equal(callout_of(round, "lost_ranks"), "power_down", "Ranks lost")
  player.size = 3
  equal(callout_of(round, "grew", "Angle"), "angle", "a Form gained")
  equal(callout_of(round, "lost_piece"), "angle", "a Form lost")
  equal(callout_of(round, "crushed"), "crushed", "a Crush")
  equal(callout_of(round, "dropped", { dx = 0, dy = -1 }), "goodbye", "a Monster you push into a Pit")
  equal(callout_of(round, "dropped", { dx = 0, dy = 0 }), nil, "one that a Collapse or a Pull drops")
  equal(callout_of(round, "killed"), nil, "a Monster shot")
end

tests["the voice speaks for both of two players"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  first.size, first.ranks.speed = Forms.SQUARE, 1
  second.size, second.ranks.speed = 2, Tuning.max_rank
  equal(callout_of(round, "grew", "Line", 2), "line", "the Form of the second")
  equal(callout_of(round, "rank_up", "speed", 2), "speed_max", "the Rank of the second")
  equal(callout_of(round, "rank_up", "speed", 1), "speed_up", "the Rank of the first")
  second:place(9, 9)
  round:hurt_player(second, "ghost")
  local voice = Voice.new()
  Voice.hear(voice, round)
  equal(voice.waiting, "power_down", "a Life of the second, with its Ranks")
end

tests["every callout the game can ask for exists"] = function()
  local round = Round.new(Boards[1])
  for size = 1, 5 do
    round.players[1].size = size
    equal(Voice.CALLOUTS[callout_of(round, "lost_piece")] ~= nil, true, Forms.name(size))
  end
  for power in pairs(round.players[1].ranks) do
    for _, rank in ipairs({ 1, Tuning.max_rank }) do
      round.players[1].ranks[power] = rank
      equal(Voice.CALLOUTS[callout_of(round, "rank_up", power)] ~= nil, true, power .. " at " .. rank)
    end
  end
end

tests["a lost life costs ranks only if you had some"] = function()
  for _, rank in ipairs({ 0, 1 }) do
    local round = Round.new(Boards[1])
    round.players[1].ranks.laser = rank
    round:hurt_player(round.players[1], "ghost")
    local lost = false
    for _, event in ipairs(round.events) do lost = lost or event.name == "lost_ranks" end
    equal(lost, rank > 0, "Ranks lost at Rank " .. rank)
  end
end

tests["the newest callout wins, but nothing small cuts off an urgent one"] = function()
  local voice = Voice.new()
  Voice.say(voice, "speed_up")
  Voice.say(voice, "shield_down")
  equal(voice.waiting, "shield_down", "the newest")
  Voice.say(voice, "hurry")
  equal(voice.waiting, "hurry", "an urgent one")
  Voice.say(voice, "speed_up")
  equal(voice.waiting, "hurry", "a small one after it")
  Voice.say(voice, "game_over")
  equal(voice.waiting, "game_over", "another urgent one")
end

tests["the voice goes from female to male to off, and is remembered by name"] = function()
  local voice = Voice.new()
  equal(voice.kind, "female", "at first")
  for _, kind in ipairs({ "male", "off", "female" }) do
    Voice.switch(voice)
    equal(voice.kind, kind, "the next one")
    equal(voice.waiting, kind ~= "off" and "ready" or nil, "what it says as " .. kind)
  end
  for _, kind in ipairs(Voice.KINDS) do equal(Voice.new(kind).kind, kind, "remembered") end
  equal(Voice.new("robot").kind, "female", "one that doesn't exist")
end

-- The first event of that name within `time` seconds. Returns nil if there is none.
local function first_event(round, time, name)
  for _ = 1, time / DT do
    round:update(DT, intent())
    for _, event in ipairs(round.events) do
      if event.name == name then return event end
    end
  end
end

tests["shove: you fall around the middle of the Pit, and start again once you are gone"] = function()
  local round = rival_round(11, 6)
  blight_area(round, 7, 5, 12, 10)
  stand(round, 7, 7) -- beside the Pit of the columns 5 and 6 and the rows 7 and 8
  local fall = first_event(round, 3, "you_fell").detail
  equal(fall.hole.x .. "," .. fall.hole.y, "5.0,7.0", "the middle of the Pit, in Cells from the corner")
  equal(#fall.cells, 1, "Pieces that fall")
  run(round, Tuning.your_fall - 0.1, { move_x = 1 })
  equal(round.players[1].x, 1, "your column while you fall")
  run(round, 0.3, { move_x = 1 })
  equal(round.players[1].x > 1, true, "you move again")
  equal(round.players[1].invulnerable > 1, true, "you keep the usual time Invulnerable after it")
end

tests["shove: at the edge it Crushes you, and you start again after that"] = function()
  local round = rival_round(9, 9)
  blight_area(round, 1, 8, 18, 10)
  stand(round, 6, 9)
  equal(first_event(round, 9, "you_were_crushed") ~= nil, true, "a Crush")
  equal(round.lives, Tuning.lives[1] - 1, "lives")
  run(round, Tuning.shove_crush - 0.1, { move_x = 1 })
  equal(round.players[1].x, 1, "your column during the Crush")
  run(round, 0.3, { move_x = 1 })
  equal(round.players[1].x > 1, true, "you move again")
  equal(saw(round, 0, nil, "you_fell"), false, "a fall")
end

tests["shove: your fall shows to its end, also that of your last Life"] = function()
  local round, juice = rival_round(11, 6), Feedback.new()
  blight_area(round, 7, 5, 12, 10)
  stand(round, 7, 7)
  round.lives = 1
  local shown = 0
  for _ = 1, 4 / DT do
    round:update(DT, intent())
    Feedback.update(juice, round, DT)
    if round.outcome and Feedback.is_lost(juice) then shown = shown + DT end
  end
  equal(round.outcome, "lost", "outcome")
  equal(math.abs(shown - Tuning.your_fall) < 0.05, true, "how long it shows, not " .. shown)
  equal(Feedback.is_lost(juice), false, "over at the end")
end

tests["heart: you can see how long it has left, less once the Rival is about to leave another"] = function()
  local round, rival = rival_round(9, 5)
  equal(round:heart_time_left(), nil, "without a Heart")
  round:take_with_heart({ { x = 3, y = 3 } }, 3, 3)
  equal(round:heart_time_left(), 15, "at first")
  until_mood(round, "capturing")
  equal(math.abs(round:heart_time_left() - 3.2) < 0.05, true, "during its Capture")
  round.players[1].ranks.laser = 1
  rival:struck(round, round.players[1])
  equal(round:heart_time_left() > 12, true, "once you have stopped that")
end

tests["heart: on a Board without a Boss it counts down from 15 s, after its warning"] = function()
  local round = Round.new(World3[1])
  round.spawn_wait = math.huge
  round.blight:warn_at(9, 5)
  equal(round:heart_time_left(), nil, "during the warning")
  round.blight:beat_at(9, 5)
  run(round, 5)
  equal(math.abs(round:heart_time_left() - 10) < 0.05, true, "after 5 s")
end

tests["3-3: two Shards hide near you at first, and every four Cells bring one more, also Cells you take back"] = function()
  local round = Round.new(World3[3])
  local function hidden()
    local count = 0
    for _ in pairs(round.board.shards) do count = count + 1 end
    return count
  end
  equal(hidden(), 2, "Shards at first")
  local lost = {}
  for x = 1, 4 do lost[x] = { x = x, y = 10 } end
  round.board.shards = {}
  round:hide_new_shards({ lost[1], lost[2], lost[3] }) -- without `pays`: they were yours before
  equal(hidden(), 0, "Shards after three Cells")
  round:hide_new_shards({ lost[4] })
  equal(hidden(), 1, "Shards after four")
end

-- The CPU plays the second of two players in this `round` for some seconds, while the first does what
-- `changes` say. `watch(time)`, if given, is asked after each update, and ends it by returning true.
-- Returns the time it took.
local function play_with_cpu(round, seconds, changes, watch, cpu)
  cpu = cpu or Cpu.new()
  for i = 1, util.round(seconds / DT) do
    round:update(DT, intent(changes), cpu:intent(DT, round))
    if watch and watch(i * DT) then return i * DT end
  end
  return seconds
end

tests["the CPU Captures free Cells in its own part of the Board"] = function()
  local round = quiet_round(2)
  play_with_cpu(round, 20)
  equal(round.players[2].captured >= 9, true, "at least 9 Cells in 20 seconds, not " .. round.players[2].captured)
  for x = 1, Board.COLS // 2 - 2 do
    for y = 1, Board.ROWS do
      equal(round.board:owns(x, y), x == 1 and y == 1, ("Ground at %d,%d, on your side"):format(x, y))
    end
  end
end

-- A round in which the CPU has its body at (x, y), with some Ground of its own there if `ground` lists it.
local function round_with_cpu_at(x, y, ground)
  local round = quiet_round(2)
  round.players[2]:place(x, y)
  own(round, ground or {})
  return round, round.players[2]
end

tests["the CPU plays on the next Board too, with the Build it had"] = function()
  local game, cpu = Run.new(2), Cpu.new()
  play_with_cpu(game.round, 5, {}, nil, cpu)
  game.round.players[1].ranks.capture = 1
  play_with_cpu(game.round, 1, {}, nil, cpu)
  local build = cpu.build
  equal(build.says, "fast", "what it builds")
  game.round.outcome = "cleared"
  game:advance()
  game.round.spawn_wait = math.huge
  game.round.players[1].ranks.capture = 0
  local next_cpu = Cpu.after(cpu)
  play_with_cpu(game.round, 10, {}, nil, next_cpu)
  equal(next_cpu.build, build, "its Build")
  equal(game.round.players[2].captured > 2, true, "it Captures")
end

tests["the CPU leaves the line of an aiming Dasher, but not before it can have seen it"] = function()
  local round, cpu_body = round_with_cpu_at(13, 5)
  local cpu, aimed_at = Cpu.new(), nil
  play_with_cpu(round, 0.6, {}, nil, cpu)
  equal(cpu_body.capturing, true, "it Captures")
  local dasher = add_dasher(round, 9, 5)
  local time = play_with_cpu(round, 5, {}, function(time)
    if dasher.mood == "aiming" then aimed_at = aimed_at or time end
    return aimed_at ~= nil and cpu_body.y ~= 5
  end, cpu)
  equal(time < 5, true, "it left")
  local reaction = time - aimed_at
  equal(reaction >= 0.25 and reaction <= 0.4, true, ("after 0.25 to 0.4 seconds, not %.2f"):format(reaction))
  play_with_cpu(round, 1.5, {}, nil, cpu)
  equal(round.stats.hits, 0, "Hits")
end

tests["the CPU doesn't leave Ground across the line of a Dasher about to dash"] = function()
  local hits, captured = 0, 0
  for x = 5, 11 do
    -- All is Ground up to column 11. The CPU comes from so far to the left, to Capture on the right.
    local round, cpu_body = round_with_cpu_at(x, 5)
    for ground_x = 1, 11 do
      for y = 1, Board.ROWS do own(round, { { x = ground_x, y = y } }) end
    end
    local dasher = add_dasher(round, 11, 9)
    dasher.mood, dasher.dx, dasher.dy, dasher.angle, dasher.wait = "aiming", 0, -1, -math.pi / 2, Tuning.dasher_warning
    play_with_cpu(round, 1.5)
    hits = hits + round.stats.hits
    round.monsters = {}
    play_with_cpu(round, 3)
    if cpu_body.captured > 0 then captured = captured + 1 end
  end
  equal(hits, 0, "Hits")
  equal(captured >= 6, true, ("it still goes on to Capture, %d times out of 7"):format(captured))
end

tests["the CPU goes back to Ground from a Hunter that it can't finish a Capture before"] = function()
  local round, cpu_body = round_with_cpu_at(13, 5, { { x = 14, y = 5 }, { x = 15, y = 5 } })
  round.board.pressure = { { below = 1, hunter_speed = 1, interval = math.huge } }
  local cpu = Cpu.new()
  play_with_cpu(round, 0.5, {}, nil, cpu)
  equal(cpu_body.capturing, true, "it Captures")
  add_hunter(round, 9.5, 4.5)
  local time = play_with_cpu(round, 3, {}, function() return cpu_body:is_safe(round.board) end, cpu)
  equal(time < 1, true, "it is Safe in time")
  equal(cell_of(cpu_body), "14,5", "cell")
  equal(round.stats.hits, 0, "Hits")
end

tests["the CPU makes room when you push into it, also from a Capture"] = function()
  local function push_into_cpu_at(x, y, dx, dy)
    local round, cpu_body = round_with_cpu_at(x, y)
    local cpu, you = Cpu.new(), round.players[1]
    play_with_cpu(round, 0.5, {}, nil, cpu)
    equal(cpu_body.capturing, true, "it Captures")
    you:place(x - dx, y - dy)
    play_with_cpu(round, 0.7, { move_x = dx, move_y = dy }, nil, cpu)
    equal((you.x - x) * dx + (you.y - y) * dy > 0, true, ("you got past %d,%d, going %d,%d"):format(x, y, dx, dy))
  end
  push_into_cpu_at(14, 5, 1, 0)
  push_into_cpu_at(14, 5, 0, 1)
  push_into_cpu_at(14, 5, 0, -1)
  push_into_cpu_at(18, 6, 0, 1) -- along the edge, there is only one side to go to
end

tests["the CPU stays if its Capture is about to finish while you push"] = function()
  local round, cpu_body = round_with_cpu_at(14, 5)
  local cpu = Cpu.new()
  play_with_cpu(round, 5, {}, function() return round.board:capture_progress(14, 5) > 0.7 end, cpu)
  round.players[1]:place(13, 5)
  play_with_cpu(round, 0.6, { move_x = 1 }, function() return round.board:owns(14, 5) or cpu_body.x ~= 14 end, cpu)
  equal(round.board:owns(14, 5), true, "it finished its Capture first")
  play_with_cpu(round, 1, { move_x = 1 }, nil, cpu)
  equal(round.players[1].x > 14, true, "then it made room")
end

-- A round at the Goal, with the Door found at (12, 5) and all of the right half Ground.
local function round_with_door()
  local round, cpu_body = round_with_cpu_at(16, 8)
  for x = 9, Board.COLS do
    for y = 1, Board.ROWS do own(round, { { x = x, y = y } }) end
  end
  round.board.door = { x = 12, y = 5 }
  round.board.goal = 0.4
  round:update(DT, intent(), intent())
  round.players[1]:place(12, 5)
  return round, cpu_body
end

tests["the CPU doesn't leave before you, and soon after you"] = function()
  local round, cpu_body = round_with_door()
  local cpu = Cpu.new()
  round.players[1]:place(10, 5)
  play_with_cpu(round, 10, {}, nil, cpu)
  equal(cpu_body.is_out, false, "is it Out while you wait")
  equal(cpu_body.captured > 0, true, "it goes on Capturing")
  round.players[1]:place(12, 5)
  round:update(DT, intent(), cpu:intent(DT, round)) -- a new press leaves
  local time = play_with_cpu(round, 6, { capture = true }, function() return round.outcome end, cpu)
  equal(round.players[1].is_out, true, "you are Out")
  equal(round.outcome, "cleared", "the Board")
  equal(time < 5, true, "it took less than 5 seconds")
end

tests["the CPU stays while you Capture, also with the Door found and the Ghost there"] = function()
  local round, cpu_body = round_with_door()
  local you, cpu, left_at = round.players[1], Cpu.new(), nil
  round.overtime = Tuning.ghost_times[1]
  you:place(4, 5)
  play_with_cpu(round, 12, { capture = true }, function(time)
    you.invulnerable = 1
    if not round.board:can_capture(you:cells()) then you:place(you.x, you.y % Board.ROWS + 1) end
    if cpu_body.is_out then left_at = left_at or time end
  end, cpu)
  equal(left_at, nil, "when it left")
  equal(round.lives, 5, "Lives")
end

tests["the CPU gets out of the Ghost's way while it looks for the Door"] = function()
  for y = 2, Board.ROWS, 4 do
    local round, cpu_body = round_with_door()
    round.players[1].is_out = true
    round.board:erase({ { x = 12, y = 5 } })
    round.board.door = { x = 1, y = 9 }
    round.overtime = Tuning.ghost_times[1]
    cpu_body:place(16, y)
    local time = play_with_cpu(round, 18, {}, function()
      return round.lives < 5 or round.board:is_door_found()
    end)
    equal(round.lives, 5, ("Lives after %.1f seconds from row %d"):format(time, y))
    equal(cpu_body.captured >= 3, true, "it goes on searching from row " .. y)
  end
end

tests["the CPU leaves past the Ghost once you are Out"] = function()
  for x = 9, Board.COLS, 3 do
    local round = round_with_door()
    round.players[1].is_out = true
    round.players[2]:place(x, 9)
    round.overtime = Tuning.ghost_times[1]
    add_ghost(round, 13.5, 2.5, 2)
    local time = play_with_cpu(round, 20, {}, function() return round.outcome end)
    equal(round.outcome, "cleared", "from column " .. x)
    equal(round.lives, 5, ("Lives after %.1f seconds from column %d"):format(time, x))
  end
end

tests["the CPU waits for Hunters on its way to the Door, and still gets there"] = function()
  for seed = 1, 6 do
    math.randomseed(seed)
    local round, cpu_body = round_with_door()
    round.board.pressure = { { below = 1, hunter_speed = 1, interval = math.huge } }
    round.players[1].is_out = true
    own(round, { { x = 2, y = 5 }, { x = 2, y = 6 }, { x = 3, y = 5 } })
    cpu_body:place(2, 5)
    add_hunter(round, 5.5, 4.5)
    add_hunter(round, 6.5, 6.5)
    play_with_cpu(round, 40, {}, function() return round.outcome end)
    equal(round.outcome, "cleared", "the Board with seed " .. seed)
    equal(round.stats.hits, 0, "Hits with seed " .. seed)
  end
end

tests["the CPU leaves in any Form"] = function()
  for size = 1, Forms.SQUARE do
    local round, cpu_body = round_with_door()
    cpu_body:place(15, 7)
    cpu_body.size = size
    round.players[1].is_out = true
    play_with_cpu(round, 12, {}, function() return round.outcome end)
    equal(round.outcome, "cleared", Forms.name(size))
  end
end

tests["the CPU Captures in any Form"] = function()
  for size = 1, Forms.SQUARE do
    local round, cpu_body = round_with_cpu_at(16, 8)
    cpu_body.size = size
    play_with_cpu(round, 10)
    equal(cpu_body.captured >= 3 * #cpu_body:cells(), true, ("%s took %d Cells"):format(Forms.name(size), cpu_body.captured))
  end
end

-- A round for two at the Goal, with the CPU at (15, 5) and all Ground but for two free patches: around it, and at the
-- left edge. You are at (`x`, 5), and the Door hides at (door_x, 5).
local function search_round(x, door_x)
  local round, cpu_body = round_with_cpu_at(15, 5)
  for cx = 1, Board.COLS do
    for cy = 1, Board.ROWS do
      local is_free = cy >= 4 and cy <= 6 and (cx <= 3 or cx >= 13)
      if not is_free then own(round, { { x = cx, y = cy } }) end
    end
  end
  round:update(DT, intent(), intent())
  round.board.door = { x = door_x, y = 5 }
  round.players[1]:place(x, 5)
  return round, cpu_body
end

-- The free Cells left there.
local function count_free(round, left, right)
  local count = 0
  for x = left, right do
    for y = 1, Board.ROWS do count = count + (round.board:owns(x, y) and 0 or 1) end
  end
  return count
end

tests["the CPU looks for the Door where a Capture by either of you was hot, and not where it was cold"] = function()
  -- By your Capture, before it has ended one of its own.
  for door_x, is_far in pairs({ [1] = true, [17] = false }) do
    local round, cpu_body = search_round(13, door_x)
    cpu_body:place(10, 5)
    round.board.progress[round.board:index(13, 5)] = 0.9
    local cpu, near = Cpu.new(), nil
    round:update(DT, intent({ capture = true }), cpu:intent(DT, round))
    play_with_cpu(round, 0.5, { capture = true }, nil, cpu)
    near = count_free(round, 13, 18)
    play_with_cpu(round, 6, {}, function() return cpu_body.captured > 0 end, cpu)
    equal(count_free(round, 13, 18) == near, is_far, "does it leave your patch alone with the Door at " .. door_x)
  end
  -- By its own.
  local round, cpu_body = search_round(9, 1)
  local time = play_with_cpu(round, 30, {}, function() return round.board:is_door_found() end)
  equal(round.board:is_door_found(), true, "it found the Door")
  equal(count_free(round, 13, 18) >= 16, true, "it gave up the cold patch")
  equal(time < 20, true, ("within 20 seconds, not %.1f"):format(time))
end

tests["what is hidden changes nothing the CPU does"] = function()
  local function way(shard, door)
    math.randomseed(7)
    local round, cpu_body = round_with_cpu_at(16, 8)
    round.glints.wait = math.huge
    round.board.shards = { [round.board:index(shard.x, shard.y)] = true }
    round.board.door = door
    local cells = {}
    play_with_cpu(round, 6, {}, function()
      if cells[#cells] ~= cell_of(cpu_body) then table.insert(cells, cell_of(cpu_body)) end
    end)
    return table.concat(cells, " ")
  end
  local expected = way({ x = 1, y = 9 }, { x = 2, y = 9 })
  equal(way({ x = 17, y = 5 }, { x = 14, y = 10 }), expected, "its way with the Shard and the Door near it")
end

tests["the CPU finds the Door, waits for you, and leaves after you, also with the Ghost there"] = function()
  for _, overtime in ipairs({ 0, Tuning.ghost_times[1] }) do
    local round, cpu_body = search_round(9, 3)
    local you, cpu = round.players[1], Cpu.new()
    round.overtime = overtime
    -- Its own Ghost takes a Life from it on the way, which costs time.
    play_with_cpu(round, 45, {}, function()
      you.invulnerable = 1
      return round.board:is_door_found()
    end, cpu)
    equal(round.board:is_door_found(), true, "it found the Door")
    local lives = round.lives
    play_with_cpu(round, 5, {}, function() you.invulnerable = 1 end, cpu)
    equal(cpu_body.is_out, false, "is it Out before you")
    if cpu_body:covers(3, 5) then cpu_body:place(6, 5) end
    you:place(3, 5)
    local time = play_with_cpu(round, 25, { capture = true }, function() return round.outcome end, cpu)
    equal(you.is_out, true, "are you Out")
    equal(round.outcome, "cleared", "the Board")
    equal(round.lives, lives, ("Lives after %.1f seconds"):format(time))
  end
end

tests["the CPU finds the Door in the crater of the Stomper, waits for you, and leaves after you"] = function()
  for seed = 1, 4 do
    math.randomseed(seed)
    local round = Round.new(Boards[3], 2)
    local you, cpu_body, boss, cpu = round.players[1], round.players[2], round.boss, Cpu.new()
    play_with_cpu(round, 1, {}, nil, cpu)
    round.board.armor = 0
    boss.x, boss.y, boss.from_x, boss.from_y, boss.toughness = 3, 4, 3, 4, 1
    own(round, boss:cells())
    round:stomp()
    equal(round.calm, true, "the last blow")
    local time = play_with_cpu(round, 30, {}, function() return round.board:is_door_found() end, cpu)
    equal(time < 20, true, ("it found the Door within 20 seconds, not %.1f"):format(time))
    play_with_cpu(round, 5, {}, nil, cpu)
    equal(cpu_body.is_out, false, "is it Out before you")
    local door = round.board.door
    if cpu_body:covers(door.x, door.y) then cpu_body:place(door.x + 5, door.y) end
    you:place(door.x, door.y)
    play_with_cpu(round, 15, { capture = true }, function() return round.outcome end, cpu)
    equal(you.is_out, true, "are you Out")
    equal(round.outcome, "cleared", "the Board")
  end
end

-- What the CPU does for 8 seconds after the Goal, with the Door at that cell, while you Capture one Cell: one entry
-- for each update. The second value has what the Captures of either of you told in each.
local function search_steps(door)
  math.randomseed(7)
  local round, cpu_body = round_with_cpu_at(14, 5)
  own_first(round, 60)
  round.board.goal = 0.3
  round:update(DT, intent(), intent())
  round.board.door = door
  round.players[1]:place(6, 5)
  local cpu, steps, told = Cpu.new(), {}, {}
  for i = 1, 8 * 60 do
    local wish = cpu:intent(DT, round)
    steps[i] = ("%s %s %s %s"):format(wish.move_x, wish.move_y, wish.turn, wish.capture)
    round:update(DT, intent({ capture = true }), wish)
    told[i] = ""
    for _, event in ipairs(round.events) do
      if event.name == "searched" then told[i] = told[i] .. event.player .. event.detail.warmth end
      if event.name == "door_found" then told[i] = told[i] .. event.player .. "found" end
    end
  end
  equal(cpu_body.captured > 0, true, "it Captures")
  return steps, told
end

local function first_difference(list, other)
  for i, value in ipairs(list) do
    if value ~= other[i] then return i end
  end
  return math.huge
end

tests["where the Door hides changes no step of the CPU until a Capture tells it"] = function()
  local steps, told = search_steps({ x = 1, y = 10 })
  local changed = 0
  local doors = { { x = 1, y = 9 }, { x = 7, y = 6 }, { x = 10, y = 9 }, { x = 18, y = 5 }, { x = 18, y = 10 } }
  for _, door in ipairs(doors) do
    local other_steps, other_told = search_steps(door)
    local at, told_at = first_difference(steps, other_steps), first_difference(told, other_told)
    local where = (" with the Door at %d,%d"):format(door.x, door.y)
    equal(at == math.huge or at >= told_at + 0.25 / DT, true, "it does the same before it can know" .. where)
    if at < math.huge then changed = changed + 1 end
  end
  equal(changed >= 3, true, "and then what it was told changes its way, for so many Doors: " .. changed)
end

tests["with the CPU, the same seed gives the same Run"] = function()
  local function play(seed)
    math.randomseed(seed)
    local round, cpu, trace = Round.new(Boards[1], 2), Cpu.new(), {}
    play_with_cpu(round, 25, {}, function()
      if #round.events > 0 then table.insert(trace, ("%s %.4f"):format(round.events[1].name, round.events[1].x or 0)) end
    end, cpu)
    return table.concat(trace, " ")
  end
  local first = play(3)
  equal(play(3), first, "the same seed")
  equal(play(4) == first, false, "another seed gives the same")
end

-- Changes for player 1, who Captures one Cell after another to the right: call `go_on` after each update.
local function capture_a_row(round)
  local changes, you = {}, round.players[1]
  local function go_on()
    changes.capture = round.board:can_capture(you:cells())
    changes.move_x = changes.capture and 0 or 1
  end
  go_on()
  return changes, go_on
end

-- A round in which you Capture along the bottom as a Zigzag, which is heard from afar, and Hunters are as
-- fast as at 30% of Board 1.
local function round_with_your_capture(cpu_x, cpu_y)
  local round = round_with_cpu_at(cpu_x, cpu_y)
  round.board.pressure = { { below = 1, hunter_speed = 0.7, interval = math.huge } }
  stand(round, 3, 8, 4)
  return round
end

local function distance_to_you(round, monster)
  local x, y = round.players[1]:centre()
  return util.vec_dist(monster, { x = x, y = y })
end

tests["the CPU draws a Hunter away from your Capture"] = function()
  local round, cpu = round_with_your_capture(14, 6), Cpu.new()
  local changes, go_on = capture_a_row(round)
  play_with_cpu(round, 0.5, changes, go_on, cpu)
  local hunter, taken = add_hunter(round, 8.6, 5.2), nil
  play_with_cpu(round, 6, changes, function(time)
    go_on()
    if hunter.prey == round.players[2] then taken = taken or time end
    equal(hunter.prey ~= round.players[1], true, "it never goes for you")
  end, cpu)
  equal(taken ~= nil and taken < 2, true, "it went for the CPU at once")
  equal(distance_to_you(round, hunter) > Tuning.noise[4], true, "it is out of earshot of you")
  equal(round.stats.hits, 0, "Hits")
  equal(round.players[1].captured >= 3, true, "you got your Cells")
end

tests["the CPU draws Dashers away from your Capture"] = function()
  local taken = 0
  for seed = 1, 10 do
    math.randomseed(seed)
    local round = round_with_cpu_at(12, 5)
    round.players[1]:place(3, 9)
    local dasher = add_dasher(round, 5, 5)
    local changes, go_on = capture_a_row(round)
    play_with_cpu(round, 6, changes, function()
      go_on()
      return dasher.prey ~= nil
    end)
    if dasher.prey == round.players[2] then taken = taken + 1 end
  end
  equal(taken >= 8, true, ("it went for the CPU first, %d times out of 10"):format(taken))
end

tests["the CPU Captures away from you while a Hunter is after you"] = function()
  local round, cpu_body = round_with_cpu_at(11, 6)
  local you, near = round.players[1], 0
  you:place(9, 5)
  local hunter = add_hunter(round, 7, 4.5)
  play_with_cpu(round, 8, {}, function(time)
    you.invulnerable = 1 -- so that it goes on
    if time > 0.5 then equal(hunter.prey, you, "whom it is after") end
    for _, event in ipairs(round.events) do
      if event.name == "captured" and distance_to_you(round, event) < 4 then near = near + 1 end
    end
  end)
  equal(cpu_body.captured >= 3, true, "at least 3 Cells, not " .. cpu_body.captured)
  equal(near <= 1, true, ("%d of them were near you"):format(near))
end

-- Whom a Hunter goes for that could hear you, with so many Lives left. `ground` lists more Ground.
local function lured_with(lives, ground)
  local round, cpu = round_with_your_capture(14, 6), Cpu.new()
  round.lives = lives
  own(round, ground)
  local changes, go_on = capture_a_row(round)
  play_with_cpu(round, 0.5, changes, go_on, cpu)
  local hunter, prey = add_hunter(round, 8.6, 5.2), nil
  play_with_cpu(round, 1.5, changes, function() -- before it has Captured Ground there itself
    go_on()
    prey = hunter.prey
    return prey ~= nil
  end, cpu)
  return prey and prey.number
end

tests["with two Lives or fewer, the CPU lures only with a way back to Ground"] = function()
  local shelter = {}
  for x = 8, 12 do table.insert(shelter, { x = x, y = 3 }) end
  equal(lured_with(3, {}), 2, "whom it went for with 3 Lives")
  equal(lured_with(2, {}) ~= 2, true, "with 2 Lives and no Ground near")
  equal(lured_with(2, shelter), 2, "with 2 Lives and Ground near")
end

tests["the CPU ends a Capture that is nearly done before it lures"] = function()
  -- Does it finish the one it is at, with `left` seconds to go as you begin yours near a Hunter?
  local function finishes(left)
    local round = round_with_your_capture(14, 6)
    local cpu, changes, go_on = Cpu.new(), capture_a_row(round)
    local done = 1 - left / Tuning.capture_time[1]
    play_with_cpu(round, 5, {}, function() return round.board:capture_progress(14, 6) >= done end, cpu)
    add_hunter(round, 8.6, 5.2)
    play_with_cpu(round, left + 0.1, changes, go_on, cpu)
    return round.board:owns(14, 6)
  end
  equal(finishes(0.5), true, "with 0.5 seconds to go")
  equal(finishes(1), false, "with 1 second to go")
end

tests["the CPU says that it lures, and speaks at most every 10 seconds"] = function()
  math.randomseed(5)
  local round, cpu, said, last = Round.new(Boards[1], 2), Cpu.new(), {}, nil
  round.lives = 99
  local changes, go_on = capture_a_row(round)
  round.players[1]:place(1, 5)
  play_with_cpu(round, 60, changes, function(time)
    go_on()
    if time % 24 > 12 then changes.capture, changes.move_x = false, 0 end -- you take a rest
    round.players[1].invulnerable = 1
    if round.players[1].x == Board.COLS then round.players[1]:place(1, round.players[1].y + 1) end
    if not cpu.says then return end
    table.insert(said, cpu.says)
    equal(not last or time - last >= 10, true, ("it spoke at %.1f and %.1f seconds"):format(last or 0, time))
    last = time
  end, cpu)
  equal(said[1], "lure", "the first it says")
  equal(said[2], "capture", "the second, as you rest")
end

-- Give the CPU so many Shards, one every 2.5 seconds. Returns what it buys, in order. It has two Shields, unless it
-- `is_bare`, so that it needs no Pieces to save a Life.
local function spend_shards(round, cpu, count, is_bare)
  round.players[2].shields = is_bare and 0 or 2
  local bought, names = {}, { grew = "piece", shielded = "shield" }
  for _ = 1, count do
    round:collect_shard(round.players[2], 1, 1)
    play_with_cpu(round, 2.5, {}, function()
      round.board.shards = {} -- so that it gets no others
      for _, event in ipairs(round.events) do
        local slot = event.name == "rank_up" and event.detail or names[event.name]
        if slot and event.player == 2 then table.insert(bought, slot) end
        equal(event.name, event.name ~= "refused" and event.name or nil, "something it can't buy")
      end
    end, cpu)
  end
  return table.concat(bought, " ")
end

tests["the CPU buys nothing before you do, and then what you lack"] = function()
  local round, cpu = quiet_round(2), Cpu.new()
  equal(spend_shards(round, cpu, 5), "", "before your first purchase")
  buy(round, "shield")
  equal(spend_shards(round, cpu, 5), "", "after a Shield, which says nothing")
  local fast, big = "speed laser", "capture piece"
  for yours, its in pairs({ capture = fast, piece = fast, speed = big, laser = big }) do
    round, cpu = quiet_round(2), Cpu.new()
    play_with_cpu(round, 0.5, {}, nil, cpu)
    buy(round, yours)
    equal(spend_shards(round, cpu, 8):sub(1, #its), its, "after you bought " .. yours)
  end
end

tests["the CPU picks a Build of its own once you have Captured 15% of the Board without buying"] = function()
  local picked = {}
  for seed = 1, 8 do
    math.randomseed(seed)
    local round, cpu = quiet_round(2), Cpu.new()
    round.players[1].captured = 27 -- of 180 Cells
    picked[spend_shards(round, cpu, 3)] = true
    if picked.speed and picked.capture then break end
  end
  equal(picked.speed and picked.capture, true, "it picks both, now and then")
  local round = quiet_round(2)
  round.players[1].captured = 26
  equal(spend_shards(round, Cpu.new(), 5), "", "with one Cell less")
end

tests["the CPU keeps a Build of its own until you have more Ranks in its main Power"] = function()
  -- By what it buys first: what comes next, what comes once you have more, and how many Shards those take.
  local expected = { speed = { "laser", 4, "capture", 3 }, capture = { "piece", 1, "speed", 2 } }
  for seed = 1, 8 do
    math.randomseed(seed)
    local round, cpu = quiet_round(2), Cpu.new()
    round.players[1].captured = 27
    local first = spend_shards(round, cpu, 3)
    local after = expected[first]
    if after then
      buy(round, first)
      round.players[2].bar:clear()
      equal(spend_shards(round, cpu, after[2]), after[1], "next, as you have no more " .. first .. " than it")
      buy(round, first)
      equal(spend_shards(round, cpu, after[4]), after[3], "once you have more " .. first)
      expected[first] = nil
    end
    if not next(expected) then return end
  end
  error("it never picked the other")
end

tests["the CPU buys Pieces first until it can take two Hits without losing a Life, whatever its Build"] = function()
  for yours, its in pairs({ capture = "piece piece speed laser", speed = "piece piece capture" }) do
    local round, cpu = quiet_round(2), Cpu.new()
    play_with_cpu(round, 0.5, {}, nil, cpu)
    buy(round, yours)
    equal(spend_shards(round, cpu, 8, true):sub(1, #its), its, "after you bought " .. yours)
    round.players[2].size = Forms.DOT
    round.players[2].bar:clear()
    equal(spend_shards(round, cpu, 1, true), "piece", "again, once Hits have cost them")
  end
  local round, cpu = quiet_round(2), Cpu.new()
  play_with_cpu(round, 0.5, {}, nil, cpu)
  buy(round, "capture")
  round.players[2].bar:advance()
  round.players[2].bar:advance()
  play_with_cpu(round, 1, {}, nil, cpu)
  equal(round.players[2].ranks.speed, 1, "it buys what is lit already, if it wants that")
end

-- A Shard on Cell (x, y) that has glinted already, or one on the floor there.
local function show_shard(round, x, y, is_drop)
  if is_drop then
    own(round, { { x = x, y = y } })
    table.insert(round.drops, { x = x, y = y })
  else
    round.board.shards[round.board:index(x, y)] = true
    round.board:mark_glinted(x, y)
  end
end

-- Who has just taken the Shard at (x, y)? Their number, or nil.
local function shard_taker(round, x, y)
  for _, event in ipairs(round.events) do
    if event.name == "shard" and event.x == x - 0.5 and event.y == y - 0.5 then return event.player end
  end
end

tests["the CPU goes for a Shard it is closer to than you, and leaves you the others"] = function()
  for _, is_drop in ipairs({ false, true }) do
    local what = is_drop and " on the floor" or " that has glinted"
    local round = round_for_two(6, 5, 16, 5)
    show_shard(round, 12, 5, is_drop)
    local time = play_with_cpu(round, 6, {}, function() return shard_taker(round, 12, 5) end)
    equal(shard_taker(round, 12, 5), 2, "who takes the one closer to the CPU" .. what)
    equal(time < 3.5, true, ("it goes there first, not after %.1f seconds"):format(time))
    round = round_for_two(12, 5, 16, 5)
    show_shard(round, 13, 5, is_drop)
    for x = 13, Board.COLS do
      for y = 1, Board.ROWS do
        if x + y > 20 or y < 4 then own(round, { { x = x, y = y } }) end -- little else to do nearby
      end
    end
    play_with_cpu(round, 25, {}, function()
      equal(shard_taker(round, 13, 5), nil, "who takes the one closer to you" .. what)
    end)
    round.players[1]:place(1, 9)
    round.players[2].bar:clear() -- it may have come upon others
    play_with_cpu(round, 25, {}, function() return shard_taker(round, 13, 5) end)
    equal(shard_taker(round, 13, 5), 2, "who takes it once you are far away" .. what)
  end
end

tests["the CPU leaves you a Shard that would light a Slot past the one it wants"] = function()
  for slot, taker in pairs({ piece = 2, speed = false }) do -- it waits for you with Speed lit
    for _, is_drop in ipairs({ false, true }) do
      local round, _, cpu_body = round_for_two(3, 5, 16, 5)
      repeat cpu_body.bar:advance() until cpu_body.bar:slot() == slot
      show_shard(round, 14, 5, is_drop)
      local here = round.board:index(14, 5)
      play_with_cpu(round, 10, {}, function()
        for i in pairs(round.board.shards) do
          if i ~= here then round.board.shards[i] = nil end -- so that it comes upon no others
        end
        return shard_taker(round, 14, 5)
      end)
      equal(shard_taker(round, 14, 5) or false, taker, "who takes one with " .. slot .. " lit")
    end
  end
  local round, _, cpu_body = round_for_two(3, 5, 15, 5) -- both at once would be too many
  cpu_body.size = 2
  cpu_body.bar:advance()
  own(round, { { x = 14, y = 4 }, { x = 14, y = 6 }, { x = 15, y = 4 }, { x = 15, y = 6 } })
  show_shard(round, 14, 5)
  show_shard(round, 15, 5)
  play_with_cpu(round, 10)
  equal(cpu_body.bar:slot() ~= "capture", true, "it doesn't take two for one")
end

tests["the CPU leaves you the next Shards once it has had more than you, but not for ever"] = function()
  -- When does it take one that it is closer to, if it has had so many and you so many?
  local function taken_after(its, yours, is_drop)
    local round, cpu = round_for_two(6, 5, 16, 5), Cpu.new()
    play_with_cpu(round, 0.5, {}, nil, cpu)
    for _ = 1, its do round:collect_shard(round.players[2], 1, 1) end
    for _ = 1, yours do round:collect_shard(round.players[1], 1, 1) end
    play_with_cpu(round, 0.5, {}, nil, cpu)
    round.players[2].bar:clear()
    show_shard(round, 12, 5, is_drop)
    return play_with_cpu(round, 45, {}, function() return shard_taker(round, 12, 5) end, cpu)
  end
  for _, is_drop in ipairs({ false, true }) do
    local after = taken_after(1, 0, is_drop)
    equal(after > 30 and after < 45, true, ("it waits for you first, not only %.1f seconds"):format(after))
    after = taken_after(1, 1, is_drop)
    equal(after < 6, true, ("it goes there at once if you had as many, not after %.1f seconds"):format(after))
  end
end

-- What the CPU does for 12 seconds with one Shard hidden at that cell: one entry for each update. The second value
-- has what anyone can know of the Shard by then.
local function shard_steps(shard, first_glint)
  math.randomseed(7)
  local round, cpu, steps, told, known = round_with_cpu_at(14, 5), Cpu.new(), {}, {}, ""
  round.board.shards = { [round.board:index(shard.x, shard.y)] = true }
  round.glints.wait = first_glint
  for i = 1, 12 * 60 do
    local wish = cpu:intent(DT, round)
    steps[i] = ("%s %s %s %s %s"):format(wish.move_x, wish.move_y, wish.turn, wish.capture, wish.buy)
    round:update(DT, intent(), wish)
    if #round.glints.cells > 0 or shard_taker(round, shard.x, shard.y) then known = "known" end
    told[i] = known
  end
  return steps, told
end

tests["moving a hidden Shard changes nothing the CPU does until it glints"] = function()
  local places = { { x = 18, y = 1 }, { x = 11, y = 2 }, { x = 15, y = 5 }, { x = 12, y = 9 }, { x = 6, y = 6 } }
  local changed = 0
  for _, glint in ipairs({ 1, 5, math.huge }) do
    local steps, told = shard_steps({ x = 2, y = 9 }, glint)
    for _, place in ipairs(places) do
      local other_steps, other_told = shard_steps(place, glint)
      local at = first_difference(steps, other_steps)
      local known_at = math.huge
      for i = #told, 1, -1 do
        if told[i] ~= "" or other_told[i] ~= "" then known_at = i end
      end
      local where = (" with the Shard at %d,%d"):format(place.x, place.y)
      equal(at == math.huge or at >= known_at, true, "it does the same before it can know" .. where)
      if glint == 1 then
        equal(at == math.huge or at >= known_at + 0.25 / DT, true, "it takes a moment to see the glint" .. where)
        if at < math.huge then changed = changed + 1 end
      end
    end
  end
  equal(changed >= 4, true, "a glint changes its way, for so many places: " .. changed)
end

tests["while you do nothing, the CPU Captures, whatever it builds"] = function()
  for _, slot in ipairs({ "speed", "capture" }) do
    local round, cpu = round_for_two(3, 8, 13, 5), Cpu.new()
    buy(round, slot)
    own(round, { { x = 3, y = 8 } })
    add_hunter(round, 3.5, 3.5).update = function() end -- a Monster that could be lured
    play_with_cpu(round, 12, {}, nil, cpu)
    equal(round.players[2].captured >= 5, true, ("5 Cells after you bought %s, not %d"):format(slot, round.players[2].captured))
  end
end

tests["while you Capture with a Hunter near you all the time, the CPU still Captures most of the time"] = function()
  local round, cpu = round_with_your_capture(14, 6), Cpu.new()
  local changes, go_on = capture_a_row(round)
  local hunter = add_hunter(round, 8.6, 5.2)
  hunter.update = function() end
  play_with_cpu(round, 25, changes, function()
    go_on()
    round.players[1].invulnerable = 1
  end, cpu)
  local captured = round.players[2].captured
  equal(captured >= 7, true, ("at least 7 Cells in 25 seconds, not %d"):format(captured))
end

tests["the CPU draws a Carrier away before any other Monster"] = function()
  for carrier = 1, 2 do
    local round, cpu = round_with_your_capture(14, 6), Cpu.new()
    local changes, go_on = capture_a_row(round)
    play_with_cpu(round, 0.5, changes, go_on, cpu)
    local hunters = { add_hunter(round, 8.6, 3.2), add_hunter(round, 8.6, 7.2) }
    for _, hunter in ipairs(hunters) do hunter.update = function() end end
    hunters[carrier].has_shard = true
    local nearer = 0
    play_with_cpu(round, 2, changes, function()
      go_on()
      local x, y = round.players[2]:centre()
      local function away(hunter) return util.vec_dist({ x = x, y = y }, { x = hunter.x, y = hunter.y }) end
      nearer = nearer + (away(hunters[carrier]) < away(hunters[3 - carrier]) and 1 or -1)
    end, cpu)
    equal(nearer > 0, true, "it is nearer to the Carrier, which is number " .. carrier)
  end
end

tests["the CPU looks for the Door after the Goal, also while something comes for your Capture"] = function()
  for _, is_goal in ipairs({ false, true }) do
    local round = round_with_your_capture(14, 6)
    local cpu_body = round.players[2]
    if is_goal then
      round.board.goal = 0.001
      round:update(DT, intent(), intent())
      round.board.door = { x = 1, y = 1 }
      round.board:erase({ { x = 1, y = 1 } })
    end
    local cpu, changes, go_on = Cpu.new(), capture_a_row(round)
    play_with_cpu(round, 0.5, changes, go_on, cpu)
    local hunter, drawn = add_hunter(round, 8.6, 5.2), false
    play_with_cpu(round, 4, changes, function()
      go_on()
      round.players[1].invulnerable = 1
      drawn = drawn or hunter.prey == cpu_body
    end, cpu)
    equal(drawn, not is_goal, "it draws the Hunter away, " .. (is_goal and "after" or "before") .. " the Goal")
    if is_goal then equal(cpu_body.captured >= 2, true, "it Captures, not " .. cpu_body.captured) end
  end
end

-- Does the CPU shoot in the next second, with that Laser Rank? `add` puts a Monster into the round.
local function shoots(x, y, rank, add)
  local round, cpu = round_for_two(4, 8, x, y), Cpu.new()
  round.players[2].ranks.laser = rank
  play_with_cpu(round, 0.4, {}, nil, cpu)
  add(round)
  return play_with_cpu(round, 1, {}, function()
    round.players[1].invulnerable = 1
    return count_events(round, "fired") > 0
  end, cpu) < 1
end

tests["with a Laser, the CPU shoots what comes for you or for it"] = function()
  local function after_you(round) add_hunter(round, 6.5, 7.5) end
  local function after_it(round) add_hunter(round, 9.5, 7.5) end
  local function dasher_after_you(round)
    add_dasher(round, 7, 8).angle = math.pi
  end
  local function calm(round) add_hunter(round, 8.5, 2.5) end
  equal(shoots(12, 8, 1, after_you), true, "a Hunter that comes for you")
  equal(shoots(12, 8, 1, dasher_after_you), true, "a Dasher that comes for you")
  equal(shoots(12, 8, 1, after_it), true, "a Hunter that comes for it")
  equal(shoots(12, 8, 0, after_you), false, "a Hunter without a Laser")
  equal(shoots(15, 8, 1, after_you), false, "a Hunter out of its range")
  equal(shoots(14, 3, 1, calm), false, "a Hunter that comes for nobody")
end

tests["the CPU says once what it builds, at its first purchase"] = function()
  for yours, says in pairs({ capture = "fast", speed = "big" }) do
    local round, cpu, said, bought = quiet_round(2), Cpu.new(), {}, false
    for i = 1, 12 do
      if i == 2 then buy(round, yours) end
      round:collect_shard(round.players[2], 1, 1)
      play_with_cpu(round, 2, {}, function()
        for _, event in ipairs(round.events) do
          bought = bought or event.name == "rank_up" and event.player == 2
        end
        if cpu.says then
          equal(bought, true, "has it bought something before it says " .. cpu.says)
          table.insert(said, cpu.says)
        end
      end, cpu)
    end
    equal(table.concat(said, " "), says, "what it says after you bought " .. yours)
  end
end

tests["with the CPU, the voice speaks only for you and the Run"] = function()
  local round = quiet_round(2)
  local function callout(event, detail, number)
    local voice = Voice.new()
    round.events = { { name = event, x = 1, y = 1, detail = detail, player = number } }
    Voice.hear(voice, round, 2)
    return voice.waiting
  end
  round.players[1].ranks.speed = 1
  equal(callout("rank_up", "speed", 1), "speed_up", "your purchase")
  equal(callout("lost_shield", nil, 1), "shield_down", "your loss")
  equal(callout("hurry"), "hurry", "the Run")
  for _, event in ipairs({ "rank_up", "grew", "shielded", "lost_shield", "lost_piece", "lost_ranks" }) do
    equal(callout(event, "speed", 2), nil, event .. " of the CPU")
  end
end

tests["what the CPU says doesn't hide the Ghost, nor where it slides"] = function()
  local side = 14 -- pixels of the Ghost
  local function is_clear(words, x, y)
    local ghost = { x = Canvas.px(x) - side / 2, y = Canvas.py(y) - side / 2, w = side, h = side }
    return words.at == nil or not util.rect_overlap(words.at, ghost)
  end
  -- The CPU's body is a Dot at (9, 5), and the Ghost comes past it on each side.
  for _, spot in ipairs({ { 8.5, 3.2 }, { 8.5, 5.8 }, { 10.2, 4.5 }, { 6.8, 4.5 } }) do
    local round = round_with_cpu_at(9, 5)
    local juice, x, y = Feedback.new(), spot[1], spot[2]
    add_ghost(round, x, y)
    CpuWords.update(juice, round, "lure", DT)
    equal(juice.words.at ~= nil, true, "it finds a place")
    equal(is_clear(juice.words, x, y), true, ("clear of the Ghost at %.1f,%.1f"):format(x, y))
    add_ghost(round, 1.5, y)
    round.ghosts[1]:slide_towards(16.5, y)
    CpuWords.update(juice, round, nil, DT)
    for way_x = 1.5, 16.5 do
      equal(is_clear(juice.words, way_x, y), true, ("clear of its slide at %.1f,%.1f"):format(way_x, y))
    end
  end
end

-- A round on Ground from (10, 3) to (15, 7), with you at (11, 5), the CPU's body at (x, y) and a Monster at (12, 5),
-- right next to you, that stays where it is.
local function round_with_monster_beside_you(x, y, add)
  local round, cpu_body = round_with_cpu_at(x, y)
  round.players[1]:place(11, 5)
  for ground_x = 10, 15 do
    for ground_y = 3, 7 do own(round, { { x = ground_x, y = ground_y } }) end
  end
  local monster = (add or add_hunter)(round, 11.5, 4.5)
  monster.update = function() end
  return round, cpu_body, monster
end

-- Who Crushes a Monster within some seconds, by number, and when.
local function crusher_of(round, seconds, changes, cpu)
  local crusher
  local time = play_with_cpu(round, seconds, changes, function()
    for _, event in ipairs(round.events) do
      if event.name == "crushed" then crusher = event.player end
    end
    return crusher ~= nil
  end, cpu)
  return crusher, time
end

tests["the CPU steps behind a Monster next to you, so that you can Crush it"] = function()
  for _, add in ipairs({ add_hunter, add_dasher_at }) do
    local round, cpu_body = round_with_monster_beside_you(14, 6, add)
    local cpu = Cpu.new()
    local time = play_with_cpu(round, 2, {}, function() return cell_of(cpu_body) == "13,5" end, cpu)
    equal(time <= 0.8, true, ("it is behind it soon, not after %.2f seconds"):format(time))
    play_with_cpu(round, 0.7, {}, function()
      equal(cell_of(cpu_body), "13,5", "it holds")
      equal(#round.monsters, 1, "it leaves the Crush to you")
    end, cpu)
    equal(crusher_of(round, 0.2, { move_x = 1 }, cpu), 1, "who Crushed it")
    equal(round.stats.hits, 0, "Hits")
  end
end

tests["the CPU gives up if you don't Crush the Monster within about a second, and goes back to its job"] = function()
  local round, cpu_body = round_with_monster_beside_you(14, 6)
  local cpu = Cpu.new()
  local time = play_with_cpu(round, 2, {}, function() return cell_of(cpu_body) == "13,5" end, cpu)
  equal(time < 2, true, "it is behind it")
  local held = play_with_cpu(round, 3, {}, function() return cell_of(cpu_body) ~= "13,5" end, cpu)
  equal(held > 0.8 and held < 1.5, true, ("it held for about a second, not %.2f"):format(held))
  equal(#round.monsters, 1, "the Monster is still there")
  play_with_cpu(round, 4, {}, function() return cpu_body.captured > 0 end, cpu)
  equal(cpu_body.captured > 0, true, "then it Captures")
  equal(#round.monsters, 1, "and the Monster is still there")
end

tests["the CPU steps into a Monster between the two of you on Ground"] = function()
  for _, add in ipairs({ add_hunter, add_dasher_at }) do
    local round = round_with_monster_beside_you(13, 5, add)
    local crusher, time = crusher_of(round, 2, {})
    equal(crusher, 2, "who Crushed it")
    equal(time >= 0.25 and time < 0.7, true, ("soon, but not before it saw it: after %.2f seconds"):format(time))
    equal(round.stats.hits, 0, "Hits")
  end
end

tests["the CPU gives up on a Monster next to you that moves off, and goes back to its job"] = function()
  local round, cpu_body, monster = round_with_monster_beside_you(14, 6)
  local cpu = Cpu.new()
  play_with_cpu(round, 0.8, {}, nil, cpu)
  equal(cell_of(cpu_body), "13,5", "behind it")
  monster.x, monster.y = 0.5, 9.5
  local time = play_with_cpu(round, 4, {}, function() return cpu_body.capturing end, cpu)
  equal(time < 1.5, true, ("it Captures again soon, not after %.2f seconds"):format(time))
end

tests["the CPU doesn't stand around while Monsters keep coming next to you"] = function()
  local round, cpu_body, monster = round_with_monster_beside_you(14, 6)
  local tried, trying = 0, false
  play_with_cpu(round, 20, {}, function()
    monster.x, monster.y = 11.5, 4.5
    if monster.dead then monster = add_hunter(round, 11.5, 4.5) monster.update = function() end end
    local is_behind = cell_of(cpu_body) == "13,5"
    if is_behind and not trying then tried = tried + 1 end
    trying = is_behind
  end)
  equal(tried > 0, true, "it tries")
  equal(cpu_body.captured >= 5, true, "and still Captures 5 Cells, not " .. cpu_body.captured)
end

tests["the CPU leaves neither a free Cell nor its way over Ground for a Crush"] = function()
  -- Does it hold behind the Monster next to you, without this Ground?
  local function goes_behind(x, y, missing)
    local round, cpu_body = round_with_monster_beside_you(x, y)
    for _, cell in ipairs(missing) do round.board.owned[round.board:index(cell.x, cell.y)] = nil end
    local held = 0
    play_with_cpu(round, 1.2, {}, function()
      if cell_of(cpu_body) == "13,5" and not cpu_body.capturing and not cpu_body:is_moving() then held = held + DT end
    end)
    return held > 0.3
  end
  equal(goes_behind(14, 6, {}), true, "all of it is Ground")
  equal(goes_behind(14, 6, { { x = 14, y = 6 } }), false, "it is off Ground")
  equal(goes_behind(14, 6, { { x = 13, y = 5 } }), false, "the Cell behind the Monster is free")
  equal(goes_behind(14, 6, { { x = 12, y = 5 } }), false, "the Monster isn't on Ground")
  equal(goes_behind(15, 6, {}), false, "it is three steps away")
end

tests["the CPU takes no Shard that it leaves to you for a Crush"] = function()
  -- Who has taken the Shard on the floor at (shard_x, 5) after a while, with the CPU's body at (x, y)?
  local function taker(x, y, shard_x, lit)
    local round, cpu_body = round_with_monster_beside_you(x, y)
    for _ = 1, lit do cpu_body.bar:advance() end
    show_shard(round, shard_x, 5, true)
    local who
    play_with_cpu(round, 3, {}, function() who = who or shard_taker(round, shard_x, 5) end)
    return who
  end
  equal(taker(14, 6, 13, 0), nil, "where it would stand behind the Monster, no closer to it than to you")
  equal(taker(15, 5, 14, 2), nil, "on its way there, and past the Slot it wants")
  equal(taker(15, 5, 14, 0), 2, "one it can use, closer to it than to you")
  equal(taker(13, 5, 12, 0), nil, "under the Monster between you")
end

tests["the CPU ends a Capture that is nearly done before it helps with a Crush"] = function()
  local round, cpu_body = round_with_monster_beside_you(14, 6)
  round.monsters = {}
  round.board.owned[round.board:index(14, 6)] = nil
  local cpu = Cpu.new()
  play_with_cpu(round, 5, {}, function() return round.board:capture_progress(14, 6) > 0.8 end, cpu)
  add_dasher_at(round, 11.5, 4.5).update = function() end
  play_with_cpu(round, 0.5, {}, function() return round.board:owns(14, 6) or cell_of(cpu_body) ~= "14,6" end, cpu)
  equal(round.board:owns(14, 6), true, "the Cell is Captured")
  local time = play_with_cpu(round, 2, {}, function() return cell_of(cpu_body) == "13,5" end, cpu)
  equal(time < 2, true, "then it steps behind the Monster")
end

tests["the CPU helps with a Crush in any Form"] = function()
  for size = 2, 5 do
    -- A Square at (14, 6) would be behind the Monster to begin with, and step in itself.
    local round, cpu_body = round_with_monster_beside_you(14, size == Forms.SQUARE and 7 or 6)
    own(round, { { x = 13, y = 8 }, { x = 14, y = 8 }, { x = 15, y = 8 } })
    cpu_body.size = size
    local cpu = Cpu.new()
    local time = play_with_cpu(round, 3, {}, function() return cpu_body:covers(13, 5) end, cpu)
    equal(time < 3, true, "it is behind it, as Form " .. size)
    play_with_cpu(round, 0.3, {}, nil, cpu)
    equal(crusher_of(round, 0.2, { move_x = 1 }, cpu), 1, "who Crushed it beside Form " .. size)
  end
end

tests["a Carrier's shell tells the Hunter whose shot it was, and its Shard goes to whoever picks it up"] = function()
  local round = quiet_round(2)
  local first, second = round.players[1], round.players[2]
  first:place(10, 1)
  second:place(5, 5)
  second.ranks.laser = 1
  local hunter = as_carrier(add_hunter(round, 9.5, 4.5))
  hunter.pulled = true
  local shooter
  for _ = 1, 1 / DT do
    round:update(DT, intent(), intent({ aim_x = 1 }))
    for _, event in ipairs(round.events) do
      if event.name == "shell_struck" then shooter = shooter or event.player end
    end
  end
  equal(shooter, 2, "whose shot struck the shell")
  equal(util.round(hunter.target_x) .. "," .. hunter.target_y, "5,4.5", "where it looks for them")
  round:kill(hunter, second)
  local drop = round.drops[1]
  second:place(18, 10)
  first:place(drop.x, drop.y)
  round:update(DT, intent(), intent())
  equal(first.bar.lit .. "," .. second.bar.lit, "1,0", "Shards")
end

tests["for two, a lost Life takes Ranks only from whoever lost it, and the last card names them"] = function()
  local round = quiet_round(2)
  for _, player in ipairs(round.players) do player.ranks = { speed = 2, capture = 1, laser = 0 } end
  round.players[2]:place(10, 5)
  add_hunter(round, 9.5, 4.5)
  round:update(DT, intent(), intent())
  equal(round.lives, Tuning.lives[2] - 1, "Lives")
  equal(ranks_of(round.players[1]) .. "," .. ranks_of(round.players[2]), "210,100", "Ranks")
  equal(round.taken_from, 2, "who lost it")
  equal(Feedback.cause_of(round, "the CPU"), "A hunter got the CPU", "beside the CPU")
  equal(Feedback.cause_of(round, "player 2"), "A hunter got player 2", "for two people")
  equal(Feedback.cause_of(round), "A hunter got you", "to yourself")
  round.taken_by = "fall"
  equal(Feedback.cause_of(round, "the CPU"), "The CPU fell with the floor", "at the start of the sentence")
end

-- No Run for two gets to the Boards of these yet.
tests["for two, an Exploder runs after whoever lit its fuse, and its Collapse hits all who are on it"] = function()
  for number = 1, 2 do
    local round = Round.new(EXPLODER_BOARD, 2)
    round.spawn_wait, round.collapse.wait = math.huge, math.huge
    round.players[1]:place(2, 3)
    round.players[2]:place(2, 8)
    local exploder = add_exploder(round, 5, number == 1 and 7 or 4) -- nearer to the other
    exploder:struck(round, round.players[number])
    for _ = 1, 2 / DT do
      round:update(DT, intent(), intent())
      if exploder.mood == "swelling" then break end
    end
    local player = round.players[number]
    equal(math.abs(exploder.x - player.x + 0.5) + math.abs(exploder.y - player.y + 0.5), 1, "how far from player " .. number)
  end
  local round = Round.new(EXPLODER_BOARD, 2)
  round.players[1]:place(3, 5)
  round.players[2]:place(5, 5)
  round:collapse_patch({ { x = 3, y = 5 }, { x = 5, y = 5 } }, Exploder.new(3.5, 4.5))
  equal(round.stats.hits, 2, "Hits")
end

tests["for two, the Rival Shoves whoever is on Blight, but nobody into their Partner, and its laser hits both"] = function()
  local function rival_round_for_two()
    local round = Round.new(World3[3], 2)
    round.spawn_wait, round.board.shards = math.huge, {}
    local rival = round.boss
    while rival.mood == "arriving" do round:update(DT, intent(), intent()) end
    put_rival(rival, 9, 5)
    return round, rival
  end
  local round, rival = rival_round_for_two()
  local first, second = round.players[1], round.players[2]
  blight_area(round, 12, 5, 15, 6)
  first:place(2, 5)
  second:place(12, 5)
  equal(rival:threatens(round, first), false, "player 1, on free floor")
  equal(rival:threatens(round, second), true, "player 2, on Blight")
  local pushed
  for _ = 1, 3 / DT do
    round:update(DT, intent(), intent())
    for _, event in ipairs(round.events) do
      if event.name == "shoved_you" then pushed = pushed or event.player end
    end
  end
  equal(pushed, 2, "who was Shoved")

  round, rival = rival_round_for_two()
  first, second = round.players[1], round.players[2]
  rival.update = function() end
  own(round, { { x = 11, y = 5 }, { x = 10, y = 5 } })
  put_rival(rival, 10, 5, 2)
  first:place(11, 5)
  second:place(9, 5)
  run(round, 0.3, { move_x = -1 })
  equal(first.x .. "," .. rival.x, "11,10", "with your Partner behind it nobody moves")
  second:place(9, 7)
  run(round, 0.3, { move_x = -1 })
  equal(rival.x < 10, true, "without them it gives way")

  round, rival = rival_round_for_two()
  first, second = round.players[1], round.players[2]
  put_rival(rival, 9, 5, 2)
  first:place(12, 5)
  second:place(14, 5)
  for _ = 1, 2 / DT do
    round:update(DT, intent(), intent())
    if round.stats.hits > 0 then break end
  end
  equal(round.stats.hits, 2, "Hits by one shot")
end

-- A quiet round for two against the Stomper, whose shadow has just shown with its top left cell on (x, y).
-- You are in your corner, and the CPU has its body at (cpu_x, cpu_y) in that Form.
local function shadow_round(x, y, cpu_x, cpu_y, size)
  local round = Round.new(Boards[3], 2)
  round.spawn_wait = math.huge
  round.board.armor = 0 -- open
  local boss, cpu_body = round.boss, round.players[2]
  while boss.mood ~= "aloft" do round:update(DT, intent(), intent()) end
  boss.x, boss.y, boss.from_x, boss.from_y = x, y, x, y
  cpu_body:place(cpu_x, cpu_y)
  cpu_body.size = size or Forms.DOT
  return round, cpu_body
end

local AFTER_WAVE = Tuning.stomper_shadow[1] + 2.2 -- seconds from the first shadow until its Shockwave is over

-- All is Ground but these cells, which have cracked.
local function own_all_but(round, cracked)
  own(round, all_cells())
  round.board:erase(cracked)
  round.board:crack(cracked)
end

tests["the CPU is clear of a shadow and its red paths when the Stomp comes, also on Ground and in any Form"] = function()
  local spots = { { 9, 5 }, { 10, 6 }, { 8, 9 }, { 10, 2 }, { 4, 5 }, { 15, 6 } } -- below the shadow, and in each path
  for size = Forms.DOT, Forms.SQUARE do
    for i, spot in ipairs(spots) do
      local is_ground = (size + i) % 2 == 0
      local round = shadow_round(8, 4, spot[1], spot[2], size)
      if is_ground then own_all_but(round, { { x = 9, y = 5 } }) end
      play_with_cpu(round, AFTER_WAVE)
      equal(round.boss.toughness, 3, "toughness")
      equal(round.stats.hits, 0, ("Hits as a %s from spot %d, %s"):format(Forms.name(size), i, is_ground and "Ground" or "free"))
    end
  end
end

tests["after the last blow the CPU goes straight into the crater, with no Stomp to keep clear of any more"] = function()
  local round, cpu_body = shadow_round(8, 4, 15, 9)
  local boss, cpu = round.boss, Cpu.new()
  own_all_but(round, {})
  boss.toughness = 1
  play_with_cpu(round, AFTER_WAVE, {}, function() return round.calm end, cpu)
  equal(round.calm, true, "the last blow")
  local time = play_with_cpu(round, 6, {}, function()
    return boss:covers(cpu_body.x, cpu_body.y) and cpu_body.capturing
  end, cpu)
  equal(time < 4, true, ("it Captures there within 4 seconds, not %.1f"):format(time))
  equal(round.stats.hits, 0, "Hits")
end

tests["the CPU stays on its Ground in a red path only if the shadow will be filled in time"] = function()
  -- One Cell is missing under the shadow, where you stand, and there is nothing else to Capture.
  local function play(your_capture, limit)
    local round, cpu_body = shadow_round(8, 4, 15, 5)
    own_all_but(round, {})
    round.board:erase({ { x = 8, y = 4 } })
    round.players[1]:place(8, 4)
    round.boss.wait = limit
    local has_left = false
    play_with_cpu(round, limit, { capture = your_capture }, function()
      has_left = has_left or cpu_body.y < 4 or cpu_body.y > 7
    end)
    return has_left, round
  end
  local has_left, round = play(true, 3.3)
  equal(has_left, false, "it goes while you fill the last Cell")
  equal(round.stats.hits, 0, "Hits")
  has_left = play(false, 3.3)
  equal(has_left, true, "it goes while you only stand there")
end

tests["the CPU doesn't count on a Capture of yours that comes too late"] = function()
  local round, cpu_body = shadow_round(8, 4, 15, 5)
  own_all_but(round, {})
  round.board:erase({ { x = 8, y = 4 } })
  local you = round.players[1]
  you:place(8, 4)
  play_with_cpu(round, AFTER_WAVE, nil, function(time)
    you.invulnerable = 1
    if time > 1.9 then you.capturing = true end
  end)
  equal(round.boss.toughness, 3, "toughness")
  equal(round.stats.hits, 0, "Hits")
  equal(cpu_body.y < 4 or cpu_body.y > 7, true, "it is out of the path")
end

tests["the CPU leaves its Ground in a red path before the front of a Shockwave gets there"] = function()
  for _, spot in ipairs({ { 18, 5 }, { 1, 6 }, { 17, 7 } }) do -- the Stomp comes before it has seen anything
    local round, cpu_body = shadow_round(8, 4, spot[1], spot[2])
    own_all_but(round, { { x = 9, y = 5 } })
    round.boss.wait = 0.01
    play_with_cpu(round, 2)
    equal(round.stats.hits, 0, ("Hits at %d,%d"):format(spot[1], spot[2]))
    equal(cpu_body.y < 4 or cpu_body.y > 7 or cpu_body.x ~= spot[1], true, "it moved")
  end
end

tests["a roaming Stomper doesn't touch the CPU"] = function()
  for seed = 1, 4 do
    for _, size in ipairs({ Forms.DOT, 4, Forms.SQUARE }) do
      math.randomseed(seed)
      local round = shadow_round(8, 4, 15, 9, size)
      local boss, touched = round.boss, 0
      boss.toughness, boss.wait = 1, 0.01 -- it is as fast as it gets
      play_with_cpu(round, 12, {}, function()
        if boss.mood == "roaming" then boss.roam_left = 3 end
        for _, event in ipairs(round.events) do
          if event.name == "lost_life" then touched = touched + 1 end
        end
      end)
      equal(touched, 0, ("Lives lost with seed %d as a %s"):format(seed, Forms.name(size)))
      equal(round.players[2].captured >= 5, true, "it still Captures, " .. round.players[2].captured)
    end
  end
end

local function saw_event(round, name)
  for _, event in ipairs(round.events) do
    if event.name == name then return true end
  end
  return false
end

-- What the CPU does against a Stomper that leaps off at once and was told `heard` and that it goes to (x, y): one
-- entry for each update, and the update in which its shadow shows.
local function steps_against(heard, x, y)
  math.randomseed(5)
  local round = shadow_round(8, 4, 15, 9)
  local boss, cpu, steps, shown = round.boss, Cpu.new(), {}, nil
  boss.wait = 0.01
  for i = 1, 8 / DT do
    if boss.mood == "roaming" then boss.heard, boss.wait, boss.roam_left = heard, 1, math.min(boss.roam_left, 2) end
    if boss.mood == "leaping" then boss.target_x, boss.target_y = x, y end
    local wish = cpu:intent(DT, round)
    steps[i] = ("%s %s %s %s"):format(wish.move_x, wish.move_y, wish.turn, wish.capture)
    round:update(DT, intent(), wish)
    if saw_event(round, "loomed") then shown = i end
  end
  return steps, shown
end

tests["what the Stomper has heard and where it will come down changes nothing the CPU does until its shadow shows"] = function()
  local steps, shown = steps_against({ x = 2, y = 2 }, 1, 1)
  local changed = 0
  for _, place in ipairs({ { 15, 7 }, { 14, 6 }, { 8, 4 }, { 15, 1 } }) do
    local others, others_shown = steps_against({ x = place[1], y = place[2] }, place[1], place[2])
    equal(others_shown, shown, "update in which the shadow shows")
    local at = first_difference(steps, others)
    equal(at == math.huge or at >= shown + 0.25 / DT, true, "it does the same before it can know")
    if at < math.huge then changed = changed + 1 end
  end
  equal(changed >= 2, true, "and then goes another way, so many times: " .. changed)
end

tests["the CPU doesn't lure while the Stomper's shadow shows"] = function()
  local function lures(with_shadow)
    local round = shadow_round(14, 1, 14, 9)
    if not with_shadow then
      round.boss.mood, round.boss.wait = "arriving", math.huge
    end
    round.board.pressure = { { below = 1, hunter_speed = 0.7, interval = math.huge } }
    stand(round, 3, 8, 4)
    local changes, go_on = capture_a_row(round)
    local cpu, has_lured = Cpu.new(), false
    play_with_cpu(round, 0.5, changes, go_on, cpu)
    add_hunter(round, 8.6, 5.2)
    play_with_cpu(round, 2.3, changes, function()
      go_on()
      has_lured = has_lured or cpu.says == "lure"
    end, cpu)
    return has_lured
  end
  equal(lures(false), true, "it lures without a shadow")
  equal(lures(true), false, "it lures with one")
end

tests["the CPU doesn't step into the Stomper that has just come down on its Ground"] = function()
  for size = Forms.DOT, Forms.SQUARE do
    for _, x in ipairs({ 9, 10 }) do -- it is Safe there, until the Stomper pushes it out
      local round = shadow_round(8, 4, x, 5, size)
      own(round, round.boss:cells())
      round.boss.wait = 1
      play_with_cpu(round, 2.5)
      equal(round.boss.toughness, 2, "toughness")
      equal(round.stats.hits, 0, ("Hits as a %s from column %d"):format(Forms.name(size), x))
    end
  end
end

tests["the CPU buys no Piece that would stick out into the Stomper"] = function()
  for _, spot in ipairs({ { 7, 5 }, { 12, 5 }, { 9, 3 }, { 10, 8 } }) do
    local round, cpu_body = shadow_round(8, 4, spot[1], spot[2])
    local boss, cpu = round.boss, Cpu.new()
    round.board:erase(all_cells())
    round.board:crack(all_cells()) -- so that it has nowhere to go
    boss.mood, boss.wait, boss.roam_left = "roaming", math.huge, math.huge
    play_with_cpu(round, 0.5, {}, nil, cpu)
    buy(round, "capture")
    round.players[2].bar:advance()
    play_with_cpu(round, 1.5, {}, nil, cpu)
    equal(round.stats.hits .. "," .. cpu_body.size, "0,1", "Hits and size beside it")
    boss.mood = "arriving"
    play_with_cpu(round, 1.5, {}, nil, cpu)
    equal(cpu_body.size, 2, "size once it is gone")
  end
end

tests["Monsters in its way don't keep the CPU under a Stomp, whatever its Form and Shields are"] = function()
  for _, size in ipairs({ Forms.DOT, 3 }) do
    local round, cpu_body = shadow_round(8, 4, 10, 6, size)
    cpu_body.shields = 1
    for x = 6.5, 13, 2 do
      for _, y in ipairs({ 2, 8.5 }) do add_hunter(round, x, y).update = function() end end
    end
    local killer
    play_with_cpu(round, AFTER_WAVE, {}, function()
      for _, event in ipairs(round.events) do
        if event.name == "lost_life" then killer = killer or event.detail end
      end
    end)
    equal(killer, nil, "what of the Stomper took a Life")
  end
end

tests["with nothing to Capture, the CPU doesn't go to Ground that a Shockwave is about to cross"] = function()
  for left = 2, 14 do -- tenths of a second until the Stomp
    local round, cpu_body = shadow_round(14, 1, 18, 5)
    round.players[1]:place(1, 10) -- clear of it
    round.board:erase(all_cells())
    own(round, { { x = 16, y = 10 }, { x = 17, y = 10 }, { x = 18, y = 1 } })
    for _, cell in ipairs(all_cells()) do
      if not round.board:owns(cell.x, cell.y) then round.board:crack({ cell }) end
    end
    local cpu = Cpu.new()
    play_with_cpu(round, Tuning.stomper_shadow[1] - left / 10, {}, nil, cpu)
    cpu_body:place(18, 5)
    cpu_body.size, cpu_body.rotation = 2, 1 -- along the edge, clear of the path
    play_with_cpu(round, left / 10 + 2, {}, nil, cpu)
    equal(round.stats.hits, 0, ("Hits with %d tenths of a second left"):format(left))
  end
end

tests["the CPU doesn't make room for you by going where a Stomp is about to come"] = function()
  for left = 5, 12 do -- tenths of a second until the Stomp
    local round, cpu_body = shadow_round(8, 4, 12, 3)
    own_all_but(round, { { x = 8, y = 4 } })
    local cpu, you = Cpu.new(), round.players[1]
    play_with_cpu(round, Tuning.stomper_shadow[1] - left / 10, {}, nil, cpu)
    you:place(13, 3)
    cpu_body:place(12, 3)
    play_with_cpu(round, left / 10 + 2, { move_x = -1 }, function() you.invulnerable = 1 end, cpu)
    equal(round.stats.hits, 0, ("Hits with %d tenths of a second left"):format(left))
  end
end

tests["the CPU doesn't step into the Stomper as it gets a Piece"] = function()
  local grown = 0
  for delay = 6, 24 do -- updates until its bar lights up, and the Stomper hops closer
    local round, cpu_body = shadow_round(8, 4, 5, 5)
    local boss, cpu = round.boss, Cpu.new()
    boss.mood, boss.wait, boss.roam_left = "roaming", math.huge, math.huge
    round.board:erase(all_cells())
    round.board:crack(all_cells())
    play_with_cpu(round, 0.5, {}, nil, cpu)
    buy(round, "capture")
    play_with_cpu(round, 0.5, {}, nil, cpu)
    round.board:mend_all()
    for _, cell in ipairs(all_cells()) do
      if cell.x ~= 6 or cell.y ~= 5 then round.board:crack({ cell }) end
    end
    play_with_cpu(round, delay * DT, {}, nil, cpu)
    boss.x, boss.from_x = 7, 7
    if round:is_under_boss(cpu_body) then error("it was too late") end
    round.players[2].bar:advance()
    play_with_cpu(round, 2, {}, nil, cpu)
    if cpu_body.size == 2 then grown = grown + 1 end
    equal(round.stats.hits, 0, ("Hits after %d updates"):format(delay))
  end
  equal(grown >= 5, true, "it got its Piece, so many times: " .. grown)
end

tests["the CPU ends a Capture that fills the shadow just in time"] = function()
  local round, cpu_body = shadow_round(8, 4, 9, 5, Forms.SQUARE)
  local boss, cpu = round.boss, Cpu.new()
  boss.toughness = 1 -- a shadow shows for 2.5 seconds then, and a Square takes 2.4
  boss.mood, boss.wait = "arriving", math.huge
  own_all_but(round, cpu_body:cells())
  round.board:mend_all()
  play_with_cpu(round, 3, {}, function() return cpu_body.capturing end, cpu)
  play_with_cpu(round, 0.25, {}, nil, cpu)
  boss.mood, boss.wait = "aloft", Tuning.stomper_shadow[3]
  play_with_cpu(round, 2.7, {}, nil, cpu)
  equal(boss.toughness .. "," .. round.stats.hits, "0,0", "toughness and Hits")
end

-- A shadow on (8, 4) where all is Ground but these `missing` Cells, with the CPU at (cpu_x, cpu_y) and you at
-- (x, y). Both of you Capture with that Rank. You can't be hurt.
local function fill_round(missing, x, y, cpu_x, cpu_y, rank)
  local round, cpu_body = shadow_round(8, 4, cpu_x, cpu_y)
  own_all_but(round, missing)
  round.board:mend_all()
  for _, player in ipairs(round.players) do player.ranks.capture = rank or 2 end
  round.players[1]:place(x, y)
  round.players[1].invulnerable = math.huge
  return round, cpu_body
end

-- Holds the capture button, and goes one Cell down as soon as there is nothing more to Capture, `steps` times.
local function capture_down(round, steps)
  local you, changes = round.players[1], { capture = true }
  return changes, function()
    local is_done = steps > 0 and not you:is_moving() and not round.board:can_capture(you:cells())
    if is_done then steps = steps - 1 end
    changes.move_y = is_done and 1 or 0
  end
end

local TWO_SIDES = { { x = 8, y = 5 }, { x = 8, y = 6 }, { x = 11, y = 5 }, { x = 11, y = 6 } }

tests["while you Capture one half of a shadow the CPU takes the other, and the Stomper is hurt"] = function()
  for _, x in ipairs({ 8, 11 }) do
    local round, cpu_body = fill_round(TWO_SIDES, x, 5, 10, 3)
    local other = 19 - x
    local changes, go_on = capture_down(round, 1)
    play_with_cpu(round, AFTER_WAVE, changes, function()
      go_on()
      if round.boss.mood ~= "aloft" then changes.capture = false return end
      equal(cpu_body.capturing and cpu_body.x == x, false, "it Captures on your side")
    end)
    equal(round.boss.toughness, 2, "toughness with you in column " .. x)
    equal(cpu_body.captured >= 2, true, "it Captured column " .. other)
    equal(round.stats.hits, 0, "Hits")
  end
end

tests["under the shadow the CPU begins with the Cell farthest from you"] = function()
  local row = { { x = 8, y = 5 }, { x = 10, y = 5 }, { x = 11, y = 5 } }
  for _, case in ipairs({ { you = 8, cpu = 9, first = 11 }, { you = 11, cpu = 10, first = 8 } }) do
    local round, cpu_body = fill_round(row, case.you, 5, case.cpu, 7)
    local first
    play_with_cpu(round, 2, { capture = true }, function()
      if cpu_body.capturing then first = cpu_body.x end
      return first ~= nil
    end)
    equal(first, case.first, "column it begins with, with you in column " .. case.you)
  end
end

-- Is that body clear of the shadow on (8, 4) and of its red paths?
local function is_clear_of_paths(body)
  for _, cell in ipairs(body:cells()) do
    if cell.x >= 8 and cell.x <= 11 or cell.y >= 4 and cell.y <= 7 then return false end
  end
  return true
end

-- Plays until just before the Stomp. Returns whether the CPU Captured below the shadow, and whether it is clear of it.
local function fills_until_stomp(round, changes, watch, cpu)
  local cpu_body, has_filled = round.players[2], false
  play_with_cpu(round, round.boss.wait - 2 * DT, changes, function(time)
    has_filled = has_filled or cpu_body.capturing and round.boss:covers(cpu_body.x, cpu_body.y)
    if watch then watch(time) end
  end, cpu)
  return has_filled, is_clear_of_paths(cpu_body)
end

tests["the CPU is clear of a shadow that it can't fill alone when the Stomp comes, if you stay away or walk off"] = function()
  local round = fill_round(TWO_SIDES, 1, 1, 13, 3, 1)
  local has_filled, is_clear = fills_until_stomp(round)
  equal(has_filled, false, "it begins while you are far away")
  equal(is_clear, true, "it is clear with you far away")
  for left = 8, 20, 4 do -- tenths of a second until the Stomp when you go
    round = fill_round(TWO_SIDES, 8, 5, 10, 3)
    local changes, go_on = capture_down(round, 0)
    has_filled, is_clear = fills_until_stomp(round, changes, function(time)
      go_on()
      if time > Tuning.stomper_shadow[1] - left / 10 then changes.capture, changes.move_x = false, -1 end
    end)
    equal(has_filled, true, "it begins while you are there")
    equal(is_clear, true, ("it is clear if you go %d tenths before"):format(left))
    play_with_cpu(round, 2)
    equal(round.stats.hits, 0, "Hits")
  end
end

tests["with two Lives the CPU fills a shadow only if it can do it alone and still get away"] = function()
  local function fills(lives, missing, rank)
    local round = fill_round(missing, 8, 5, 13, 5, rank)
    round.lives = lives
    local changes, go_on = capture_down(round, 1)
    return (fills_until_stomp(round, changes, go_on))
  end
  equal(fills(3, TWO_SIDES, 2), true, "it counts on you with three")
  equal(fills(2, TWO_SIDES, 2), false, "it counts on you with two")
  local right = { { x = 11, y = 5 }, { x = 11, y = 6 } }
  equal(fills(2, right, 3), true, "it fills two Cells in 1.2 seconds alone")
  equal(fills(3, right, 2), true, "...and in 1.8 seconds with three Lives")
  equal(fills(2, right, 2), false, "...but not with two")
end

tests["with the Armor closed the CPU fills a shadow only from close by, and goes on with the Share otherwise"] = function()
  local function play(cpu_x)
    local round, cpu_body = fill_round({ { x = 11, y = 5 }, { x = 18, y = 1 }, { x = 17, y = 1 } }, 1, 1, cpu_x, 3)
    round.board.armor = 1
    local has_filled = fills_until_stomp(round)
    return has_filled, cpu_body.captured
  end
  equal(play(13), true, "it fills from close by")
  local has_filled, captured = play(18)
  equal(has_filled, false, "it fills from far away")
  equal(captured >= 2, true, "it Captures elsewhere, " .. captured)
end

tests["the CPU never tries to fill a shadow with a Cracked Cell in it"] = function()
  local round = fill_round({ { x = 11, y = 5 }, { x = 11, y = 6 } }, 1, 1, 13, 3)
  round.board:erase({ { x = 9, y = 4 } })
  round.board:crack({ { x = 9, y = 4 } })
  local has_filled, is_clear = fills_until_stomp(round)
  equal(has_filled, false, "it fills")
  equal(is_clear, true, "it is clear")
end

tests["the CPU fills with the Armor open only if you have Captured in the last 20 seconds"] = function()
  local function fills(idle, is_closed, captures)
    local missing = { { x = 11, y = 5 }, { x = 11, y = 6 } }
    local round, cpu_body = fill_round(missing, 1, 1, 13, 3)
    local boss, cpu = round.boss, Cpu.new()
    boss.mood, boss.wait = "arriving", math.huge
    round.board:erase({ { x = 1, y = 1 } })
    play_with_cpu(round, 1.5, { capture = true }, nil, cpu)
    for _ = 1, idle / 2 do play_with_cpu(round, 2, {}, nil, cpu) end
    round.board:erase(missing)
    cpu_body:place(13, 3)
    round.board.armor = is_closed and 1 or 0
    boss.mood, boss.wait = "aloft", Tuning.stomper_shadow[1]
    if captures then round.board:erase({ { x = 1, y = 1 } }) end
    return (fills_until_stomp(round, { capture = captures }, nil, cpu))
  end
  equal(fills(16), true, "after 16 seconds")
  equal(fills(22), false, "after 22 seconds")
  equal(fills(22, true), true, "after 22 seconds with the Armor closed")
  equal(fills(22, false, true), true, "once you Capture again")
end

tests["the CPU doesn't fill a shadow where a Hunter would get it first"] = function()
  for _, has_hunter in ipairs({ false, true }) do
    local round = fill_round({ { x = 11, y = 5 }, { x = 11, y = 6 } }, 1, 1, 13, 3)
    if has_hunter then add_hunter(round, 9.5, 5.5).update = function() end end
    equal(fills_until_stomp(round), not has_hunter, "it fills")
  end
end

-- How often the CPU shoots and Stuns in the next 2 seconds, with the Stomper on the floor beside it, that waits there.
-- Both have that laser Rank. `change(round)`, if given, comes once the CPU has seen the Board.
local function stuns(yours, its, change, changes)
  local round, cpu = shadow_round(8, 4, 17, 5), Cpu.new()
  local you, cpu_body = round.players[1], round.players[2]
  you.ranks.laser, cpu_body.ranks.laser = yours, its
  round.boss.mood, round.boss.wait, round.boss.roam_left = "landing", math.huge, 3
  if change then change(round, cpu) end
  local shots, stunned = 0, 0
  play_with_cpu(round, 2, changes, function()
    you.invulnerable = 1
    shots, stunned = shots + count_events(round, "fired"), stunned + count_events(round, "stunned")
  end, cpu)
  return shots, stunned
end

tests["the CPU Stuns the Stomper with one shot, unless your laser is better"] = function()
  for _, ranks in ipairs({ { 0, 1 }, { 1, 1 }, { 2, 3 }, { 3, 3 }, { 2, 1 }, { 3, 2 } }) do
    local yours, its = ranks[1], ranks[2]
    local shots, stunned = stuns(yours, its)
    local wanted = yours <= its and 1 or 0
    equal(shots .. "," .. stunned, wanted .. "," .. wanted, ("shots and Stuns at Ranks %d and %d"):format(yours, its))
  end
end

tests["the CPU doesn't shoot at a Stomper that is in the air or has been Stunned"] = function()
  local cases = {
    leaping = function(round) round.boss.mood = "leaping" end,
    ["a shadow"] = function(round) round.boss.mood = "aloft" end,
    Stunned = function(round) round.boss.was_stunned = true end,
  }
  for name, change in pairs(cases) do
    equal(stuns(0, 1, change), 0, "shots at one that is " .. name)
  end
end

tests["the CPU shoots what is after you before the Stomper, and doesn't Stun while that is out of its reach"] = function()
  local round, cpu, hunter = shadow_round(8, 4, 14, 5), Cpu.new(), nil
  local you, cpu_body, boss = round.players[1], round.players[2], round.boss
  cpu_body.ranks.laser = 1
  boss.mood, boss.wait, boss.roam_left = "landing", math.huge, 3
  own(round, all_cells())
  round.board:erase({ { x = 1, y = 1 }, { x = 14, y = 5 }, { x = 14, y = 6 } }) -- so it stays beside the Stomper
  round.board.armor = 1 -- else it would leave that gap to you
  hunter = add_hunter(round, 2.5, 2.5)
  hunter.mood, hunter.prey, hunter.toughness = "angry", you, 1 -- one shot destroys it
  hunter.update = function() end
  play_with_cpu(round, 1, {}, function()
    you.invulnerable = 1
    equal(count_events(round, "fired"), 0, "shots with a Hunter after you far away")
  end, cpu)
  cpu_body:place(14, 5)
  hunter.x, hunter.y = 13.5, 1.5 -- above it
  local first
  play_with_cpu(round, 2, {}, function()
    you.invulnerable, cpu_body.invulnerable = 1, 1
    for _, name in ipairs({ "stunned", "killed" }) do
      if count_events(round, name) > 0 then first = first or name end
    end
    return boss.was_stunned
  end, cpu)
  equal(first, "killed", "what comes first")
  equal(boss.was_stunned, true, "it Stuns after that")
end

tests["with the Armor open the CPU Stuns only if you have Captured in the last 20 seconds"] = function()
  local function after(idle, armor)
    return (stuns(0, 1, function(round, cpu)
      local cpu_body = round.players[2]
      round.boss.was_stunned = true
      cpu_body.ranks.laser = 0
      play_with_cpu(round, idle, {}, nil, cpu)
      cpu_body:place(14, 5)
      cpu_body.ranks.laser = 1
      round.board.armor, round.boss.was_stunned = armor, false
      -- It lands once more, so that it can have just been seen to.
      round.boss.mood = "aloft"
      play_with_cpu(round, 0.3, {}, nil, cpu)
      round.boss.mood = "landing"
    end))
  end
  equal(after(17, 0), 1, "shots after 17 seconds")
  equal(after(21, 0), 0, "shots after 21 seconds")
  equal(after(21, 1), 1, "shots after 21 seconds with the Armor closed")
end

do -- the helpers of these tests are only for here, as Lua allows no more than 200 local names in the file itself

-- All is Ground but these `missing` Cells, and the Stomper roams in the bottom left corner. The CPU is at (cpu_x, cpu_y)
-- and you are in your corner. Nothing can hurt you.
local function gap_round(missing, cpu_x, cpu_y)
  local round, cpu_body = fill_round(missing, 1, 1, cpu_x, cpu_y)
  local boss = round.boss
  boss.x, boss.y, boss.from_x, boss.from_y = 1, 7, 1, 7
  boss.mood, boss.wait, boss.roam_left = "roaming", 0, Tuning.stomper_roam
  return round, cpu_body
end

-- The Cells from (left, top) to (right, bottom), added to `cells`.
local function area_with(cells, left, top, right, bottom)
  local all = { table.unpack(cells) }
  for y = top, bottom do
    for x = left, right do table.insert(all, { x = x, y = y }) end
  end
  return all
end

-- What keeps you Capturing in your corner for ever, as `changes` and a `watch`.
local function capture_for_ever(round)
  return { capture = true }, function()
    if round.board:owns(1, 1) then round.board:erase({ { x = 1, y = 1 } }) end
  end
end

tests["the CPU leaves a gap alone and Captures elsewhere with the Armor open, and Captures it with that closed"] = function()
  local gap = { { x = 12, y = 5 }, { x = 13, y = 5 } }
  local function play(armor, missing)
    local round, cpu_body = gap_round(missing, 12, 3)
    round.board.armor = armor
    round.boss.roam_left = math.huge
    local changes, watch = capture_for_ever(round)
    play_with_cpu(round, 6, changes, watch)
    local filled = 0
    for _, cell in ipairs(gap) do filled = filled + (round.board:owns(cell.x, cell.y) and 1 or 0) end
    return filled, cpu_body.captured
  end
  local beside = area_with(gap, 16, 1, 18, 10)
  local filled, captured = play(0, beside)
  equal(filled, 0, "Cells of the gap it took with the Armor open")
  equal(captured >= 2, true, "it Captured elsewhere, " .. captured)
  equal(play(1, beside), 2, "Cells of the gap it took with the Armor closed")

  gap = { { x = 12, y = 5 } }
  local round = gap_round(gap, 12, 3)
  round.boss.roam_left = math.huge
  local cracked = { { x = 11, y = 5 }, { x = 13, y = 5 } }
  round.board:erase(cracked)
  round.board:crack(cracked)
  local changes, watch = capture_for_ever(round)
  play_with_cpu(round, 4, changes, watch)
  equal(round.board:owns(12, 5), true, "it Captures between Cracked Cells, where nobody can fill a shadow")
end

-- A strip that is a gap for the Stomper wherever one of its areas lies on it, and free Cells on the other side.
local STRIP = area_with({}, 11, 5, 16, 5)
local STRIP_AND_FAR = area_with(STRIP, 1, 7, 5, 10)

-- The CPU beside that strip, with the Stomper on the floor near it. You do nothing.
local function call_round(missing)
  local round, cpu_body = gap_round(missing or STRIP_AND_FAR, 14, 3)
  local boss = round.boss
  boss.x, boss.y, boss.from_x, boss.from_y = 9, 7, 9, 7
  return round, cpu_body
end

-- For how long the CPU Captures on the strip in so many `seconds`, and when it last did.
local function time_on_strip(round, seconds, changes, watch, cpu)
  local cpu_body, total, last = round.players[2], 0, 0
  play_with_cpu(round, seconds, changes, function(time)
    if cpu_body.capturing and cpu_body.y == 5 and cpu_body.x >= 11 then total, last = total + DT, time end
    if watch then watch(time) end
  end, cpu)
  return total, last
end

tests["the CPU calls the Stomper to a gap by Capturing beside it, unless you Capture elsewhere"] = function()
  for seed = 1, 6 do
    math.randomseed(seed)
    local round = call_round()
    local boss = round.boss
    play_with_cpu(round, 6, {}, function() return boss.mood == "aloft" end)
    local left = 0
    for _, cell in ipairs(boss:cells()) do left = left + (round.board:owns(cell.x, cell.y) and 0 or 1) end
    equal(boss.x >= 8 and boss.y >= 2 and boss.y <= 5, true, "it comes to the strip, not to " .. boss.x .. "," .. boss.y)
    equal(left >= 1 and left <= 4, true, "the gap is still open, with Cells missing: " .. left)
    equal(round.stats.hits, 0, "Hits")
  end
  local round = call_round()
  local changes, watch = capture_for_ever(round)
  equal(time_on_strip(round, 3, changes, watch), 0, "seconds it calls while you Capture")
end

tests["the CPU doesn't call the Stomper by closing a gap that has Ground all around"] = function()
  local round = call_round(area_with({ { x = 13, y = 5 }, { x = 14, y = 5 } }, 1, 7, 5, 10))
  equal(time_on_strip(round, 3), 0, "seconds it Captures in the gap")
end

tests["the CPU calls the Stomper only while that is on the floor, for 4 seconds, and then not for 8"] = function()
  local round = call_round()
  round.boss.mood, round.boss.wait = "leaping", math.huge
  equal(time_on_strip(round, 3), 0, "seconds it calls with the Stomper in the air")

  round = call_round()
  round.boss.mood, round.boss.wait, round.boss.was_stunned = "stunned", math.huge, true
  local cpu = Cpu.new()
  local function mend() -- there is always something to Capture
    for _, cell in ipairs(STRIP) do
      if round.board:owns(cell.x, cell.y) and not round.players[2]:covers(cell.x, cell.y) then
        round.board:erase({ cell })
      end
    end
  end
  local total, last = time_on_strip(round, 11.5, {}, mend, cpu)
  equal(total > 2, true, "it calls, for seconds: " .. total)
  equal(last < 4 + 1.2, true, "it ends its last Capture of those, after seconds: " .. last)
  round.players[2]:place(14, 3)
  equal(time_on_strip(round, 3, {}, mend, cpu) > 0, true, "it calls again after 12 seconds")
end

tests["the CPU doesn't stand on Cracked Cells to call the Stomper, where it can Capture nothing"] = function()
  local round, cpu_body = call_round()
  local cracked = area_with({}, 11, 2, 16, 2)
  round.board:erase(cracked)
  round.board:crack(cracked)
  cpu_body.size = Forms.DOT + 1
  local waits = 0
  local total = time_on_strip(round, 3, {}, function()
    local is_idle = not cpu_body:is_moving() and not cpu_body.capturing and not cpu_body:is_safe(round.board)
    waits = waits + (is_idle and DT or 0)
  end)
  equal(total > 0.5, true, "it calls, for seconds: " .. total)
  equal(waits < 0.3, true, "it stands in the open, for seconds: " .. waits)
end

tests["the CPU calls the Stomper only if you have Captured in the last 20 seconds"] = function()
  local function calls_after(idle)
    local round, cpu_body = call_round()
    local boss, cpu = round.boss, Cpu.new()
    boss.mood, boss.wait = "leaping", math.huge
    for _ = 1, idle / 2 do play_with_cpu(round, 2, {}, nil, cpu) end
    cpu_body:place(14, 3)
    boss.mood, boss.wait, boss.was_stunned = "stunned", math.huge, true
    return time_on_strip(round, 3, {}, nil, cpu) > 0
  end
  equal(calls_after(2), true, "after 2 seconds")
  equal(calls_after(22), false, "after 22 seconds")
end

tests["the CPU doesn't Stun the Stomper while it calls it, only once you Capture again"] = function()
  local function shots(is_capturing)
    local round = call_round()
    round.players[2].ranks.laser = 1
    round.boss.mood, round.boss.wait, round.boss.roam_left = "landing", math.huge, 3
    local changes, watch, count = {}, nil, 0
    if is_capturing then changes, watch = capture_for_ever(round) end
    play_with_cpu(round, 3, changes, function()
      if watch then watch() end
      count = count + count_events(round, "fired")
    end)
    return count
  end
  equal(shots(false), 0, "shots while it calls")
  equal(shots(true), 1, "shots while you Capture")
end

end

-- What the CPU says while `play(watch, cpu)` goes on: the list of it, and when it said the last of each.
local function words_of(play)
  local cpu, said, at = Cpu.new(), {}, {}
  play(function(time)
    if not cpu.says then return end
    table.insert(said, cpu.says)
    at[cpu.says] = time
  end, cpu)
  return table.concat(said, " "), at
end

tests["as the Board of the Stomper starts the CPU says once to open its Armor, and nothing on other Boards"] = function()
  for place, expected in pairs({ [1] = "", [3] = "armor" }) do
    local round = Round.new(Boards[place], 2)
    round.spawn_wait = math.huge
    local said, at = words_of(function(watch, cpu) play_with_cpu(round, 13, {}, watch, cpu) end)
    equal(said, expected, "what it says on Board " .. place)
    if place == 3 then equal(at.armor < 1, true, "it says so at once") end
  end
end

tests["the CPU says to fill the shadow when it goes there with the Armor open, and no sooner than 10 seconds after"] = function()
  local function says(armor, cpu_x, said_before)
    local round = fill_round({ { x = 11, y = 5 }, { x = 11, y = 6 } }, 1, 1, cpu_x, 3, 3)
    round.board.armor = armor
    return (words_of(function(watch, cpu)
      if said_before then
        round.boss.mood, round.boss.wait = "arriving", math.huge
        round.board:claim(11, 5)
        round.board:claim(11, 6)
        round.board.armor = 2 -- it stays closed
        play_with_cpu(round, said_before, {}, watch, cpu)
        round.board:erase({ { x = 11, y = 5 }, { x = 11, y = 6 } })
        round.players[2]:place(cpu_x, 3)
        round.board.armor, round.boss.mood, round.boss.wait = armor, "aloft", Tuning.stomper_shadow[1]
      end
      play_with_cpu(round, 2, {}, watch, cpu)
    end))
  end
  equal(says(0, 13), "fill", "with the Armor open")
  equal(says(1, 13), "armor", "with the Armor closed, as the Board starts")
  equal(says(0, 13, 6), "armor", "6 seconds after it said something")
  equal(says(0, 13, 11), "armor fill", "11 seconds after it said something")
end

tests["the CPU tells you to get out when it gives up while you are in the shadow, also right after other words"] = function()
  -- You Capture for a while and then stand there, or go off to the left.
  local function says(holds, leaves)
    local round = fill_round(TWO_SIDES, 8, 5, 10, 3)
    local changes, go_on = capture_down(round, 0)
    return words_of(function(watch, cpu)
      fills_until_stomp(round, changes, function(time)
        go_on()
        if time > holds then changes.capture, changes.move_x = false, leaves and -1 or 0 end
        watch(time)
      end, cpu)
    end)
  end
  local said, at = says(0.7)
  equal(said, "fill get_out", "when you stop in the shadow")
  equal(at.get_out < Tuning.stomper_shadow[1] - 1, true, ("there is a second left at %.1f"):format(at.get_out))
  equal(says(0.7, true), "fill", "when you walk off")
end

tests["the CPU doesn't tell you to get out while you can still fill the shadow yourself"] = function()
  local round = fill_round({ { x = 8, y = 5 }, { x = 9, y = 5 }, { x = 11, y = 5 } }, 8, 5, 12, 3, 3)
  local changes, you, hunter = { capture = true }, round.players[1], nil
  local said = words_of(function(watch, cpu)
    fills_until_stomp(round, changes, function(time)
      if time > 0.3 and not hunter then -- it keeps the CPU away, and you take all three
        hunter = add_hunter(round, 11.5, 4.5)
        hunter.update = function() end
      end
      local goes_on = not round.board:can_capture(you:cells()) and you.x < 11
      changes.move_x, changes.capture = goes_on and 1 or 0, not goes_on
      watch(time)
    end, cpu)
  end)
  equal(round.board:owns_all(round.boss:cells()), true, "you fill it")
  equal(said, "fill", "what it says")
end

tests["the CPU doesn't tell you to get out if it gives up for a moment only"] = function()
  for _, moment in ipairs({ 0.3, 1.2 }) do
    local round = fill_round(TWO_SIDES, 8, 5, 10, 3, 3)
    local changes, go_on = capture_down(round, 1)
    local said = words_of(function(watch, cpu)
      fills_until_stomp(round, changes, function(time)
        go_on()
        if time > 0.3 and time < 0.4 and #round.monsters == 0 then
          add_hunter(round, 11.5, 4.5).update = function() end
        elseif time > 0.3 + moment then
          round.monsters = {}
        end
        watch(time)
      end, cpu)
    end)
    equal(said:find("get_out") ~= nil, moment > 1, ("does it say so after %.1f seconds"):format(moment))
  end
end

tests["what the CPU says hides no shadow, no red path, no Shockwave and no body, and there is always a place for it"] = function()
  local cell_size = Canvas.CELL
  local function is_hidden(words, x, y)
    return util.rect_overlap(words.at, { x = Canvas.px(x - 1), y = Canvas.py(y - 1), w = cell_size, h = cell_size })
  end
  for i, corner in ipairs({ { 8, 4 }, { 1, 1 }, { 15, 7 }, { 7, 7 }, { 4, 1 } }) do
    local left, top = corner[1], corner[2]
    for _, spot in ipairs({ { 1, 1 }, { 2, 2 }, { 4, 3 }, { 1, 9 }, { 9, 2 } }) do -- measured from the shadow
      local x, y = (left + spot[1] - 2) % 17 + 1, (top + spot[2] - 2) % 9 + 1
      local round, cpu_body = shadow_round(left, top, x, y, i % 4 + 1)
      round.players[1]:place((x + 2) % 18 + 1, y)
      local juice, at = Feedback.new(), ("the shadow on %d,%d and the CPU on %d,%d"):format(left, top, x, y)
      local function look(what)
        CpuWords.update(juice, round, "fill", DT)
        equal(juice.words.at ~= nil, true, what .. ": is there a place, with " .. at)
        for _, cell in ipairs(all_cells()) do
          local is_path = cell.x >= left and cell.x < left + 4 or cell.y >= top and cell.y < top + 4
          if what == "Shockwave" then is_path = is_path and not round.boss:covers(cell.x, cell.y) end
          if is_path or cpu_body:covers(cell.x, cell.y) or round.players[1]:covers(cell.x, cell.y) then
            equal(is_hidden(juice.words, cell.x, cell.y), false, ("%s: is %d,%d hidden, with %s"):format(what, cell.x, cell.y, at))
          end
        end
      end
      look("shadow")
      round.boss:stomp(round)
      round.boss.mood = "landing"
      look("Shockwave")
    end
  end
end


-- `nekomata check` stops any callback that takes 10 seconds, and runs only a few dozen frames.
-- So each frame starts new tests for this long, and even a slow last one stays below that.
local FRAME_TIME = 2 -- seconds

function _init()
  collectgarbage("incremental", 400) -- it may use more memory than a game, and is quicker for it
  local names = {}
  for name in pairs(tests) do table.insert(names, name) end
  table.sort(names)
  State = { names = names, passed = 0 }
end

function _update()
  local started = os.clock()
  while os.clock() - started < FRAME_TIME do
    local name = State.names[State.passed + 1]
    if not name then
      print(("TESTS OK: %d passed"):format(State.passed))
      neko.quit()
      return
    end
    math.randomseed(1)
    local ok, message = pcall(tests[name])
    if not ok then error("FAILED " .. name .. "\n" .. tostring(message)) end
    State.passed = State.passed + 1
  end
end
