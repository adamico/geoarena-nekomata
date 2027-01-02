-- Geoarena: capture 60% of the floor while Monsters come for the noise, find the Door
-- and leave before the Ghost gets you, then use your ground to beat the Boss. After it,
-- in World 2, the floor itself falls, and in World 3 your ground is attacked.

local Controls = require("src.controls")
local Cpu = require("src.cpu")
local CpuWords = require("src.cpu_words")
local Feedback = require("src.feedback")
local Forms = require("src.forms")
local Join = require("src.join")
local Keep = require("src.keep")
local Music = require("src.music")
local Run = require("src.run")
local Seats = require("src.seats")
local Title = require("src.title")
local Victory = require("src.victory")
local View = require("src.view")
local Voice = require("src.voice")

function _config()
  ---@type Nekomata.Config
  return { name = "Geoarena", game_id = "com.kc00l.geoarena" }
end

local MIDDLE = 160

-- The kinds of Run, by `game.kind`: how many `players` it has, whether the CPU is one of them, and
-- the name of its `best` Score in what is saved.
local KINDS = {
  alone = { players = 1, best = "best_score" },
  two = { players = 2, best = "best_score_for_two" }, -- two people
  cpu = { players = 2, has_cpu = true, best = "best_score_with_cpu" },
}

-- What outlives the game: the best Score of each kind of Run, once there is one, and `voice`,
-- once you change it.

local function saved(game)
  game.saved = game.saved or neko.load() or {}
  return game.saved
end

local function best_score(game, kind)
  return saved(game)[KINDS[kind].best] or 0
end

local function player_count(game)
  return KINDS[game.kind].players
end

-- The Score so far is safe each time a card shows, also if you close the game then.
local function save_best(game)
  local score = game.run:score()
  if score <= best_score(game, game.kind) then return end
  saved(game)[KINDS[game.kind].best] = score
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
  Victory.draw(game.shown, game.run.round.players[1], {
    score = score, best = best_score(game, game.kind), is_best = score > game.best_before,
    time = totals.time, hits = totals.hits,
  }, cleared, ("Press %s to %s"):format(key(input.BTN1), prompt))
end

local function draw_world_cleared(game)
  draw_victory(game, "WORLD " .. game.run.world, "continue")
end

local function draw_run_cleared(game)
  draw_victory(game, "ALL WORLDS", "play again")
end

-- What the last card calls that player: nil if it is "you".
local function name_of(game, number)
  if player_count(game) == 1 then return nil end
  if not game.cpu then return "player " .. number end
  return number == Seats.CPU and "the CPU" or nil
end

