-- The Collapse: a patch of floor that shakes, falls, and comes back later, one at a time.
-- This decides which patch and when. What it does to you and to Monsters is in round.lua,
-- and a patch that has fallen is a kind of Cell in board.lua.

local Tuning = require("src.tuning")

local Collapse = {}
Collapse.__index = Collapse

local function covers(patch, x, y)
  return x >= patch.x and x < patch.x + patch.w and y >= patch.y and y < patch.y + patch.h
end

local function covers_any(patch, cells)
  for _, cell in ipairs(cells) do
    if covers(patch, cell.x, cell.y) then return true end
  end
  return false
end

-- Every patch inside a hall, except those with a cell that a player starts on.
local function hall_patches(halls, starts)
  local patches, w, h = {}, Tuning.collapse_columns, Tuning.collapse_rows
  for _, hall in ipairs(halls) do
    for y = hall.y, hall.y + hall.h - h do
      for x = hall.x, hall.x + hall.w - w do
        local patch = { x = x, y = y, w = w, h = h }
        if not covers_any(patch, starts) then table.insert(patches, patch) end
      end
    end
  end
  return patches
end

local function time_to_next()
  return util.lerp(Tuning.collapse_interval[1], Tuning.collapse_interval[2], math.random())
end

-- `plan` is the `collapse` of a Board: see world_2.lua. `starts` has the cell { x, y } each
-- player starts on.
function Collapse.new(plan, starts)
  return setmetatable({
    bridges = plan.bridges,
    halls = hall_patches(plan.halls, starts),
    wait = time_to_next(), -- until the next patch shakes
    patch = nil, -- the one that shakes or is gone: { x, y, w, h }
    mood = "still", -- "shaking", then "gone"
    left = 0, -- seconds of that mood
  }, Collapse)
end

function Collapse:cells()
  local cells, patch = {}, self.patch
  for y = patch.y, patch.y + patch.h - 1 do
    for x = patch.x, patch.x + patch.w - 1 do table.insert(cells, { x = x, y = y }) end
  end
  return cells
end

-- The middle of the patch.
function Collapse:centre()
  return self.patch.x - 1 + self.patch.w / 2, self.patch.y - 1 + self.patch.h / 2
end

function Collapse:is_shaking(x, y)
  return self.mood == "shaking" and covers(self.patch, x, y)
end

function Collapse:shake(patch)
  self.patch, self.mood, self.left = patch, "shaking", Tuning.collapse_warning
end

function Collapse:pick()
  local patches = math.random() < Tuning.collapse_bridge_chance and self.bridges or self.halls
  return patches[math.random(#patches)]
end

-- Returns what has just happened, or nil: "shook" as a patch starts to shake, "collapsed"
-- as it falls, "restored" as it comes back. The patch is still there to look at.
function Collapse:update(dt)
  self.wait = self.wait - dt
  if self.mood == "still" then
    if self.wait > 0 then return nil end
    self.wait = time_to_next()
    self:shake(self:pick())
    return "shook"
  end
  self.left = self.left - dt
  if self.left > 0 then return nil end
  if self.mood == "shaking" then
    self.mood, self.left = "gone", Tuning.collapse_gone
    return "collapsed"
  end
  self.mood = "still"
  return "restored"
end

return Collapse
