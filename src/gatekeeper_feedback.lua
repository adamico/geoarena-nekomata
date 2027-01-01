-- Turns what the Gatekeeper does into sound, effects, texts and hints, next to the
-- reactions to every Boss in feedback.lua. boss.lua says what it needs to have.
--
-- `juice.gate` is what gatekeeper_view.lua plays over time: how far the gate is `open` and
-- its `bolt` drawn back, what has `gone` through it, and the pieces and the end of it.

local Canvas = require("src.canvas")
local Gatekeeper = require("src.gatekeeper")
local Juice = require("src.juice")
local Patch = require("src.patch")

local GatekeeperFeedback = {}

local blip, noise, float, hint = Juice.blip, Juice.noise, Juice.float, Juice.hint

-- The gate doesn't hurt you: you have been through it, and the Board is behind you.
GatekeeperFeedback.killers = {
  gate = "OUT THROUGH THE GATE!", gate_pit = "PULLED OFF THE FLOOR!", touch = "TOUCHED IT!",
}

-- The same on the last card.
GatekeeperFeedback.causes = {
  gate = "You went out through the gate", gate_pit = "The gate pulled you off", touch = "You touched the gatekeeper",
}

local HINTS = {
  hears = "IT HEARS EVERY CAPTURE AND COMES FOR YOU!",
  armor = "CAPTURE %d%% TO OPEN THE GATEKEEPER'S ARMOR!",
  bridge = "ARMOR OPEN! LURE IT ONTO A BRIDGE ALL YOURS!",
  circle = "THE GATE OPENS! LEAVE THE RED CIRCLE!",
  pull = "WALK AGAINST THE PULL OR YOU'RE OUT!",
  returned = "THE BRIDGE IS BACK, BUT NOT YOURS ANY MORE!",
}

local HALF = Gatekeeper.side / 2 -- cells from its middle to its side
local OPENING, SHUTTING = 0.35, 0.25 -- seconds the leaves take
local BOLT_WAITS, BOLT_TIME = 0.35, 0.4 -- before it is drawn back, and while it is
local GONE_TIME = 0.6 -- how long what goes through the gate can be seen

function GatekeeperFeedback.above(event)
  return { x = event.x, y = event.y - HALF - 0.1 }
end

-- Clear of the gate, so that you can see yourself go through it.
function GatekeeperFeedback.beside(event, round)
  if event.detail ~= "gate" then return event end
  local x, y = round.boss:centre()
  return { x = x, y = y > HALF + 2 and y - HALF - 0.2 or y + HALF + 1.6 }
end

local function gate_of(juice)
  juice.gate = juice.gate or { open = 0, bolt = 0, gone = {}, bodies = {}, time = 0 }
  return juice.gate
end

local function swallow(juice, round, what)
  local gate = gate_of(juice)
  what.at, what.time = round.stats.time, GONE_TIME
  table.insert(gate.gone, what)
end

local BIT_WIDTHS, BIT_HEIGHTS = { 3, 4, 6 }, { 2, 2, 8 }
local BIT_COLORS = { Canvas.BOSS, Canvas.BOSS, Canvas.BOSS, Canvas.BOSS_EDGE }

-- `count` pieces of the gate fly off from (x, y), in cells.
local function break_off(juice, round, x, y, count)
  local gate = gate_of(juice)
  gate.bits, gate.bits_at, gate.bits_x, gate.bits_y = {}, round.stats.time, Canvas.px(x), Canvas.py(y)
  for i = 1, count do
    local kind = math.random(4)
    gate.bits[i] = {
      x = util.lerp(-20, 20, math.random()), y = util.lerp(-12, 12, math.random()), away = util.lerp(-1, 1, math.random()),
      w = BIT_WIDTHS[math.random(3)], h = BIT_HEIGHTS[math.random(3)], color = BIT_COLORS[kind], is_dark = kind == 2 or kind == 3,
    }
  end
end

-- Your color drains out of the bridge.
local function drain(juice, bridge, color, time)
  for _, cell in ipairs(Patch.cells(bridge)) do
    table.insert(juice.flashes, { x = cell.x - 0.5, y = cell.y - 0.5, color = color, left = time, duration = time })
  end
end

local function climb_up()
  synth.sfx(blip(82, 350, 7, 0.55))
  effect.screen_shake(0.2, 3)
end

