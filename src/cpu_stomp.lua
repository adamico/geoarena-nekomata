-- What the Stomper does to a body, as far as the CPU Partner can tell from its view: it Stomps where its shadow is, its
-- Shockwave runs out from there over the red paths, and nobody may walk into it. Each of these costs a Life, whatever
-- the Form and the Shields are. Times are in seconds from now.
--
-- It is `cpu.dangers.stomp`, or nil while there is no Stomper on the screen, and has
--   stomp_in          seconds until the Stomp, or nil if no shadow shows
--   is_filled         will all below the shadow be Ground by then? Then there is no Shockwave, and Ground is Safe
--   seconds(cells)    until it hurts a body there
--   time_to_clear(cells, speed)   how long a body there needs to get out of its way
--   takes(x, y)       is that cell about to be lost to a Stomp?
--   stays_for(spot)   how long the CPU can stay once it is at that spot, and still get away
--   has_room(cells)   may the CPU grow onto them?
--   stops(indices, free, started, is_turn)   is that a step that it must not take? See there

local Cells = require("src.cells")
local Shockwave = require("src.shockwave")
local Tuning = require("src.tuning")

local Stomp = {}
Stomp.__index = Stomp

Stomp.IN_TIME = 0.15 -- how much before the Stomp a Capture has to be done to count

local NEVER = math.huge
local NONE = {}
local LEEWAY = 0.05 -- seconds around each danger that it keeps clear of
local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

-- Will that cell be Ground before the Stomp?
local function is_filled_in_time(stomp, cell)
  local view, me = stomp.view, stomp.me
  if view:is_ground(cell.x, cell.y) then return true end
  if not view:is_free(cell.x, cell.y) then return false end
  local is_careful = view.lives <= Tuning.cpu_careful_lives -- it doesn't count on you then
  local yours, mine = not is_careful and view:your_capture_left() or nil, me.capture_left
  local latest = stomp.stomp_in - Stomp.IN_TIME
  return yours ~= nil and yours < latest and view:is_partner_on(cell.x, cell.y)
    or mine ~= nil and mine < latest and Cells.has(me.cells, cell.x, cell.y)
end

local function is_all_filled(stomp, cells)
  for _, cell in ipairs(cells) do
    if not is_filled_in_time(stomp, cell) then return false end
  end
  return true
end

-- The cell at that index is dangerous between these times, and not before `me` can be hurt.
local function add(stomp, i, from, to)
  from = math.max(from, stomp.me.invulnerable)
  if to <= 0 or from >= to then return end
  stomp.from[i], stomp.to[i] = math.min(stomp.from[i] or NEVER, math.max(0, from)), math.max(stomp.to[i] or 0, to)
end

-- The front starts beside the Stomper in `start` seconds and goes along these `lanes`.
local function add_wave(stomp, lanes, start)
  for _, lane in ipairs(lanes) do
    for step = 1, lane.length do
      local i = stomp.view:index(lane.x + lane.dx * step, lane.y + lane.dy * step)
      add(stomp, i, start + (step - 1) / Tuning.shockwave_speed, start + step / Tuning.shockwave_speed + LEEWAY)
    end
  end
end

-- A `boss` for shockwave.lua, made from the view.
local function caster(boss)
  return {
    cells = function() return boss.cells end,
    covers = function(_, x, y) return Cells.has(boss.cells, x, y) end,
  }
end

local function add_shadow(stomp, boss)
  stomp.stomp_in = Tuning.stomper_shadow[boss.hurts + 1] - boss.place_age - stomp.view.age
  stomp.is_filled = is_all_filled(stomp, boss.cells)
  stomp.area = boss
  for _, cell in ipairs(boss.cells) do add(stomp, stomp.view:index(cell.x, cell.y), stomp.stomp_in, NEVER) end
  if not stomp.is_filled then add_wave(stomp, Shockwave.lanes_from(caster(boss)), stomp.stomp_in) end
end

-- It never hops onto a body, so only a step next to it is dangerous: by then it may have hopped there.
local function add_body(stomp, boss)
  for _, cell in ipairs(boss.cells) do
    stomp.close[stomp.view:index(cell.x, cell.y)] = true
    for _, side in ipairs(SIDES) do
      local x, y = cell.x + side[1], cell.y + side[2]
      if stomp.view:has(x, y) then stomp.close[stomp.view:index(x, y)] = true end
    end
  end
end

