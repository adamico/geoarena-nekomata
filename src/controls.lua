-- Turns the player's input into an intent: what they want this frame, with no
-- trace of which device asked. The rules only ever see intents, so tests can
-- play the game by making their own.

local Controls = {}

function Controls.idle()
  return { move_x = 0, move_y = 0, tap_x = 0, tap_y = 0, aim_x = 0, aim_y = 0, capture = false, turn = 0, buy = false }
end

-- The keys this game plays best with, where the engine's own are awkward, and
-- the engine's own beside them. Nekomata has no setting for a game's default
-- keys (nekomata-engine/nekomata#514): once it has, all of this can go.
local OUR_KEYS = {
  [input.BTN1] = { engine = "J", ours = "K" },
  [input.BTN2] = { engine = "K", ours = "L" },
  [input.BTN3] = { engine = "L", ours = "I" },
  [input.BTN4] = { engine = ";", ours = "J" },
  [input.L2] = { engine = "7", ours = "Space" },
  [input.R2] = { engine = "9", ours = "E" },
}
local KEY_CODES = {
  [";"] = input.KEY_SEMICOLON, ["7"] = input.KEY_7, ["9"] = input.KEY_9, E = input.KEY_E, I = input.KEY_I,
  J = input.KEY_J, K = input.KEY_K, L = input.KEY_L, Space = input.KEY_SPACE,
}

-- On a gamepad the right trigger captures and the left one buys.
local ON_PAD = { [input.L2] = input.R2, [input.R2] = input.L2 }

local ACTIONS = {
  input.LEFT, input.RIGHT, input.UP, input.DOWN, input.BTN1, input.BTN2, input.BTN3, input.BTN4,
  input.L1, input.L2, input.R1, input.R2, input.SELECT,
}

local function on_pad()
  return input.last_source() == input.SOURCE_GAMEPAD
end

local bound = {} -- the engine's key for each action, as last seen: a gamepad hides them

local function see_bindings()
  if on_pad() then return end
  for _, action in ipairs(ACTIONS) do bound[action] = input.mapping_for(action) end
end

local function engine_key(action)
  return bound[action] or OUR_KEYS[action] and OUR_KEYS[action].engine
end

-- Our key for that action, unless the player chose another one in the pause
-- menu, or chose ours for something else.
local function our_key(action)
  local keys = OUR_KEYS[action]
  if not keys or engine_key(action) ~= keys.engine then return nil end
  for _, other in ipairs(ACTIONS) do
    local default = OUR_KEYS[other] and OUR_KEYS[other].engine
    if engine_key(other) == keys.ours and default ~= keys.ours then return nil end
  end
  return keys.ours
end

-- Reads an action with `read`, one of the engine's, and `read_key`, its twin for keys.
local function check(action, read, read_key)
  local ours = our_key(action)
  if ours and read_key(KEY_CODES[ours]) then return true end
  local source = on_pad() and ON_PAD[action] or action
  -- Where our key stands in, the engine's own means nothing, or something else.
  if our_key(source) and read_key(KEY_CODES[OUR_KEYS[source].engine]) then return false end
  return read(source)
end

local function held(action)
  return check(action, input.held, input.key_held)
end

local function pressed(action)
  return check(action, input.pressed, input.key_pressed)
end

-- For menus: did that action just go down?
function Controls.pressed(action)
  see_bindings()
  return pressed(action)
end

-- The name of the control on the device in use, for prompts.
function Controls.label(action)
  see_bindings()
  if on_pad() then return input.mapping_for(ON_PAD[action] or action) or "?" end
  return our_key(action) or input.mapping_for(action) or "?"
end

-- What a gamepad calls these, as long as nobody has touched one.
local PAD_NAMES = {
  [input.L2] = "Right trigger", [input.R2] = "Left trigger", [input.L1] = "Left bumper", [input.R1] = "Right bumper",
}
local ENGINE_KEYS = {
  [input.LEFT] = "A", [input.RIGHT] = "D", [input.UP] = "W", [input.DOWN] = "S", [input.L1] = "U", [input.R1] = "O",
}

-- The key for that action, whatever the device in use.
function Controls.key_name(action)
  see_bindings()
  return our_key(action) or engine_key(action) or ENGINE_KEYS[action] or "?"
end

-- The same for a gamepad: the name on yours once you have used it.
function Controls.pad_name(action)
  return on_pad() and Controls.label(action) or PAD_NAMES[action]
end

Controls.on_pad = on_pad

local function axis(read, negative, positive)
  return (read(positive) and 1 or 0) - (read(negative) and 1 or 0)
end

-- The four face buttons fire the way they sit on a gamepad.
local FIRE = {
  { action = input.BTN1, x = 0, y = 1 },
  { action = input.BTN2, x = 1, y = 0 },
  { action = input.BTN3, x = 0, y = -1 },
  { action = input.BTN4, x = -1, y = 0 },
}

local latest -- the fire button in charge: the last one pressed, while it is held

local STICK_TILT = 0.3 -- how far the right stick must lean before it fires

-- The right stick fires the way it leans most. On the keyboard Nekomata feeds
-- it from the arrow keys, which don't fire here.
local function read_stick()
  if input.last_source() ~= input.SOURCE_GAMEPAD then return 0, 0 end
  local x, y = input.stick(2)
  if math.max(math.abs(x), math.abs(y)) < STICK_TILT then return 0, 0 end
  if math.abs(x) >= math.abs(y) then return x > 0 and 1 or -1, 0 end
  return 0, y > 0 and 1 or -1
end

-- A fire button goes before the stick.
local function read_aim()
  for _, button in ipairs(FIRE) do
    if pressed(button.action) then latest = button end
  end
  if latest and not held(latest.action) then
    latest = nil
    for _, button in ipairs(FIRE) do
      if held(button.action) then latest = button end
    end
  end
  if not latest then return read_stick() end
  return latest.x, latest.y
end

function Controls.read()
  see_bindings()
  local intent = Controls.idle()
  intent.move_x = axis(held, input.LEFT, input.RIGHT)
  intent.move_y = axis(held, input.UP, input.DOWN)
  intent.tap_x = axis(pressed, input.LEFT, input.RIGHT)
  intent.tap_y = axis(pressed, input.UP, input.DOWN)
  intent.aim_x, intent.aim_y = read_aim()
  intent.capture = held(input.L2)
  intent.turn = axis(pressed, input.L1, input.R1)
  intent.buy = pressed(input.R2)
  return intent
end

return Controls
