-- The card between two Boards that asks which Power keeps all its Ranks. Two people get one each,
-- one after the other.

local Tuning = require("src.tuning")
local View = require("src.view")

local Keep = {}
Keep.__index = Keep

local POWERS = { "speed", "capture", "laser" }
local PAUSE = 0.3 -- so that the press that opened the card doesn't also close it

-- It starts on the Power with the most Ranks. The others keep theirs up to what is Secured.
-- `number` says which of two people is asked: nil if there is only you.
function Keep.new(player, number)
  local ranks = player.ranks
  local place = 1
  for i, power in ipairs(POWERS) do
    if ranks[power] > ranks[POWERS[place]] then place = i end
  end
  return setmetatable({ ranks = ranks, secured = player:next_secured_rank(), number = number, place = place, shown = 0 }, Keep)
end

function Keep:power()
  return POWERS[self.place]
end

-- To the next Power that way, 1 or -1, and around.
function Keep:move(way)
  self.place = (self.place - 1 + way) % #POWERS + 1
end

-- Returns whether you can choose yet.
function Keep:update(dt)
  self.shown = self.shown + dt
  return self.shown >= PAUSE
end

local LEFT, TOP, WIDTH, HEIGHT = 60, 34, 200, 128 -- pixels, as all that follow
local MIDDLE = LEFT + WIDTH // 2
local BOX_W, BOX_H, BOX_GAP = 56, 58, 6
local PIP_W, PIP_H, PIP_GAP = 12, 8, 2

-- One pip for each Rank: full if it stays, a red outline if it goes.
local function draw_ranks(rank, kept, left, top)
  for i = 1, Tuning.max_rank do
    local x = left + (i - 1) * (PIP_W + PIP_GAP)
    if i <= kept then
      gfx.rect_fill(x, top, PIP_W, PIP_H, gfx.COLOR_YELLOW)
    else
      gfx.rect(x, top, PIP_W, PIP_H, i <= rank and gfx.COLOR_RED or gfx.COLOR_DARK_GRAY)
    end
  end
end

function Keep:draw(button)
  gfx.rect_fill(LEFT, TOP, WIDTH, HEIGHT, gfx.COLOR_BLACK)
  gfx.rect(LEFT, TOP, WIDTH, HEIGHT, gfx.COLOR_YELLOW)
  View.text_centred("KEEP ONE POWER", MIDDLE, 40, gfx.COLOR_YELLOW, 2)
  for i, power in ipairs(POWERS) do
    local left, top, chosen, rank = 70 + (i - 1) * (BOX_W + BOX_GAP), 64, i == self.place, self.ranks[power]
    local ink = chosen and gfx.COLOR_YELLOW or gfx.COLOR_INDIGO
    gfx.rect(left, top, BOX_W, BOX_H, ink)
    if chosen then gfx.rect(left + 1, top + 1, BOX_W - 2, BOX_H - 2, ink) end
    View.text_centred(power:sub(1, 1):upper(), left + BOX_W // 2, top + 2, ink, 2)
    View.text_centred(power:upper(), left + BOX_W // 2, top + 24, chosen and gfx.COLOR_WHITE or ink)
    draw_ranks(rank, chosen and rank or math.min(rank, self.secured), left + 8, top + 42)
  end
  View.text_centred(("The others drop to rank %d"):format(self.secured), MIDDLE, 123, gfx.COLOR_LIGHT_GRAY)
  View.text_centred(("No hit can take rank %d now"):format(self.secured), MIDDLE, 134, gfx.COLOR_WHITE)
  local who = self.number and ("Player %d: l"):format(self.number) or "L"
  View.text_centred(("%seft / right, then %s"):format(who, button), MIDDLE, 147, gfx.COLOR_YELLOW)
end

return Keep
