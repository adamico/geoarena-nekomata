-- How soon something could hurt a body, as far as the CPU Partner can tell from its view.
-- Everything here is measured from now: what it sees is a little old, so it thinks ahead that far, as
-- a person does.

local Cells = require("src.cells")
local Foresight = require("src.cpu_ghost")
local Stomp = require("src.cpu_stomp")
local Tuning = require("src.tuning")

local Dangers = {}
Dangers.__index = Dangers

-- Cells between a Monster and the middle of a cell of a body, when they touch: a little more, to be sure.
Dangers.TOUCH = 0.5 - Tuning.body_inset + Tuning.monster_radius + 0.05
-- Moods of a Monster that is after somebody, up to the end of its dash.
Dangers.CHASING = { angry = true, lining_up = true, aiming = true, dashing = true }

local TOUCH = Dangers.TOUCH
local NEAR = 1.5 -- cells. This close to a Monster it is best not to be, whatever it is doing
local LINE_COST, TOUCH_COST, NEAR_COST, SIGHT_COST = 60, 60, 12, 2 -- on the way: a step costs 6
local AHEAD = math.cos(math.rad(Tuning.dasher_view / 2 + 5)) -- what a Monster faces, a little wider than it sees
local ALERT = { angry = true, curious = true } -- moods of a Hunter that comes closer
local APPROACHING = { angry = true, lining_up = true } -- moods of one that has its Prey and still turns with it
local ONE_STEP = 1.5 -- cells. From so close it can be there with its next step
local NEVER = math.huge

-- The cells a Dasher will rush over, with the seconds until it is there. Those it has passed are left out.
local function add_line(dangers, monster)
  local view = dangers.view
  local dx, dy = util.round(math.cos(monster.angle)), util.round(math.sin(monster.angle))
  local x, y = math.floor(monster.x) + 1, math.floor(monster.y) + 1
  local start = -view.age
  if monster.mood == "aiming" then start = start + math.max(0, Tuning.dasher_warning - monster.mood_age) end
  local steps = 0
  while view:has_floor(x, y) do
    local seconds, i = start + steps / Tuning.dasher_dash_speed, view:index(x, y)
    if seconds > -0.1 then
      dangers.line[i] = math.min(dangers.line[i] or NEVER, math.max(0, seconds))
      dangers.costs[i] = LINE_COST
    end
    x, y, steps = x + dx, y + dy, steps + 1
  end
end

-- Around the spot (x, y): `cost(distance)` for each cell.
local function add_costs(dangers, costs, x, y, reach, cost)
  local view = dangers.view
  for cy = math.max(1, math.floor(y - reach)), math.min(view.rows, math.ceil(y + reach) + 1) do
    for cx = math.max(1, math.floor(x - reach)), math.min(view.cols, math.ceil(x + reach) + 1) do
      local distance = Cells.distance(cx - 0.5, cy - 0.5, x, y)
      if distance <= reach then
        local i = view:index(cx, cy)
        costs[i] = math.max(costs[i] or 0, cost(distance))
      end
    end
  end
end

-- Where that Monster is by now, if it goes on as it did.
local function by_now(view, monster)
  local ahead = {}
  for key, value in pairs(monster) do ahead[key] = value end
  ahead.x = util.clamp(monster.x + monster.vx * view.age, 0, view.cols)
  ahead.y = util.clamp(monster.y + monster.vy * view.age, 0, view.rows)
  return ahead
end

