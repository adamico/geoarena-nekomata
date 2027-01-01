-- Geoarena: capture 60% of the floor while Monsters come for the noise, find the Door
-- and leave before the Ghost gets you, then use your ground to beat the Boss. After it,
-- in World 2, the floor itself falls, and in World 3 your ground is attacked.

local Controls = require("src.controls")
local Feedback = require("src.feedback")
local Forms = require("src.forms")
local Keep = require("src.keep")
local Music = require("src.music")
local Run = require("src.run")
local Title = require("src.title")
local Victory = require("src.victory")
local View = require("src.view")
local Voice = require("src.voice")

function _config()
  ---@type Nekomata.Config
  return { name = "Geoarena", game_id = "com.kc00l.geoarena" }
end

local MIDDLE = 160

-- What outlives the game: `best_score`, once there is one, and `voice`, once you change it.
local function saved(game)
  game.saved = game.saved or neko.load() or {}
  return game.saved
end

local function best_score(game)
  return saved(game).best_score or 0
end

-- The Score so far is safe each time a card shows, also if you close the game then.
local function save_best(game)
  local score = game.run:score()
  if score <= best_score(game) then return end
  saved(game).best_score = score
  neko.save(saved(game))
end

local key = Controls.label

local function draw_page(title, prompt)
  gfx.clear(gfx.COLOR_BLACK)
  View.text_centred(title, MIDDLE, 6, gfx.COLOR_WHITE, 2)
  View.text_centred(("Press %s %s"):format(key(input.BTN2), prompt), MIDDLE, 164, gfx.COLOR_YELLOW)
end

local RULES = {
  "Capture 60% of the board, then find the door",
  "Hold still to capture, but monsters will hear you",
  "Fully on your ground, monsters can't see you",
  "From there, crush them against the walls",
  "Collect shards to light a power, then buy it",
}

local function draw_rules()
  draw_page("HOW TO PLAY", "for the controls")
  for size, x in ipairs({ 58, 98, 146, 202, 254 }) do
    View.draw_form(size, x, 46, 9)
    View.text_centred(Forms.name(size), x + (size == Forms.DOT and 4 or 9), 66, gfx.COLOR_INDIGO)
  end
  for i, line in ipairs(RULES) do View.text_centred(line, MIDDLE, 75 + i * 14, gfx.COLOR_LIGHT_GRAY) end
end

local function draw_controls()
  draw_page("CONTROLS", "to go back")
  local function keys(...)
    local names = {}
    for i, action in ipairs({ ... }) do names[i] = Controls.key_name(action) end
    return table.concat(names, " ")
  end
  local turn = Controls.on_pad() and Controls.pad_name(input.L1) .. " / " .. Controls.pad_name(input.R1) or "Bumpers"
  local rows = {
    { "Move", keys(input.UP, input.LEFT, input.DOWN, input.RIGHT), "D-pad or left stick" },
    { "Capture (hold)", keys(input.L2), Controls.pad_name(input.L2) },
    { "Turn", keys(input.L1, input.R1), turn },
    { "Buy a power", keys(input.R2), Controls.pad_name(input.R2) },
    { "Shoot (laser)", keys(input.BTN3, input.BTN4, input.BTN1, input.BTN2), "Buttons or right stick" },
    { "Pause", "Esc", "Start" },
  }
  -- The device in use stands out.
  local key_color, pad_color = gfx.COLOR_WHITE, gfx.COLOR_INDIGO
  if Controls.on_pad() then key_color, pad_color = pad_color, key_color end
  gfx.text("Keyboard", 112, 38, gfx.COLOR_BLUE)
  gfx.text("Gamepad", 182, 38, gfx.COLOR_BLUE)
  for i, row in ipairs(rows) do
    local y = 40 + i * 16
    gfx.text(row[1], 14, y, gfx.COLOR_LIGHT_GRAY)
    gfx.text(row[2], 112, y, key_color)
    gfx.text(row[3], 182, y, pad_color)
  end
end

local function draw_victory(game, cleared, prompt)
  local score, totals = game.run:score(), game.run:totals()
  Victory.draw(game.shown, game.run.round.player, {
    score = score, best = best_score(game), is_best = score > game.best_before, time = totals.time, hits = totals.hits,
  }, cleared, ("Press %s to %s"):format(key(input.BTN1), prompt))
end

local function draw_world_cleared(game)
  draw_victory(game, "WORLD " .. game.run.world, "continue")
end

local function draw_run_cleared(game)
  draw_victory(game, "ALL WORLDS", "play again")
end

