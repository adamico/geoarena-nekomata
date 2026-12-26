-- Geoarena: capture 60% of the floor while Monsters come for the noise, find the Door
-- and leave before the Ghost gets you, then use your ground to beat the Boss.

local Controls = require("src.controls")
local Feedback = require("src.feedback")
local Forms = require("src.forms")
local Run = require("src.run")
local View = require("src.view")

function _config()
  ---@type Nekomata.Config
  return { name = "Geoarena", game_id = "com.kc00l.geoarena" }
end

local MIDDLE = 160

-- What outlives the game: `best_score`, once there is one.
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

local function draw_title(game)
  gfx.clear(gfx.COLOR_BLACK)
  View.text_centred("GEOARENA", MIDDLE, 5, gfx.COLOR_WHITE, 3)
  local best = best_score(game)
  if best > 0 then View.text_centred("Best " .. best, MIDDLE, 37, gfx.COLOR_GREEN) end
  for size, x in ipairs({ 58, 98, 146, 202, 254 }) do
    View.draw_form(size, x, 58, 9)
    View.text_centred(Forms.name(size), x + (size == Forms.DOT and 4 or 9), 80, gfx.COLOR_INDIGO)
  end
  local lines = {
    ("Hold %s to capture. Monsters hear it."):format(key(input.L2)),
    "Your own ground hides your whole body.",
    "There, crush Monsters against the walls.",
    ("%s and %s turn you left and right."):format(key(input.L1), key(input.R1)),
    ("Shards light the next power. %s buys it."):format(key(input.R2)),
    "Once you buy a laser, fire with:",
    -- BTN1 to BTN4 are the names the pause menu uses for rebinding.
    ("BTN1 down: %s    BTN2 right: %s"):format(key(input.BTN1), key(input.BTN2)),
    ("BTN3 up: %s    BTN4 left: %s"):format(key(input.BTN3), key(input.BTN4)),
  }
  for i, line in ipairs(lines) do View.text_centred(line, MIDDLE, 83 + i * 9, gfx.COLOR_LIGHT_GRAY) end
  if util.flash(neko.elapsed, 1.5) then
    View.text_centred("Press " .. key(input.BTN1), MIDDLE, 168, gfx.COLOR_YELLOW)
  end
end

local function draw_result(game, title, color, prompt)
  local round, score = game.run.round, game.run:score()
  local stats = round.stats
  View.draw(round, game.juice, score)
  gfx.rect_fill(60, 34, 200, 128, gfx.COLOR_BLACK)
  gfx.rect(60, 34, 200, 128, color)
  View.text_centred(title, MIDDLE, 42, color, 2)
  local is_best = score > (game.best_before or 0)
  local lines = {
    ("Points %d"):format(round.points),
    ("Score %d"):format(score),
    is_best and { "New best!", gfx.COLOR_GREEN } or ("Best %d"):format(best_score(game)),
    ("Highest multiplier x%d"):format(round.spree.highest),
    ("Time %d:%02d"):format(stats.time // 60, stats.time % 60 // 1),
    ("Hits taken %d"):format(stats.hits),
  }
  for i, line in ipairs(lines) do
    local text, ink = line, gfx.COLOR_WHITE
    if type(line) == "table" then text, ink = line[1], line[2] end
    View.text_centred(text, MIDDLE, 54 + i * 12, ink)
  end
  View.text_centred("Press " .. key(input.BTN1) .. " to " .. prompt, MIDDLE, 144, gfx.COLOR_YELLOW)
end

local RESULT_PAUSE = 0.8 -- so a shot fired at the last moment doesn't skip the result

local function start_run(game)
  game.run = Run.new()
  game.best_before = best_score(game) -- the one to beat, all through this Run
  return "playing"
end

local function continue_run(game)
  game.run:advance()
  return "playing"
end

-- `prompt` says what the button does, and `go_on(game)` does it and returns the next scene.
local function result_scene(title, color, prompt, go_on)
  return {
    enter = function(game)
      game.wait = RESULT_PAUSE
      save_best(game)
    end,
    update = function(game, dt)
      game.wait = game.wait - dt
      if game.wait <= 0 and Controls.start_pressed() then return go_on(game) end
    end,
    draw = function(game) draw_result(game, title, color, prompt) end,
  }
end

local scenes = util.state_machine({
  title = {
    update = function(game) if Controls.start_pressed() then return start_run(game) end end,
    draw = draw_title,
  },
  playing = {
    enter = function(game) game.juice = Feedback.new() end,
    update = function(game, dt)
      game.run.round:update(dt, Controls.read())
      Feedback.update(game.juice, game.run.round, dt)
      return game.run:outcome()
    end,
    draw = function(game) View.draw(game.run.round, game.juice, game.run:score()) end,
  },
  board_cleared = result_scene("BOARD CLEARED", gfx.COLOR_GREEN, "continue", continue_run),
  run_cleared = result_scene("WORLD 1 CLEARED", gfx.COLOR_GREEN, "play again", start_run),
  lost = result_scene("GAME OVER", gfx.COLOR_RED, "play again", start_run),
}, { field = "scene" })

function _init()
  State = {}
  scenes:change(State, "title")
end

function _update(dt)
  scenes:update(State, math.min(dt, 1 / 20)) -- a slow frame mustn't skip through things
end

function _draw()
  scenes:draw(State)
end
