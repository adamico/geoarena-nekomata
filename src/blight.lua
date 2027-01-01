-- The Hearts, and the Blight that spreads from them over your Ground. This decides where and
-- when. What Blight does to you and to Monsters is in round.lua, and which Cells it has taken
-- is in board.lua.
--
-- They come by themselves, or the Rival leaves them. There is one Heart at a time, in `heart`: its Cell { x, y }, its `mood`, "warning" and then
-- "beating", the seconds `left` of that, the `pace`: from one cell it takes to the next, and the seconds it has to `wait` for that.

local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Blight = {}
Blight.__index = Blight

local RETRY = 1 -- seconds until it looks again, when no Heart may come
local STRAY = 1.5 -- cells, by which it doesn't always take the nearest first: its edge gets ragged

-- The more you own, the sooner.
local function time_to_next(share)
  for _, step in ipairs(Tuning.heart_interval) do
    if share < step.below then return util.lerp(step[1], step[2], math.random()) end
  end
end

-- `starts` has the cell { x, y } each player starts on: it never takes those.
function Blight.new(board, starts)
  return setmetatable({
    board = board,
    starts = starts,
    wait = 0, -- until the next Heart, once you own enough. Nil just after one is gone
    heart = nil,
  }, Blight)
end

-- May that cell become Blight, whether it is free or yours? `is_held(x, y)` says if a body
-- or a Blighter is on it.
function Blight:may_cover(x, y, is_held)
  local board = self.board
  for _, start in ipairs(self.starts) do
    if start.x == x and start.y == y then return false end
  end
  local is_found_door = board:is_door_found() and board.door.x == x and board.door.y == y
  return board:has_floor(x, y) and not board:is_blight(x, y) and not is_found_door
    and not is_held(x, y)
end

-- May a Heart take that cell of your ground?
function Blight:may_take(x, y, is_held)
  return self.board:owns(x, y) and self:may_cover(x, y, is_held)
end

-- The cells it may take that have a cell beside them that passes `test(x, y)`.
function Blight:cells_beside(test, is_held)
  local cells = {}
  for y = 1, self.board.rows do
    for x = 1, self.board.cols do
      if self:may_take(x, y, is_held) then
        for _, side in ipairs(Walker.SIDES) do
          if test(x + side[1], y + side[2]) then
            table.insert(cells, { x = x, y = y })
            break
          end
        end
      end
    end
  end
  return cells
end

-- A Heart is about to come there.
function Blight:warn_at(x, y)
  self.heart = { x = x, y = y, mood = "warning", left = Tuning.heart_warning }
end

-- A Heart comes there now. Without a `pace` it is as fast as those that come by themselves.
function Blight:beat_at(x, y, pace)
  pace = pace or Tuning.blight_pace
  self.heart = { x = x, y = y, mood = "beating", left = Tuning.heart_time, pace = pace, wait = pace }
  self.board:blight(x, y, self.heart)
end

-- Its time is over, or it was purged.
function Blight:lose_heart()
  self.heart = nil
  self.wait = nil -- not known before a Purge has given your ground back
end

-- You have captured these cells. If the Heart was under one of them it is gone, and this
-- returns it.
function Blight:purge(captured)
  local heart = self.heart
  if not heart or heart.mood ~= "beating" then return nil end
  for _, cell in ipairs(captured) do
    if cell.x == heart.x and cell.y == heart.y then
      self:lose_heart()
      return heart
    end
  end
end

-- The next cell it takes: one of those beside its Blight, near the Heart. Nil if there is none.
function Blight:next_cell(is_held)
  local board, heart = self.board, self.heart
  local cells = self:cells_beside(function(x, y) return board:blight_taker(x, y) == heart end, is_held)
  local nearest, best = math.huge, nil
  for _, cell in ipairs(cells) do
    local distance = util.vec_dist(cell, heart) + STRAY * math.random()
    if distance < nearest then nearest, best = distance, cell end
  end
  return best
end

function Blight:look_for_place(dt, is_held)
  if not self.board.hearts then return nil end -- a Boss brings them
  self.wait = (self.wait or time_to_next(self.board:share())) - dt
  if self.wait > 0 or self.board.owned_count < Tuning.heart_ground then return nil end
  local board = self.board
  local cells = self:cells_beside(function(x, y) return board:has_floor(x, y) and not board:owns(x, y) end, is_held)
  if #cells == 0 then
    self.wait = RETRY
    return nil
  end
  local cell = cells[math.random(#cells)]
  self:warn_at(cell.x, cell.y)
  return { name = "heart_warned", x = cell.x, y = cell.y }
end

-- Returns what has just happened, or nil: a `name` and the cell { x, y }. The names are
-- "heart_warned", "heart_came", "blighted" as it takes one more cell, and "withered".
function Blight:update(dt, is_held)
  local heart = self.heart
  if not heart then return self:look_for_place(dt, is_held) end
  heart.left = heart.left - dt
  if heart.mood == "warning" then
    if heart.left > 0 then return nil end
    if not self.board:owns(heart.x, heart.y) then
      self:lose_heart() -- a Blighter was faster
      return nil
    end
    if not self:may_take(heart.x, heart.y, is_held) then
      heart.left = 0 -- it waits until whoever is there steps off
      return nil
    end
    self:beat_at(heart.x, heart.y)
    return { name = "heart_came", x = heart.x, y = heart.y }
  end
  if heart.left <= 0 then
    self:lose_heart()
    return { name = "withered", x = heart.x, y = heart.y }
  end
  heart.wait = heart.wait - dt
  if heart.wait > 0 then return nil end
  heart.wait = heart.wait + heart.pace
  local cell = self:next_cell(is_held)
  if not cell then return nil end
  self.board:blight(cell.x, cell.y, heart)
  return { name = "blighted", x = cell.x, y = cell.y }
end

return Blight
