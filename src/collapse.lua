-- The Collapse: a patch of floor that shakes, falls, and comes back later. This decides
-- which patch and when. What it does to you and to Monsters is in round.lua, and a patch
-- that has fallen is a kind of Cell in board.lua.
--
-- Each one is a "fall": its `patch` { x, y, w, h }, its `mood`, "shaking" and then "gone",
-- and the seconds `left` of that. The ordinary one, of which there is one at a time, is kept
-- in the Collapse itself. An Exploder's comes on top of it, in `others`, with that Monster as
-- its `owner`. So does the bridge that falls under the Gatekeeper. Patches can overlap: a Cell
-- is back once no patch over it is gone.
--
-- What a Boss holds up doesn't fall before it is gone from there: see `holds` in boss.lua. Those
-- who ask what may fall give `is_held(patch)` along if there is one.

local Patch = require("src.patch")
local Tuning = require("src.tuning")

local Collapse = {}
Collapse.__index = Collapse

local RETRY = 1 -- seconds until it looks again, when no patch may fall

-- Every patch inside a hall, except those with a cell that a player starts on.
local function hall_patches(halls, starts)
  local patches, w, h = {}, Tuning.collapse_columns, Tuning.collapse_rows
  for _, hall in ipairs(halls) do
    for y = hall.y, hall.y + hall.h - h do
      for x = hall.x, hall.x + hall.w - w do
        local patch = { x = x, y = y, w = w, h = h }
        if not Patch.covers_any(patch, starts) then table.insert(patches, patch) end
      end
    end
  end
  return patches
end

local function time_to_next()
  return util.lerp(Tuning.collapse_interval[1], Tuning.collapse_interval[2], math.random())
end

-- What can fall is the `collapse` of the Board: see world_2.lua. `starts` has the cell { x, y }
-- each player starts on.
function Collapse.new(board, starts)
  return setmetatable({
    board = board,
    starts = starts,
    bridges = board.collapse.bridges,
    halls = hall_patches(board.collapse.halls, starts),
    wait = time_to_next(), -- until the next ordinary patch shakes
    patch = nil, -- these three are the ordinary fall
    mood = "still", -- when there is none
    left = 0,
    others = {},
    bridges_stay = board.collapse.bridges_stay, -- for the ordinary Collapse
  }, Collapse)
end

-- All that shakes or is gone right now.
function Collapse:falls()
  local falls = { table.unpack(self.others) }
  if self.mood ~= "still" then table.insert(falls, 1, self) end
  return falls
end

-- The first fall of that mood over the cell, the one with the least time left, or nil.
function Collapse:fall_at(x, y, mood)
  local first
  for _, fall in ipairs(self:falls()) do
    if fall.mood == mood and Patch.covers(fall.patch, x, y) and not (first and first.left <= fall.left) then first = fall end
  end
  return first
end

-- Can you get from any of these cells to any other? `open` is by cell index, and is used up. An Exploder asks this
-- for every spot it may go to, so it does without calls.
local function is_one_piece(board, open)
  local start, cols = next(open), board.cols
  if not start then return true end
  local queue, count, place = { start }, 1, 1
  open[start] = nil
  while place <= count do
    local i = queue[place]
    place = place + 1
    local column = (i - 1) % cols
    local left, right = column > 0 and i - 1 or i, column < cols - 1 and i + 1 or i
    for side = 1, 4 do
      local to = side == 1 and left or side == 2 and right or side == 3 and i - cols or i + cols
      if open[to] then
        open[to] = nil
        count = count + 1
        queue[count] = to
      end
    end
  end
  return next(open) == nil
end

-- The floor by cell index, `margin` cells away from the edge, without these patches.
local function floor_without(board, patches, margin)
  local open = {}
  for y = 1 + margin, board.rows - margin do
    for x = 1 + margin, board.cols - margin do
      local i = board:index(x, y)
      if not board.pits[i] then open[i] = true end
    end
  end
  for _, patch in ipairs(patches) do
    for _, cell in ipairs(Patch.cells(patch)) do
      if board:has(cell.x, cell.y) then open[board:index(cell.x, cell.y)] = nil end
    end
  end
  return open
end

-- Does the floor stay in one piece without `patches`, whichever of the falls from `place` on
-- are down at the same time?
local function stays_whole(board, patches, falls, place)
  local fall = falls[place]
  if fall then
    local more = { fall.patch, table.unpack(patches) }
    return stays_whole(board, patches, falls, place + 1) and stays_whole(board, more, falls, place + 1)
  end
  -- For a Dot, and for a Square, whose Pivot stays one cell away from the edge of the board.
  -- No other Form needs more room.
  return is_one_piece(board, floor_without(board, patches, 0)) and is_one_piece(board, floor_without(board, patches, 1))
end

