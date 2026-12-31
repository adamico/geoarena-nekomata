-- The voice that speaks the Callouts: a robot, female or male, or off. It says what
-- happened in the Round, and main.lua has it say the rest (`Voice.say`). The rules know
-- nothing of it. Its state lives in the table the caller keeps in `State`.

local Forms = require("src.forms")
local Tuning = require("src.tuning")

local Voice = {}

-- What it can be set to, in the order the pause menu goes through them.
Voice.KINDS = { "female", "male", "off" }

-- One flat note makes it a robot. It is an A, like the music.
local SPEAKERS = { female = { suffix = "_f", freq = 220 }, male = { suffix = "_m", freq = 110 } }

-- Every Callout is a word file, words/<name>_f.lua and words/<name>_m.lua. The `urgent`
-- ones cut the others off, and only another urgent one cuts them off.
Voice.CALLOUTS = {
  ready = { urgent = true }, you_win = { urgent = true },
  warning = { urgent = true }, hurry = { urgent = true },
  board_clear = { urgent = true }, game_over = { urgent = true }, high_score = { urgent = true },
  speed_up = {}, capture_up = {}, laser_up = {},
  speed_max = {}, capture_max = {}, laser_max = {},
  shield_up = {}, shield_down = {}, power_down = {},
  crushed = {}, goodbye = {},
  dot = {}, line = {}, angle = {}, zigzag = {}, square = {},
}

-- What each of them plays, by kind and Callout.
local parts = {}
for kind, speaker in pairs(SPEAKERS) do
  parts[kind] = {}
  for name in pairs(Voice.CALLOUTS) do
    parts[kind][name] = {
      model = synth.SPEECH, morph = 0, freq = speaker.freq, amp = Tuning.voice_amp,
      words = { require("words." .. name .. speaker.suffix) },
    }
  end
end

-- Whose event it is. It speaks for everyone who plays, but not for the CPU Partner.
local function player_of(round, event) return round.players[event.player] end

local function form(round, event) return Forms.name(player_of(round, event).size):lower() end

-- The Callout for each event that has one, or nil if this time it has none.
local EVENTS = {
  rank_up = function(round, event)
    local power = event.detail
    return power .. (player_of(round, event):rank(power) >= Tuning.max_rank and "_max" or "_up")
  end,
  shielded = function() return "shield_up" end,
  lost_shield = function() return "shield_down" end,
  grew = form,
  lost_piece = form,
  lost_ranks = function() return "power_down" end,
  crushed = function() return "crushed" end,
  dropped = function(_, event)
    local push = event.detail
    local is_yours = push.dx ~= 0 or push.dy ~= 0 -- and not a Collapse or a Pull
    return is_yours and "goodbye" or nil
  end,
  hurry = function() return "hurry" end,
}

function Voice.new(kind)
  local known = SPEAKERS[kind] or kind == "off"
  return { kind = known and kind or Voice.KINDS[1] }
end

local function is_speaking(voice) return voice.id ~= nil and synth.is_playing(voice.id) end

-- Say it in a moment, after the sound of what happened. There is no queue: it takes the
-- place of what is being said, or isn't said at all.
function Voice.say(voice, name)
  if voice.kind == "off" then return end
  local current = voice.waiting or is_speaking(voice) and voice.speaking
  if current and Voice.CALLOUTS[current].urgent and not Voice.CALLOUTS[name].urgent then return end
  voice.waiting, voice.wait = name, Tuning.voice_delay
end

-- Say what just happened in the Round, but not what concerns the player with the number `ignored`, if given.
function Voice.hear(voice, round, ignored)
  for _, event in ipairs(round.events) do
    local callout = (not ignored or event.player ~= ignored) and EVENTS[event.name]
    local name = callout and callout(round, event)
    if name then Voice.say(voice, name) end
  end
end

local function hush(voice)
  if voice.id then synth.stop(voice.id) end
  voice.id, voice.speaking, voice.waiting = nil, nil, nil
end

-- Go on to the next kind, which introduces itself.
function Voice.switch(voice)
  hush(voice)
  local next_kind = {}
  for i, kind in ipairs(Voice.KINDS) do next_kind[kind] = Voice.KINDS[i % #Voice.KINDS + 1] end
  voice.kind = next_kind[voice.kind]
  Voice.say(voice, "ready")
end

-- Every frame, after everything that may have it speak.
function Voice.update(voice, dt)
  if not voice.waiting then return end
  voice.wait = voice.wait - dt
  if voice.wait > 0 then return end
  local name = voice.waiting
  hush(voice)
  voice.speaking, voice.id = name, synth.sfx(parts[voice.kind][name])
end

return Voice