GatekeeperFeedback.reactions = {
  gatekeeper_stepped = function(_, _, round)
    synth.sfx(blip(round.boss.step_count % 2 == 0 and 110 or 98, 60, -5, 0.16))
  end,
  chose_bridge = function() for i, freq in ipairs({ 294, 440 }) do synth.sfx(blip(freq, 90 * i, 0, 0.22)) end end,
  gate_warning = function(juice)
    hint(juice, "circle", HINTS.circle)
    synth.sfx(blip(98, 1000, 12, 0.5))
    synth.sfx(noise(400, 300, 0.3)) -- the bolt
  end,
  gate_opened = function(juice)
    hint(juice, "pull", HINTS.pull)
    synth.sfx(blip(147, 500, -12, 0.5))
    synth.sfx(noise(500, 2400, 0.35)) -- the draught
    effect.screen_shake(0.2, 2)
  end,
  gate_shut = function()
    synth.sfx(blip(82, 220, -9, 0.6))
    synth.sfx(noise(1200, 120, 0.4))
    effect.screen_shake(0.12, 2)
  end,
  dragged = function() synth.sfx(blip(196, 70, -5, 0.25)) end,
  swallowed = function(juice, event, round)
    swallow(juice, round, { kind = event.detail.kind, angle = event.detail.angle, x = event.x, y = event.y, through = true })
    synth.sfx(blip(880, 420, -31, 0.4))
  end,
  lost_life = function(juice, event, round)
    local body = gate_of(juice).bodies[event.player]
    if event.detail ~= "gate" and event.detail ~= "gate_pit" or not body then return end
    swallow(juice, round, { cells = body, x = event.x, y = event.y, through = event.detail == "gate" })
    synth.sfx(blip(659, 600, -31, 0.5))
  end,
  gatekeeper_held = function(juice, event, round)
    Juice.armored(juice, GatekeeperFeedback.above(event))
    -- Said again if need be: this is the moment you wonder why.
    juice.hinted.armor = nil
    hint(juice, "armor", HINTS.armor:format(util.round(round.board.armor * 100)))
  end,
  gatekeeper_fell = function(juice, event, round)
    local boss = round.boss
    local x, y = boss:cells_centre()
    drain(juice, event.detail.bridge, gfx.COLOR_DARK_BLUE, 0.5)
    synth.sfx(noise(600, 700, 0.55))
    synth.sfx(blip(220, 900, -31, 0.55))
    effect.hitstop(0.12)
    effect.screen_shake(0.35, 5)
    if boss.toughness <= 0 then return end -- `destroyed` comes with it
    break_off(juice, round, x, y, 14)
    local falls = boss.full_toughness - boss.toughness
    float(juice, { x = x, y = y }, ("IT FELL! %d OF %d"):format(falls, boss.full_toughness), gfx.COLOR_YELLOW, 1.6)
  end,
  bridge_returned = function(juice, _, round)
    if not round.calm then hint(juice, "returned", HINTS.returned) end
    synth.sfx(blip(330, 400, -7, 0.35))
    drain(juice, round.boss.fallen_bridge, gfx.COLOR_BLUE, 0.9)
  end,
  climbed = climb_up,
  armor_opened = function(juice) hint(juice, "bridge", HINTS.bridge) end,
  destroyed = function(juice, event, round)
    local gate, boss = gate_of(juice), round.boss
    gate.burst_at, gate.burst_x, gate.burst_y = round.stats.time, event.x, event.y
    gate.burst_turn = Canvas.turn_of(boss.dx, boss.dy)
    break_off(juice, round, event.x, event.y, 34)
  end,
}

-- The leaves slide and the bolt moves by themselves, also when the gate shuts early.
local function move_gate(gate, boss, dt)
  local time = gate.time
  for i = #gate.gone, 1, -1 do
    if time - gate.gone[i].at >= gate.gone[i].time then table.remove(gate.gone, i) end
  end
  if gate.open == 0 then gate.turn = Canvas.turn_of(boss.dx, boss.dy) end
  local is_open = boss.mood == "pulling" and boss.wait > SHUTTING
  local wait_for = false
  for _, gone in ipairs(gate.gone) do wait_for = wait_for or gone.cells ~= nil end
  if is_open or wait_for and gate.open > 0 then
    gate.open = util.approach(gate.open, 1, dt / OPENING)
  else
    gate.open = util.approach(gate.open, 0, dt / SHUTTING)
  end
  local since = boss.mood == "trembling" and boss.wait_time - boss.wait or 0
  local is_back = boss.mood == "pulling" or since > BOLT_WAITS
  if gate.open > 0 then is_back = true end
  gate.bolt = util.approach(gate.bolt, is_back and 1 or 0, dt / BOLT_TIME)
end

function GatekeeperFeedback.update(juice, round)
  local gate, boss = gate_of(juice), round.boss
  local dt = round.stats.time - gate.time
  gate.time = round.stats.time
  move_gate(gate, boss, dt)
  if gate.was_arriving and boss.mood ~= "arriving" then climb_up() end
  gate.was_arriving = boss.mood == "arriving"
  -- Where each of you was, for the frame that takes you.
  for number, player in ipairs(round.players) do gate.bodies[number] = player:cells() end
  if round.calm then return end
  if boss.mood == "walking" and boss.heard then hint(juice, "hears", HINTS.hears) end
  if round:is_boss_armored() and juice.hinted.hears and not juice.hint then
    hint(juice, "armor", HINTS.armor:format(util.round(round.board.armor * 100)))
  end
end

return GatekeeperFeedback