local function draw_result(game, title, color, prompt)
  local round, score = game.run.round, game.run:score()
  local stats = round.stats
  View.draw(game.run, game.juice)
  gfx.rect_fill(60, 34, 200, 128, gfx.COLOR_BLACK)
  gfx.rect(60, 34, 200, 128, color)
  View.text_centred(title, MIDDLE, 40, color, 2)
  local cause = round.outcome == "lost" and Feedback.cause_of(round)
  if cause then View.text_centred(cause, MIDDLE, 60, gfx.COLOR_ORANGE) end
  local is_best = score > (game.best_before or 0)
  local lines = {
    ("Points %d"):format(round.points),
    ("Score %d"):format(score),
    is_best and { "New record!", gfx.COLOR_GREEN } or ("Best %d"):format(best_score(game)),
    ("Best multiplier x%d"):format(round.spree.highest),
    ("Time %d:%02d"):format(stats.time // 60, stats.time % 60 // 1),
    ("Hits taken %d"):format(stats.hits),
  }
  for i, line in ipairs(lines) do
    local text, ink = line, gfx.COLOR_WHITE
    if type(line) == "table" then text, ink = line[1], line[2] end
    View.text_centred(text, MIDDLE, (cause and 64 or 54) + i * (cause and 11 or 12), ink)
  end
  View.text_centred("Press " .. key(input.BTN1) .. " to " .. prompt, MIDDLE, 146, gfx.COLOR_YELLOW)
end

local RESULT_PAUSE = 0.8 -- so a shot fired at the last moment doesn't skip the result

local function start_run(game)
  game.run = Run.new()
  game.best_before = best_score(game) -- the one to beat, all through this Run
  Music.play(game.music, { "jingle_start", Music.ROUND })
  Voice.say(game.voice, "ready")
  return "playing"
end

-- `kept` is the Power whose Ranks you chose to keep, if there was a choice.
local function continue_run(game, kept)
  game.run:advance(kept)
  Music.play(game.music, { Music.ROUND })
  if game.run.round.boss then Voice.say(game.voice, "warning") end
  return "playing"
end

-- `jingles(is_best)` lists what to play, and `go_on(game)` does what the button is for and
-- returns the next scene.
local function result_scene(draw, callout, jingles, go_on)
  return {
    enter = function(game)
      game.shown = 0 -- for how long
      save_best(game)
      Music.play(game.music, jingles(game.run:score() > game.best_before))
      Voice.say(game.voice, callout)
    end,
    update = function(game, dt)
      game.shown = game.shown + dt
      if game.shown >= RESULT_PAUSE and Controls.pressed(input.BTN1) then return go_on(game) end
    end,
    draw = draw,
  }
end

local function card(title, color, prompt)
  return function(game) draw_result(game, title, color, prompt) end
end

-- A new record only counts once the Run is over: until then it can still grow.
local function board_jingles() return { "jingle_board" } end
local function world_jingles() return { "jingle_world" } end
local function victory_jingles(is_best)
  return is_best and { "jingle_world", "jingle_record", "title" } or { "jingle_world", "title" }
end
local function lost_jingles(is_best)
  return is_best and { "jingle_over", "jingle_record" } or { "jingle_over" }
end

local function leave_board(game)
  if game.run.round.player:has_choice() then return "keeping" end
  return continue_run(game)
end

local scenes = util.state_machine({
  title = {
    enter = function(game)
      if game.title then return end -- "help" comes back to it, and the tune goes on
      game.title = Title.new()
      Music.play(game.music, { "title" })
    end,
    update = function(game, dt)
      Title.update(game.title, dt)
      if Controls.pressed(input.BTN1) then return start_run(game) end
      if Controls.pressed(input.BTN2) then return "help" end
    end,
    draw = function(game) Title.draw(game.title, key(input.BTN1), key(input.BTN2), best_score(game)) end,
  },
  help = {
    update = function() if Controls.pressed(input.BTN1) or Controls.pressed(input.BTN2) then return "controls" end end,
    draw = draw_rules,
  },
  controls = {
    update = function() if Controls.pressed(input.BTN1) or Controls.pressed(input.BTN2) then return "title" end end,
    draw = draw_controls,
  },
  playing = {
    enter = function(game) game.juice = Feedback.new() end,
    update = function(game, dt)
      game.run.round:update(dt, Controls.read())
      Feedback.update(game.juice, game.run.round, dt)
      Voice.hear(game.voice, game.run.round)
      if not Feedback.is_lost(game.juice) then return game.run:outcome() end
    end,
    draw = function(game) View.draw(game.run, game.juice) end,
  },
  board_cleared = result_scene(card("BOARD CLEARED", gfx.COLOR_GREEN, "continue"), "board_clear", board_jingles, leave_board),
  keeping = {
    enter = function(game)
      local player = game.run.round.player
      game.keep = Keep.new(player.ranks, player:next_secured_rank())
    end,
    update = function(game, dt)
      if Controls.pressed(input.LEFT) then game.keep:move(-1) end
      if Controls.pressed(input.RIGHT) then game.keep:move(1) end
      if game.keep:update(dt) and Controls.pressed(input.BTN1) then return continue_run(game, game.keep:power()) end
    end,
    draw = function(game)
      View.draw(game.run, game.juice)
      game.keep:draw(key(input.BTN1))
    end,
  },
  world_cleared = result_scene(draw_world_cleared, "board_clear", world_jingles, leave_board),
  run_cleared = result_scene(draw_run_cleared, "you_win", victory_jingles, start_run),
  lost = result_scene(card("GAME OVER", gfx.COLOR_RED, "play again"), "game_over", lost_jingles, start_run),
}, { field = "scene" })

-- The line of the pause menu that changes the voice. The game is silent while the menu is
-- open, so the new voice speaks when you close it.
local function show_voice_setting(game)
  neko.clear_menu_items() -- a line keeps its text, so a new one takes its place
  neko.menu_item("Voice: " .. game.voice.kind, function()
    Voice.switch(game.voice)
    saved(game).voice = game.voice.kind
    neko.save(saved(game))
    show_voice_setting(game)
    return true -- the menu stays open
  end)
end

function _init()
  State = { music = Music.new() }
  State.voice = Voice.new(saved(State).voice)
  show_voice_setting(State)
  scenes:change(State, "title")
end

function _update(dt)
  scenes:update(State, math.min(dt, 1 / 20)) -- a slow frame mustn't skip through things
  local song_before = State.music.name
  Music.update(State.music, State.run and State.run.round)
  -- A record is said with its own Jingle, which comes after another.
  local is_record = State.music.name == "jingle_record" and song_before ~= "jingle_record"
  if is_record then Voice.say(State.voice, "high_score") end
  Voice.update(State.voice, dt)
end

function _draw()
  scenes:draw(State)
end