-- What is in the way of the Shockwave is as wide as the Stomper, whose top left cell its lanes start from.
local function area_of(wave)
  local area = { x = NEVER, y = NEVER, side = Tuning.stomper_side }
  for _, lane in ipairs(wave.lanes) do area.x, area.y = math.min(area.x, lane.x), math.min(area.y, lane.y) end
  return area
end

function Stomp.new(view, me)
  local boss, wave = view.boss, view.wave
  if not (boss and boss.kind == "stomper") then return nil end
  local stomp = setmetatable({
    view = view, me = me, stomp_in = nil, is_filled = false,
    from = {}, to = {}, -- cell index -> between which times it is dangerous there
    close = {}, -- cell index -> true, on the Stomper or right beside it while it is on the floor
    area = nil, -- { x, y, side }: a body clear of its rows and columns is out of the way of a Stomp and its Shockwave
  }, Stomp)
  if wave then
    add_wave(stomp, wave.lanes, -wave.age - view.age)
    stomp.area = area_of(wave)
  end
  if boss.place == "shadow" then add_shadow(stomp, boss) end
  if boss.place == "floor" then add_body(stomp, boss) end
  return stomp
end

-- The same as Stomp:seconds for a body that is there from `start` on.
local function seconds_from(stomp, cells, start)
  if stomp.is_filled and stomp.view:is_all_ground(cells) then return NEVER end
  local soonest = NEVER
  for _, cell in ipairs(cells) do
    local i = stomp.view:index(cell.x, cell.y)
    if stomp.from[i] and stomp.to[i] > start then soonest = math.min(soonest, stomp.from[i]) end
  end
  return soonest
end

-- The seconds until a Stomp or its Shockwave hurts a body that stays on these `cells`, or math.huge.
function Stomp:seconds(cells) return seconds_from(self, cells, 0) end

-- How far to move from `low` to `high` to get clear of `first` to `last`, on a Board of so many cells.
local function way_out(low, high, first, last, size)
  if high < first or low > last then return 0 end
  local back, on = high - first + 1, last - low + 1
  if low - back < 1 then back = NEVER end
  if high + on > size then on = NEVER end
  return math.min(back, on)
end

-- How long a body on these `cells` needs to get out of the way of the Stomp and the Shockwave, if nobody is in its way.
-- Its `speed` is the CPU's if it isn't given.
function Stomp:time_to_clear(cells, speed)
  local area, left, right, top, bottom = self.area, NEVER, -NEVER, NEVER, -NEVER
  if not area then return 0 end
  for _, cell in ipairs(cells) do
    left, right = math.min(left, cell.x), math.max(right, cell.x)
    top, bottom = math.min(top, cell.y), math.max(bottom, cell.y)
  end
  local dx = way_out(left, right, area.x, area.x + area.side - 1, self.view.cols)
  local dy = way_out(top, bottom, area.y, area.y + area.side - 1, self.view.rows)
  return (self.is_filled and math.min(dx, dy) or dx + dy) / (speed or self.me.speed)
end

-- Is that cell below the shadow?
function Stomp:takes(x, y) return self.stomp_in ~= nil and Cells.has(self.view.boss.cells, x, y) end

-- Until when the CPU can be at that `spot`, if it goes there now: math.huge if nothing comes.
function Stomp:stays_for(spot)
  local began = spot.before and spot.before.seconds - 1 / self.me.speed or 0 -- the last step, at the earliest
  local seconds = seconds_from(self, spot:cells(), math.max(0, began))
  return seconds < NEVER and seconds - self:time_to_clear(spot:cells()) - Tuning.cpu_stomp_headroom or NEVER
end

-- Would the CPU be hurt by a step or a Turn onto the cells with these `indices`, `free` of which aren't Ground? It
-- is to begin `started` seconds from now. Its body is on those cells at once, and stays there until the next step. A
-- Turn doesn't wait for the step before it to end.
function Stomp:stops(indices, free, started, is_turn)
  local ended = started + self.me.step_left + 1 / self.me.speed + LEEWAY
  if is_turn then started = started - 1 / self.me.speed end
  local close, all_from, to = free > 0 and self.close or NONE, self.from, self.to
  for n = 1, #indices do
    local i = indices[n]
    if close[i] then return true end
    local from = all_from[i]
    if from and from < ended and to[i] > started then return true end -- also if filled: it is there by then
  end
  return false
end

-- May the CPU grow onto these `cells` now? Not beside the Stomper, nor where it would have to get away again.
function Stomp:has_room(cells)
  for _, cell in ipairs(cells) do
    if self.close[self.view:index(cell.x, cell.y)] then return false end
  end
  return self:seconds(cells) == NEVER
end

return Stomp