-- If this patch takes any part of a bridge, is another bridge all there, with nothing on it
-- that shakes or is gone?
function Collapse:spares_a_bridge(patch)
  local takes_one, stands = false, false
  for _, bridge in ipairs(self.bridges) do
    local is_taken = Patch.overlaps(patch, bridge)
    takes_one = takes_one or is_taken
    for _, fall in ipairs(self:falls()) do is_taken = is_taken or Patch.overlaps(fall.patch, bridge) end
    stands = stands or not is_taken
  end
  return stands or not takes_one
end

-- May this patch fall too, whatever makes it? Not with a cell a player starts on, and only if one
-- bridge stays all there and you can still get everywhere: no gap closes off a corner, nor a
-- patch that shakes before you could leave it.
function Collapse:may_take(patch)
  return not Patch.covers_any(patch, self.starts) and self:spares_a_bridge(patch)
    and stays_whole(self.board, { patch }, self:falls(), 1)
end

-- The ordinary Collapse takes that patch.
function Collapse:shake(patch)
  self.patch, self.mood, self.left = patch, "shaking", Tuning.collapse_warning
end

-- Another one, with its own `warning` in seconds. Returns the fall, or nil if it may not.
function Collapse:shake_for(owner, patch, warning)
  if not self:may_take(patch) then return nil end
  local fall = { patch = patch, mood = "shaking", left = warning, owner = owner }
  table.insert(self.others, fall)
  return fall
end

-- What is still shaking because of that Monster stays where it is.
function Collapse:call_off(owner)
  for i = #self.others, 1, -1 do
    local fall = self.others[i]
    if fall.owner == owner and fall.mood == "shaking" then table.remove(self.others, i) end
  end
end

-- This patch falls right now, whatever it cuts off: the only one that doesn't ask. What
-- shakes and would cut off more, or break the other bridge, stays where it is. Returns the fall.
function Collapse:drop(patch)
  local fall = { patch = patch, mood = "gone", left = Tuning.collapse_gone }
  table.insert(self.others, fall)
  for _, other in ipairs(self:falls()) do
    local may_go_on = other.mood ~= "shaking"
      or self:spares_a_bridge(other.patch) and stays_whole(self.board, { patch, other.patch }, self:falls(), 1)
    if not may_go_on then self:cancel(other) end
  end
  return fall
end

-- What was only shaking stays. An Exploder sees by the mood of its fall that it has to go on.
function Collapse:cancel(fall)
  fall.mood = "still"
  for i = #self.others, 1, -1 do
    if self.others[i] == fall then table.remove(self.others, i) end
  end
end

-- From now on nothing falls any more, and what is gone comes back.
function Collapse:settle()
  self.wait = math.huge
  for _, fall in ipairs(self:falls()) do
    if fall.mood == "shaking" then self:cancel(fall) end
  end
end

-- One of `patches` that may fall, or nil.
function Collapse:pick_from(patches, is_held)
  local left = { table.unpack(patches) }
  while #left > 0 do
    local patch = table.remove(left, math.random(#left))
    if self:may_take(patch) and not (is_held and is_held(patch)) then return patch end
  end
end

function Collapse:pick(is_held)
  if self.bridges_stay then return self:pick_from(self.halls, is_held) end
  local first, second = self.halls, self.bridges
  if math.random() < Tuning.collapse_bridge_chance then first, second = second, first end
  return self:pick_from(first, is_held) or self:pick_from(second, is_held)
end

-- The cells of a patch that is back, without those that another one still holds down.
function Collapse:cells_back(fall)
  local cells = {}
  for _, cell in ipairs(Patch.cells(fall.patch)) do
    if not self:fall_at(cell.x, cell.y, "gone") then table.insert(cells, cell) end
  end
  return cells
end

-- Lets `dt` go by for one fall. Returns the change it brings, or nil.
function Collapse:advance(fall, dt, is_held)
  fall.left = fall.left - dt
  if fall.left > 0 then return nil end
  if fall.mood == "shaking" then
    if is_held and is_held(fall.patch) then -- it shakes on
      fall.left = 0
      return nil
    end
    fall.mood, fall.left = "gone", Tuning.collapse_gone
    return { name = "collapsed", fall = fall, cells = Patch.cells(fall.patch) }
  end
  fall.mood = "still"
  return { name = "restored", fall = fall, cells = self:cells_back(fall) }
end

-- Returns what has just happened, in order. Each change has the `fall`, its `cells` and a
-- `name`: "shook" as an ordinary patch starts to shake, "collapsed" as one falls, "restored"
-- as it comes back.
function Collapse:update(dt, is_held)
  local changes = {}
  self.wait = self.wait - dt
  for _, fall in ipairs(self:falls()) do
    local change = self:advance(fall, dt, is_held)
    if change then table.insert(changes, change) end
  end
  for i = #self.others, 1, -1 do
    if self.others[i].mood == "still" then table.remove(self.others, i) end
  end
  if self.mood == "still" and self.wait <= 0 then
    local patch = self:pick(is_held)
    self.wait = patch and time_to_next() or RETRY
    if patch then
      self:shake(patch)
      table.insert(changes, { name = "shook", fall = self, cells = Patch.cells(self.patch) })
    end
  end
  return changes
end

return Collapse