function Dangers.new(view, me)
  local dangers = setmetatable({
    view = view,
    me = me,
    monsters = {}, -- those of the view that can hurt somebody, where they should be by now
    known = {}, -- by the Noise and the cell index: { seconds, by }, as cell_seconds says
    line = {}, -- cell index -> seconds until a Dasher that aims or dashes is there
    costs = {}, -- cell index -> how bad it is to walk there, unless the whole body is on Ground
    ghost = Foresight.new(view),
    ghost_costs = {}, -- the same for the Ghost, also on Ground
    stomp = Stomp.new(view, me), -- what the Stomper does, or nil if there is none
  }, Dangers)
  for _, seen in ipairs(view.monsters) do
    if not seen.is_harmless then
      local monster = by_now(view, seen)
      table.insert(dangers.monsters, monster)
      local reach = monster.kind == "hunter" and Tuning.hunter_sight or NEAR
      monster.is_after_partner = APPROACHING[monster.mood] and dangers:is_after_partner(monster)
      local is_coming = ALERT[monster.mood] and not monster.is_after_partner
      add_costs(dangers, dangers.costs, monster.x, monster.y, reach, function(distance)
        return distance < TOUCH + 0.3 and TOUCH_COST or (distance <= NEAR or is_coming) and NEAR_COST or SIGHT_COST
      end)
      if monster.mood == "aiming" or monster.mood == "dashing" then add_line(dangers, seen) end
    end
  end
  for _, warning in ipairs(view.warnings) do
    add_costs(dangers, dangers.costs, warning.x, warning.y, NEAR, function() return NEAR_COST end)
  end
  for _, spot in ipairs(dangers.ghost:trail()) do
    add_costs(dangers, dangers.ghost_costs, spot.x, spot.y, NEAR, function(distance)
      return distance <= TOUCH + 0.2 and TOUCH_COST or NEAR_COST
    end)
  end
  return dangers
end

local function distance_to(cell, x, y)
  return Cells.distance(cell.x - 0.5, cell.y - 0.5, x, y)
end

local function nearest_distance(cells, x, y)
  local nearest = NEVER
  for _, cell in ipairs(cells) do nearest = math.min(nearest, distance_to(cell, x, y)) end
  return nearest
end

-- Does that Monster face this cell?
local function faces(monster, cell)
  local dx, dy = cell.x - 0.5 - monster.x, cell.y - 0.5 - monster.y
  return dx * math.cos(monster.angle) + dy * math.sin(monster.angle) >= math.sqrt(dx * dx + dy * dy) * AHEAD
end

local function faces_any(monster, cells)
  for _, cell in ipairs(cells) do
    if faces(monster, cell) then return true end
  end
  return false
end

-- Is that `monster` of the view after the Partner, and not after the CPU, as far as one can tell? It is if
-- it faces them and they are the nearer, or the only one it faces.
function Dangers:is_after_partner(monster)
  local partner, me = self.view.partner, self.me
  if partner.is_out or not faces_any(monster, partner.cells) then return false end
  return not faces_any(monster, me.cells)
    or nearest_distance(partner.cells, monster.x, monster.y) < nearest_distance(me.cells, monster.x, monster.y)
end

-- When a Hunter could be on that cell: only once it sees somebody there, hears them or comes already.
local function hunter_seconds(dangers, hunter, cell, noise)
  local distance = distance_to(cell, hunter.x, hunter.y)
  local reach = math.max(Tuning.hunter_sight + 0.5, noise)
  if hunter.is_after_partner then reach = NEAR end
  if distance > reach then return NEVER end
  return math.max(0, (distance - TOUCH) / dangers.view.hunter_speed)
end

-- When a Dasher so close by could step on that cell, whatever it is doing. One that aims or dashes only leaves
-- along its line.
local function step_seconds(dangers, dasher, distance)
  if distance > ONE_STEP then return NEVER end
  if dasher.mood == "aiming" or dasher.mood == "dashing" then return distance <= TOUCH and 0 or NEVER end
  local rest = dasher.mood == "resting" and math.max(0, Tuning.dasher_rest - dasher.mood_age - dangers.view.age) or 0
  return rest + math.max(0, distance - TOUCH) / Tuning.dasher_speed
end

-- When a Dasher could be there: by a step, or once it has noticed somebody there, lined up and aimed.
local function dasher_seconds(dangers, dasher, cell, noise)
  local distance = distance_to(cell, dasher.x, dasher.y)
  local step = step_seconds(dangers, dasher, distance)
  if step < NEVER or dasher.is_after_partner then return step end
  if dasher.mood == "resting" or dasher.mood == "aiming" or dasher.mood == "dashing" then return NEVER end
  local seen = distance <= Tuning.dasher_sight and faces(dasher, cell)
  if not seen and distance > noise and dasher.mood ~= "lining_up" then return NEVER end
  local steps = math.min(math.abs(cell.x - 0.5 - dasher.x), math.abs(cell.y - 0.5 - dasher.y))
  local wait = steps / Tuning.dasher_speed + Tuning.dasher_warning + distance / Tuning.dasher_dash_speed
  return math.max(0, wait - dangers.view.age)
