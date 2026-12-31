-- Where the CPU Partner expects the Ghost to slide next, from what the screen shows of it: it goes along a row or a
-- column, pauses, and then makes for whoever is nearest. Times are in seconds from now.

local Forms = require("src.forms")
local Tuning = require("src.tuning")

local Foresight = {}
Foresight.__index = Foresight

local TOUCH = 0.8 -- cells between the Ghost and the middle of a cell of a body, when they touch or nearly do
local FAR_AHEAD = 5 -- seconds. Beyond that it is anyone's guess
local NEVER = math.huge

-- Which cell of a Form is its Pivot, by how many it has.
local PIVOTS = {}
for size = Forms.DOT, Forms.SQUARE do
  local cells = Forms.cells(size, 0, 0, 0)
  for i, cell in ipairs(cells) do
    if cell.x == 0 and cell.y == 0 then PIVOTS[#cells] = i end
  end
end

local function pause_after(slides)
  return math.max(Tuning.ghost_shortest_pause, Tuning.ghost_pause - Tuning.ghost_pause_cut * slides)
end

local function speed_of(slides) return Tuning.ghost_speed + Tuning.ghost_speed_up * math.max(0, slides - 1) end

local function distance(x1, y1, x2, y2) return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2) end

-- A slide from (x, y), begun at `start`, with the pause after it until `finish`.
local function slide(x, y, to_x, to_y, start, slides)
  local length = math.abs(to_x - x) + math.abs(to_y - y)
  local stop = start + length / speed_of(slides)
  return {
    x = x, y = y, to_x = to_x, to_y = to_y, dx = util.sign(to_x - x), dy = util.sign(to_y - y), length = length,
    start = start, speed = speed_of(slides), slides = slides, finish = math.max(0, stop + pause_after(slides)),
  }
end

-- What it is doing now counts as a slide too, of no length if it pauses.
function Foresight.new(view)
  local ghost, foresight = view.ghost, setmetatable({ partner = view.partner, stops = {} }, Foresight)
  if not ghost then return foresight end
  if ghost.mood == "sliding" then
    foresight.now = slide(ghost.x, ghost.y, ghost.to_x, ghost.to_y, -view.age, ghost.slides)
  else
    foresight.now = slide(ghost.x, ghost.y, ghost.x, ghost.y, -view.age - ghost.mood_age, ghost.slides)
  end
  return foresight
end

-- When that slide, or the pause after it, comes to one of these cells between the times `from` and `to`, or NEVER.
local function meets(leg, cells, from, to)
  local soonest = NEVER
  for _, cell in ipairs(cells) do
    local cx, cy = cell.x - 0.5 - leg.x, cell.y - 0.5 - leg.y
    local along = cx * leg.dx + cy * leg.dy -- how far along the slide the cell is...
    local beside = leg.length == 0 and distance(0, 0, cx, cy) or leg.dx ~= 0 and math.abs(cy) or math.abs(cx)
    if beside < TOUCH and along > -TOUCH and along < leg.length + TOUCH then
      local first, last = leg.start + (along - TOUCH) / leg.speed, leg.start + (along + TOUCH) / leg.speed
      if along + TOUCH >= leg.length then last = leg.finish end -- ...and it stays near its end for the pause
      local time = math.max(first, leg.start, from)
      if time < math.min(last, to) then soonest = math.min(soonest, time) end
    end
  end
  return soonest
end

-- Where it will aim from (x, y): at the Pivot of whoever has their middle nearest.
local function aim(foresight, x, y, cells)
  local partner, sx, sy = foresight.partner, 0, 0
  for _, cell in ipairs(cells) do sx, sy = sx + cell.x - 0.5, sy + cell.y - 0.5 end
  local mine = distance(x, y, sx / #cells, sy / #cells)
  if not partner.is_out and distance(x, y, partner.centre_x, partner.centre_y) < mine then
    return partner.x - 0.5, partner.y - 0.5
  end
  local pivot = cells[PIVOTS[#cells]]
  return pivot.x - 0.5, pivot.y - 0.5
end

-- The seconds until it touches a body that is on the `cells` of each of these `stops` from the time `at` on, until it
-- goes on to the next one, or math.huge if that is far off. It follows wherever the body goes.
local function follow(foresight, stops)
  local leg = foresight.now
  while leg and leg.start < FAR_AHEAD do
    local aimed_at = stops[1].cells
    for i, stop in ipairs(stops) do
      if stop.at >= leg.finish then break end
      aimed_at = stop.cells
      local to = stops[i + 1] and stops[i + 1].at or NEVER
      local seconds = to > leg.start and meets(leg, stop.cells, stop.at, to) or NEVER
      if seconds < NEVER then return seconds end
    end
    local x, y = aim(foresight, leg.to_x, leg.to_y, aimed_at)
    if math.abs(x - leg.to_x) >= math.abs(y - leg.to_y) then y = leg.to_y else x = leg.to_x end
    leg = slide(leg.to_x, leg.to_y, x, y, leg.finish, leg.slides + 1)
  end
  return NEVER
end

-- The same for a body that stays on these cells.
function Foresight:seconds(cells)
  return follow(self, { { at = 0, cells = cells } })
end

-- The stops of a body on its way to that `spot`. Those of the way to each spot are kept, as many share one.
local function stops_to(foresight, spot)
  local stops = foresight.stops[spot]
  if stops then return stops end
  stops = spot.before and { table.unpack(stops_to(foresight, spot.before)) } or {}
  table.insert(stops, { at = spot.seconds, cells = spot:cells() })
  foresight.stops[spot] = stops
  return stops
end

-- The same for one that goes to that `spot` now, and stays there.
function Foresight:seconds_to(spot)
  if not self.now then return NEVER end
  return follow(self, stops_to(self, spot))
end

-- The spots it goes over until it pauses next, one for each cell.
function Foresight:trail()
  local leg, trail = self.now, {}
  if not leg then return trail end
  local done = math.min(leg.length, math.max(0, -leg.start * leg.speed))
  while done < leg.length do
    table.insert(trail, { x = leg.x + leg.dx * done, y = leg.y + leg.dy * done })
    done = done + 1
  end
  table.insert(trail, { x = leg.to_x, y = leg.to_y })
  return trail
end

return Foresight
