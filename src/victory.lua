-- The screen at the end of a World, and so of the Run: your body slides up to the Door, waits a moment
-- and leaves through its light. All of it follows from `time`, the seconds since it began.

local View = require("src.view")

local Victory = {}

local BODY_CELL = 16 -- pixels, as all that follow
local MIDDLE_Y = 90
local DOOR_X, DOOR_Y, DOOR_W, DOOR_H = 240, 34, 48, 112
local FRAME = 8
local GLOW = 8
local PLANE = DOOR_X + FRAME -- where the light starts, which hides what is behind it
local START_X, THRESHOLD = -40, PLANE + 6 -- where the front of the body starts, and where it waits

-- Seconds
local SLIDE, WAIT, LEAVE = 1.4, 1.1, 0.7
Victory.GONE = SLIDE + WAIT + LEAVE
local FLARE = 0.8
local TEXT_AT = 0.9

local function ease_out(t) return 1 - (1 - t) ^ 3 end

-- How far along your way out is, from 0 to 1.
local function leaving(time)
  return util.clamp((time - SLIDE - WAIT) / LEAVE, 0, 1)
end

-- How far right the front of the body is, or nil once it has left. `width` is its own.
function Victory.front(time, width)
  if time >= Victory.GONE then return nil end
  if time < SLIDE then return util.lerp(START_X, THRESHOLD, ease_out(time / SLIDE)) end
  -- Never past the Door's far side, where the light no longer hides it.
  local far = math.min(PLANE + width, DOOR_X + DOOR_W)
  return util.lerp(THRESHOLD, far, leaving(time) ^ 2)
end

local function draw_grid()
  for x = 0, neko.GAME_W, BODY_CELL do gfx.rect_fill(x, 0, 1, neko.GAME_H, gfx.COLOR_DARK_GRAY, 0.3) end
  for y = 2, neko.GAME_H, BODY_CELL do gfx.rect_fill(0, y, neko.GAME_W, 1, gfx.COLOR_DARK_GRAY, 0.3) end
end

-- The light on the floor, brighter for a moment when you are through.
local function draw_beam(time)
  local flare = time < Victory.GONE and 0 or math.max(0, 1 - (time - Victory.GONE) / FLARE)
  local alpha = 0.045 + 0.012 * math.sin(time * 2.5) + 0.06 * flare
  for i = 0, 5 do
    gfx.tri_fill(PLANE, DOOR_Y, PLANE, DOOR_Y + DOOR_H, 90 + i * 22, MIDDLE_Y, gfx.COLOR_GREEN, alpha)
  end
end

local function draw_door(time)
  gfx.rect_fill(DOOR_X - GLOW, DOOR_Y - GLOW, DOOR_W + 2 * GLOW, DOOR_H + 2 * GLOW, gfx.COLOR_GREEN, 0.22 + 0.06 * math.sin(time * 2.5))
  gfx.rect_fill(DOOR_X, DOOR_Y, DOOR_W, DOOR_H, gfx.COLOR_GREEN)
end

local function draw_light(time)
  -- The near side of the frame closes over the last bit of a wide body.
  gfx.rect_fill(DOOR_X, DOOR_Y, FRAME, DOOR_H, gfx.COLOR_GREEN, leaving(time) ^ 2)
  gfx.rect_fill(PLANE, DOOR_Y + FRAME, DOOR_W - FRAME, DOOR_H - 2 * FRAME, gfx.COLOR_GREEN)
  gfx.rect_fill(PLANE, DOOR_Y + FRAME, DOOR_W - 2 * FRAME, DOOR_H - 2 * FRAME, gfx.COLOR_WHITE, 0.55)
end

local ECHOES, ECHO_TIME = 3, 0.05

local function draw_body(time, player)
  local width = View.body_width(player)
  for i = ECHOES, 0, -1 do
    local front = Victory.front(math.max(0, time - i * ECHO_TIME), width)
    if front and time < Victory.GONE and (i == 0 or time < SLIDE + WAIT) then
      View.draw_body_at(player, front - width, MIDDLE_Y, i > 0 and 0.4 - 0.1 * i or nil)
    end
  end
end

-- `result` has the Run's `score`, `best`, `is_best`, `time` and `hits`. `cleared` is what
-- you have cleared, and `prompt` what the button does.
function Victory.draw(time, player, result, cleared, prompt)
  gfx.clear(gfx.COLOR_BLACK)
  draw_grid()
  draw_beam(time)
  draw_door(time)
  draw_body(time, player)
  draw_light(time)
  if time < TEXT_AT then return end
  View.text_centred(cleared, 82, 14, gfx.COLOR_WHITE, 2)
  View.text_centred("CLEARED", 82, 38, gfx.COLOR_GREEN, 2)
  local lines = {
    { "Score", result.score },
    { "Best", result.is_best and "New record!" or result.best, result.is_best and gfx.COLOR_GREEN },
    { "Time", ("%d:%02d"):format(result.time // 60, result.time % 60 // 1) },
    { "Hits taken", result.hits },
  }
  for i, line in ipairs(lines) do
    local y = 66 + i * 12
    gfx.text(line[1], 24, y, gfx.COLOR_LIGHT_GRAY)
    gfx.text(tostring(line[2]), 90, y, line[3] or gfx.COLOR_WHITE)
  end
  if util.flash(time, 1.5) then View.text_centred(prompt, 82, 152, gfx.COLOR_YELLOW) end
end

return Victory
