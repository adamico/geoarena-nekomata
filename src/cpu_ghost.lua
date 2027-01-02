-- Where the CPU Partner expects the Ghosts to slide next, from what the screen shows of them: each goes along a row or
-- a column, pauses, and then makes for the player it is after. Times are in seconds from now.

local Cells = require("src.cells")
local Forms = require("src.forms")
local Ghost = require("src.ghost")

local Foresight = {} -- of all Ghosts, each with a Track
Foresight.__index = Foresight

local Track = {} -- of one Ghost
Track.__index = Track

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

-- A slide from (x, y), begun at `start`, with the pause after it until `finish`.
local function slide(x, y, to_x, to_y, start, slides)
  local length, speed = math.abs(to_x - x) + math.abs(to_y - y), Ghost.speed(slides)
  local stop = start + length / speed
  return {
    x = x, y = y, to_x = to_x, to_y = to_y, dx = util.sign(to_x - x), dy = util.sign(to_y - y), length = length,
    start = start, speed = speed, slides = slides, finish = math.max(0, stop + Ghost.pause(slides)),
  }
end

-- What it is doing now counts as a slide too, of no length if it pauses.
function Track.new(view, ghost)
  local track = setmetatable({ partner = not ghost.is_after_me and view.partner or nil, arrivals = {} }, Track)
  if ghost.mood == "sliding" then
    track.now = slide(ghost.x, ghost.y, ghost.to_x, ghost.to_y, -view.age, ghost.slides)
  else
    track.now = slide(ghost.x, ghost.y, ghost.x, ghost.y, -view.age - ghost.mood_age, ghost.slides)
  end
  return track
end

-- When that slide, or the pause after it, comes to one of these cells between the times `from` and `to`, or NEVER.
local function meets(leg, cells, from, to)
  local soonest = NEVER
  for _, cell in ipairs(cells) do
    local cx, cy = cell.x - 0.5 - leg.x, cell.y - 0.5 - leg.y
    local along = cx * leg.dx + cy * leg.dy -- how far along the slide the cell is...
    local beside = leg.length == 0 and Cells.distance(0, 0, cx, cy) or leg.dx ~= 0 and math.abs(cy) or math.abs(cx)
    if beside < TOUCH and along > -TOUCH and along < leg.length + TOUCH then
      local first, last = leg.start + (along - TOUCH) / leg.speed, leg.start + (along + TOUCH) / leg.speed
      if along + TOUCH >= leg.length then last = leg.finish end -- ...and it stays near its end for the pause
      local time = math.max(first, leg.start, from)
      if time < math.min(last, to) then soonest = math.min(soonest, time) end
    end
  end
  return soonest
end

-- Where it will aim: at the Pivot of whom it is after. Nobody knows where the Partner goes next.
local function aim(track, cells)
  local partner = track.partner
  if partner then return partner.x - 0.5, partner.y - 0.5 end
  local pivot = cells[PIVOTS[#cells]]
  return pivot.x - 0.5, pivot.y - 0.5
end

-- Follow it from `leg` on while a body is on these `cells`, between the times `from` and `to`. It aims at the body
-- each time it pauses. Returns the slide it is in at the end, or nil if that is far off, and the seconds
-- until it touches the body, or NEVER.
local function follow(track, leg, cells, from, to)
  while leg do
    local seconds = to > leg.start and meets(leg, cells, from, to) or NEVER
    if seconds < NEVER then return nil, seconds end
    if leg.finish > to then return leg, NEVER end
    local x, y = aim(track, cells)
    x, y = Ghost.slide_end(leg.to_x, leg.to_y, x, y)
    leg = leg.finish < FAR_AHEAD and slide(leg.to_x, leg.to_y, x, y, leg.finish, leg.slides + 1) or nil
  end
  return nil, NEVER
end

-- The seconds until it touches a body that stays on these `cells`, or math.huge if that is far off.
function Track:seconds(cells)
  local _, seconds = follow(self, self.now, cells, 0, NEVER)
  return seconds
end

-- What `follow` says for a body that gets to that `spot` now. Many ways share their first steps, so it is
-- worked out once for each spot.
local function arrival(track, spot)
  if not spot.before then return track.now, NEVER end
  local known = track.arrivals[spot]
  if not known then
    local leg, seconds = arrival(track, spot.before)
    if leg then leg, seconds = follow(track, leg, spot.before:cells(), spot.before.seconds, spot.seconds) end
    known = { leg = leg, seconds = seconds }
    track.arrivals[spot] = known
  end
  return known.leg, known.seconds
end

-- The same as Track:seconds for one that goes to that `spot` now, and stays there. It looks no further ahead
-- than `limit`, if there is one: what comes later is as good as never.
function Track:seconds_to(spot, limit)
  local leg, seconds = arrival(self, spot)
  if not leg then return seconds end
  leg, seconds = follow(self, leg, spot:cells(), spot.seconds, limit or NEVER)
  return seconds
end

-- The spots it goes over until it pauses next, one for each cell.
function Track:trail()
  local leg, trail = self.now, {}
  local done = math.min(leg.length, math.max(0, -leg.start * leg.speed))
  while done < leg.length do
    table.insert(trail, { x = leg.x + leg.dx * done, y = leg.y + leg.dy * done })
    done = done + 1
  end
  table.insert(trail, { x = leg.to_x, y = leg.to_y })
  return trail
end

function Foresight.new(view)
  local foresight = setmetatable({ tracks = {} }, Foresight)
  for i, ghost in ipairs(view.ghosts) do foresight.tracks[i] = Track.new(view, ghost) end
  return foresight
end

-- The same as for a Track, of the Ghost that touches the body first.
function Foresight:seconds(cells)
  local soonest = NEVER
  for _, track in ipairs(self.tracks) do soonest = math.min(soonest, track:seconds(cells)) end
  return soonest
end

function Foresight:seconds_to(spot, limit)
  local soonest = NEVER
  for _, track in ipairs(self.tracks) do soonest = math.min(soonest, track:seconds_to(spot, limit)) end
  return soonest
end

-- The spots they go over until each pauses next.
function Foresight:trail()
  local trail = {}
  for _, track in ipairs(self.tracks) do
    for _, spot in ipairs(track:trail()) do table.insert(trail, spot) end
  end
  return trail
end

return Foresight