end

-- The same as Dangers:seconds for a single cell that isn't Ground, without the Ghost.
local function cell_seconds(dangers, cell, noise)
  local view, i = dangers.view, dangers.view:index(cell.x, cell.y)
  local soonest, cause = NEVER, nil
  local function add(seconds, by)
    if seconds < soonest then soonest, cause = seconds, by end
  end
  add(dangers.line[i] or NEVER, "line")
  for _, monster in ipairs(dangers.monsters) do
    if monster.kind == "hunter" then add(hunter_seconds(dangers, monster, cell, noise), "hunter") end
    if monster.kind == "dasher" then add(dasher_seconds(dangers, monster, cell, noise), "dasher") end
  end
  for _, warning in ipairs(view.warnings) do
    if distance_to(cell, warning.x, warning.y) < NEAR then add(warning.left, "warning") end
  end
  return soonest, cause
end

-- The seconds until a Monster could be on one of these `cells`, and what it is.
local function arrival_seconds(dangers, cells, noise)
  local soonest, cause = NEVER, nil
  -- Many bodies are tried on the same cells, so what comes to each is kept.
  dangers.known[noise] = dangers.known[noise] or {}
  local known = dangers.known[noise]
  for _, cell in ipairs(cells) do
    local i = dangers.view:index(cell.x, cell.y)
    if not known[i] then
      local seconds, by = cell_seconds(dangers, cell, noise)
      known[i] = { seconds = seconds, by = by }
    end
    if known[i].seconds < soonest then soonest, cause = known[i].seconds, known[i].by end
  end
  return soonest, cause
end

-- The seconds until a Monster could hurt a body that stays on these `cells`, and what it is.
local function monster_seconds(dangers, cells, noise)
  if dangers.view:is_all_ground(cells) then return NEVER, nil end
  return arrival_seconds(dangers, cells, noise)
end

-- The seconds until something could hurt a body that stays on these `cells`, math.huge if nothing will.
-- With `noise`, it is a Capture that can be heard that far. The second value is what comes first: "ghost",
-- "hunter", "dasher", "warning", or "line" where a Dasher aims or dashes already, or nil. The Stomper isn't in this.
function Dangers:seconds(cells, noise)
  local seconds, cause = monster_seconds(self, cells, noise or 0)
  local ghost = self.ghost:seconds(cells)
  if ghost < NEVER and ghost <= seconds then return ghost, "ghost" end
  return seconds, cause
end

-- The same without the Ghost.
function Dangers:seconds_beside_ghost(cells, noise)
  return monster_seconds(self, cells, noise or 0)
end

-- The seconds until a Monster could be on these `cells`, also where they are Ground: a body that is halfway onto
-- Ground isn't Safe yet.
function Dangers:seconds_halfway(cells) return arrival_seconds(self, cells, 0) end

-- How long the CPU can stay at that `spot`, if it goes there now, and still get out of the way of a Stomp and its
-- Shockwave: math.huge if it needn't. They cost a Life in any Form and also on Ground, so nobody may dare more here.
function Dangers:seconds_to_stomp(spot)
  return self.stomp and self.stomp:stays_for(spot) or NEVER
end

-- The same as Dangers:seconds for a body that goes to that `spot` now, which the Ghost follows on its way, and with
-- what Dangers:seconds_to_stomp says as "stomp". If it
-- doesn't matter when the Ghost comes after a `limit`, saying so saves a lot of time.
function Dangers:seconds_to(spot, noise, limit)
  local seconds, cause = monster_seconds(self, spot:cells(), noise or 0)
  local stomp = self:seconds_to_stomp(spot)
  if stomp < seconds then seconds, cause = stomp, "stomp" end
  local ghost = self.ghost:seconds_to(spot, math.min(seconds, limit or NEVER) + 1e-6)
  if ghost < NEVER and ghost <= seconds then return ghost, "ghost" end
  return seconds, cause
end

return Dangers