local function draw_result(game, title, color, prompt)
  local round, score, count = game.run.round, game.run:score(), player_count(game)
  local stats = round.stats
  View.draw(game.run, game.juice)
  gfx.rect_fill(60, 34, 200, 128, gfx.COLOR_BLACK)
  gfx.rect(60, 34, 200, 128, color)
  View.text_centred(title, MIDDLE, 40, color, 2)
  local cause = round.outcome == "lost" and Feedback.cause_of(round, name_of(game, round.taken_from))
  if cause then View.text_centred(cause, MIDDLE, 60, gfx.COLOR_ORANGE) end
  local is_best = score > (game.best_before or 0)
  local lines = {
    ("Points %d"):format(round.points),
    ("Score %d"):format(score),
    is_best and { "New record!", gfx.COLOR_GREEN } or ("Best %d"):format(best_score(game, game.kind)),
    ("Best multiplier x%d"):format(round.spree.highest),
    ("Time %d:%02d"):format(stats.time // 60, stats.time % 60 // 1),
    ("Hits taken %d"):format(stats.hits),
  }
  if count == 2 then table.remove(lines, 1) end -- there is no room for them
  for i, line in ipairs(lines) do
    local text, ink = line, gfx.COLOR_WHITE
    if type(line) == "table" then text, ink = line[1], line[2] end
    View.text_centred(text, MIDDLE, (cause and 64 or 54) + i * (cause and 11 or 12), ink)
  end
  if count == 2 then
    View.text_centred("Press " .. Controls.shared_label(input.BTN1) .. " to " .. prompt, MIDDLE, 132, gfx.COLOR_YELLOW)
    View.text_centred(Controls.shared_label(input.BTN2) .. ": back to the title", MIDDLE, 146, gfx.COLOR_INDIGO)
  else
    View.text_centred("Press " .. key(input.BTN1) .. " to " .. prompt, MIDDLE, 146, gfx.COLOR_YELLOW)
  end
end

local RESULT_PAUSE = 0.8 -- so a shot fired at the last moment doesn't skip the result

-- `kind` is one of KINDS.
local function start_run(game, kind)
  game.kind = kind
  game.run = Run.new(KINDS[kind].players)
  game.cpu = KINDS[kind].has_cpu and Cpu.new() or nil
  game.title = nil -- it begins again when you come back to it
  game.best_before = best_score(game, kind) -- the one to beat, all through this Run
  Music.play(game.music, { "jingle_start", Music.ROUND })
  Voice.say(game.voice, "ready")
  return "playing"
end

-- With the same players.
local function play_again(game) return start_run(game, game.kind) end

-- `kept` has the Power whose Ranks each player keeps, by their number, if there was a choice. The CPU
-- keeps the one it has the most of.
local function continue_run(game, kept)
  if game.cpu then
    kept[Seats.CPU] = Keep.new(game.run.round.players[Seats.CPU]):power()
    game.cpu = Cpu.after(game.cpu)
  end
  game.run:advance(kept[1], kept[2])
  Music.play(game.music, { Music.ROUND })
  if game.run.round.boss then Voice.say(game.voice, "warning") end
  return "playing"
end

-- `jingles(is_best)` lists what to play, and `go_on(game)` does what the button is for and
-- returns the next scene. Two players can also go back to the title.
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
      if game.shown < RESULT_PAUSE then return end
      if Controls.pressed(input.BTN1) then return go_on(game) end
      if player_count(game) == 2 and Controls.pressed(input.BTN2) then return "title" end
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
local function test_jingles(is_best)
  return is_best and { "jingle_board", "jingle_record" } or { "jingle_board" }
end
local function lost_jingles(is_best)
  return is_best and { "jingle_over", "jingle_record" } or { "jingle_over" }
end

-- The card for the next person after player `number` who has a Power to choose, or nil.
local function next_card(game, number)
  for i = number + 1, game.cpu and 1 or player_count(game) do
    local player = game.run.round.players[i]
    if player:has_choice() then return Keep.new(player, game.kind == "two" and i or nil) end
  end
  return nil
end

local function leave_board(game)
  game.keep, game.kept = next_card(game, 0), {}
  return game.keep and "keeping" or continue_run(game, game.kept)
end

-- An intent for each player. Someone alone can use any device.
local function read_intents(game, dt)
  local controls = game.controls
  if player_count(game) == 1 then return Controls.read(controls) end
  return Controls.read(controls, 1), game.cpu and game.cpu:intent(dt, game.run.round) or Controls.read(controls, 2)
end

-- The numbers of the players whose device is lost.
local function missing_players(game)
  local missing = Controls.missing(player_count(game), KINDS[game.kind].has_cpu)
  -- Beside the CPU, any device can take the place of a lost one, also one with another number.
  if game.cpu and #missing > 0 and #game.missing == 0 then Controls.free_players() end
  return missing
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
      if Controls.pressed(input.BTN1) then return start_run(game, "alone") end
      if Controls.pressed(input.BTN2) then return "help" end
      if Controls.pressed(input.BTN3) then return "join" end
    end,
    draw = function(game)
      Title.draw(game.title, key(input.BTN1), key(input.BTN3), key(input.BTN2), best_score(game, "alone"))
    end,
  },
  join = {
    enter = function(game) game.join = Join.new() end,
    update = function(game)
      local choice = Join.update(game.join)
      if choice == "start" then return start_run(game, Join.has_cpu(game.join) and "cpu" or "two") end
      return choice
    end,
    draw = function(game) Join.draw(game.join) end,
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
    enter = function(game)
      game.juice = Feedback.new()
      game.missing = {} -- the numbers of the players whose device is lost: all waits for them
    end,
    update = function(game, dt)
      local was_waiting = #game.missing > 0
      game.missing = missing_players(game)
      if #game.missing > 0 or was_waiting then return end -- the press that joins mustn't do anything else
      game.run.round:update(dt, read_intents(game, dt))
      Feedback.update(game.juice, game.run.round, dt)
      if game.cpu then CpuWords.update(game.juice, game.run.round, game.cpu.says, dt) end
      Voice.hear(game.voice, game.run.round, game.cpu and Seats.CPU)
      if Feedback.is_lost(game.juice) then return end
      local outcome = game.run:outcome()
      return outcome == "run_cleared" and player_count(game) == 2 and "test_cleared" or outcome
    end,
    draw = function(game)
      View.draw(game.run, game.juice)
      if #game.missing > 0 then Join.draw_missing(game.missing) end
    end,
  },
  board_cleared = result_scene(card("BOARD CLEARED", gfx.COLOR_GREEN, "continue"), "board_clear", board_jingles, leave_board),
  keeping = {
    update = function(game, dt)
      local keep = game.keep
      if Controls.pressed(input.LEFT, keep.number) then keep:move(-1) end
      if Controls.pressed(input.RIGHT, keep.number) then keep:move(1) end
      if not keep:update(dt) or not Controls.pressed(input.BTN1, keep.number) then return end
      local number = keep.number or 1
      game.kept[number] = keep:power()
      game.keep = next_card(game, number) or keep
      if game.keep == keep then return continue_run(game, game.kept) end
    end,
    draw = function(game)
      View.draw(game.run, game.juice)
      game.keep:draw(key(input.BTN1, game.keep.number))
    end,
  },
  world_cleared = result_scene(draw_world_cleared, "board_clear", world_jingles, leave_board),
  run_cleared = result_scene(draw_run_cleared, "you_win", victory_jingles, play_again),
  -- For two:
  test_cleared = result_scene(
    card("TEST COMPLETE", gfx.COLOR_GREEN, "play again"), "board_clear", test_jingles, play_again
  ),
  lost = result_scene(card("GAME OVER", gfx.COLOR_RED, "play again"), "game_over", lost_jingles, play_again),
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
  State = { music = Music.new(), controls = Controls.new() }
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
