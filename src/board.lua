-- The floor: where there is any, which cells are yours and which are Blight, how far along each
-- capture is, which shard hides where, and the Door. Cells are addressed from 1.

local Boards = require("src.boards")
local Tuning = require("src.tuning")

local Board = {}
Board.__index = Board

Board.COLS, Board.ROWS = 18, 10

local function shuffle(list)
  for i = #list, 2, -1 do
    local j = math.random(i)
    list[i], list[j] = list[j], list[i]
  end
  return list
end

-- `starts` has the cell { x, y } each player starts on. `definition` is an entry of
-- boards.lua, the first one if it is left out.
function Board.new(starts, definition)
  definition = definition or Boards[1]
  local board = setmetatable({
    goal = definition.goal, -- nil on a board with a Boss
    boss = definition.boss,
    armor = definition.armor,
    scarce = definition.scarce,
    cells_per_shard = definition.cells_per_shard or Tuning.cells_per_shard[#starts],
    most_shards = Tuning.most_shards[#starts],
    pressure = definition.pressure,
    collapse = definition.collapse,
    hearts = definition.hearts,
    has_blight = definition.hearts or definition.blight,
    pits = {}, -- cell index -> true, where there is no floor
    fallen = {}, -- cell index -> true, while a Collapse has taken it. It still counts
    floor_count = Board.COLS * Board.ROWS,
    cols = Board.COLS,
    rows = Board.ROWS,
    owned = {}, -- cell index -> true
    owned_count = 0,
    blighted = {}, -- cell index -> { taker, age, was_yours }: what took it, how many seconds ago, and if from you
    progress = {}, -- cell index -> 0..1, only while a capture is under way
    linger = {}, -- cell index -> seconds until that progress is lost
    cracks = {}, -- cell index -> seconds until that cell can be captured again
    shards = {}, -- cell index -> true, where one is hidden
    glinted = {}, -- cell index -> true, where that one has glinted since it was hidden
    door = nil, -- { x, y }, once it can be found
    paid = {}, -- cell index -> true, once it was yours: it gives no more Points
  }, Board)
  if definition.floor then board:dig_pits(definition.floor) end
  local first_shards = definition.first_shards or Tuning.first_shards[#starts]
  for _, start in ipairs(starts) do
    board:claim(start.x, start.y)
    if not board.scarce then board:hide_first_shards(start.x, start.y, first_shards) end
  end
  return board
end

function Board:dig_pits(picture)
  for y, row in ipairs(picture) do
    for x = 1, #row do
      if row:sub(x, x) == "#" then
        self.pits[self:index(x, y)] = true
        self.floor_count = self.floor_count - 1
      end
    end
  end
end

function Board:index(x, y)
  return (y - 1) * self.cols + x
end

-- Is (x, y) inside the edge of the board? There may be no floor there.
function Board:has(x, y)
  return x >= 1 and x <= self.cols and y >= 1 and y <= self.rows
end

-- A fallen cell acts like a pit.
function Board:is_pit(x, y)
  return self:has(x, y) and not self:has_floor(x, y)
end

-- The middle of the Pit that has the cell (x, y), in cells from the top left corner. Nil if
-- that cell is no Pit.
function Board:pit_middle(x, y)
  if not self:is_pit(x, y) then return nil end
  local seen, cells = { [self:index(x, y)] = true }, { { x = x, y = y } }
  local place, sum_x, sum_y = 1, 0, 0
  while cells[place] do
    local cell = cells[place]
    place = place + 1
    sum_x, sum_y = sum_x + cell.x - 0.5, sum_y + cell.y - 0.5
    for _, side in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
      local nx, ny = cell.x + side[1], cell.y + side[2]
      if self:is_pit(nx, ny) and not seen[self:index(nx, ny)] then
        seen[self:index(nx, ny)] = true
        table.insert(cells, { x = nx, y = ny })
      end
    end
  end
  return { x = sum_x / #cells, y = sum_y / #cells }
end

function Board:has_floor(x, y)
  local i = self:index(x, y)
  return self:has(x, y) and not self.pits[i] and not self.fallen[i]
end

function Board:is_fallen(x, y)
  return self.fallen[self:index(x, y)] == true
end

function Board:has_all(cells)
  for _, cell in ipairs(cells) do
    if not self:has(cell.x, cell.y) then return false end
  end
  return true
end

-- The cell nearest to the point (px, py), which may be over a pit. With a `test(x, y)`,
-- only among those it accepts.
function Board:nearest_cell(px, py, test)
  local nearest, best_x, best_y = math.huge, nil, nil
  for y = 1, self.rows do
    for x = 1, self.cols do
      local distance = util.vec_dist({ x = x - 0.5, y = y - 0.5 }, { x = px, y = py })
      if distance < nearest and self:has_floor(x, y) and (not test or test(x, y)) then
        nearest, best_x, best_y = distance, x, y
      end
    end
  end
  return best_x, best_y
end

-- Is that cell your ground? It may have fallen: then it still counts, but it isn't solid.
function Board:owns(x, y)
  return self.owned[self:index(x, y)] == true
end

function Board:owns_all(cells)
  for _, cell in ipairs(cells) do
    if not self:owns(cell.x, cell.y) then return false end
  end
  return true
end

-- Can your ground there keep you safe?
function Board:is_solid_ground(x, y)
  return self:owns(x, y) and not self:is_fallen(x, y)
end

function Board:is_all_solid_ground(cells)
  for _, cell in ipairs(cells) do
    if not self:is_solid_ground(cell.x, cell.y) then return false end
  end
  return true
end

function Board:share()
  return self.owned_count / self.floor_count
end

function Board:is_goal_reached()
  return self.goal ~= nil and self:share() >= self.goal
end

function Board:is_cracked(x, y)
  return self.cracks[self:index(x, y)] ~= nil
end

local function is_free(board, x, y)
  return board:has_floor(x, y) and not board:owns(x, y) and not board:is_cracked(x, y)
end

-- Is there anything left to capture under these cells?
function Board:can_capture(cells)
  for _, cell in ipairs(cells) do
    if is_free(self, cell.x, cell.y) then return true end
  end
  return false
end

-- The cells that aren't yours and hide no shard, if `test(x, y)` accepts them.
function Board:hiding_places(test)
  local places = {}
  for y = 1, self.rows do
    for x = 1, self.cols do
      local i = self:index(x, y)
      if self:has_floor(x, y) and not self.owned[i] and not self.shards[i] and test(x, y) then table.insert(places, i) end
    end
  end
  return places
end

function Board:hide_first_shards(start_x, start_y, count)
  local near = shuffle(self:hiding_places(function(x, y)
    return math.abs(x - start_x) + math.abs(y - start_y) <= Tuning.first_shard_reach
  end))
  for i = 1, math.min(count, #near) do self.shards[near[i]] = true end
end

-- Are so many shards hidden that no more may come?
function Board:is_full_of_shards()
  local hidden = 0
  for _ in pairs(self.shards) do hidden = hidden + 1 end
  return hidden >= self.most_shards
end

-- Is a shard hidden there that can glint? Not while its cell has fallen.
function Board:shows_shard(x, y)
  return self.shards[self:index(x, y)] == true and self:has_floor(x, y)
end

-- The shard hidden there glints: from now on you can know of it.
function Board:mark_glinted(x, y)
  self.glinted[self:index(x, y)] = true
end

-- Has the shard hidden there glinted since it was hidden? False if there is none.
function Board:has_glinted(x, y)
  return self.glinted[self:index(x, y)] == true
end

-- Hide the Door under a cell that isn't yours and that `test(x, y)` accepts. There may
-- be a shard under it too.
function Board:hide_door(test)
  local places = {}
  for y = 1, self.rows do
    for x = 1, self.cols do
      if self:has_floor(x, y) and not self:owns(x, y) and test(x, y) then table.insert(places, { x = x, y = y }) end
    end
  end
  if #places == 0 then return false end
  self.door = places[math.random(#places)]
  return true
end

-- Capturing the Door's cell is what reveals it.
function Board:is_door_found()
  return self.door ~= nil and self:owns(self.door.x, self.door.y)
end

-- Found, and not fallen.
function Board:is_door_open()
  return self:is_door_found() and self:has_floor(self.door.x, self.door.y)
end

-- Hide one more shard, away from all these `points` if there is such a cell
-- left, else in any other. With none at all it is lost.
function Board:hide_shard(points)
  local places = self:hiding_places(function(x, y)
    for _, point in ipairs(points) do
      if util.vec_dist({ x = x - 0.5, y = y - 0.5 }, point) < Tuning.shard_distance then return false end
    end
    return true
  end)
  if #places == 0 then places = self:hiding_places(function() return true end) end
  if #places > 0 then self.shards[places[math.random(#places)]] = true end
end

-- Take one cell. Returns true if it hid a shard.
function Board:claim(x, y)
  local i = self:index(x, y)
  if self.owned[i] or not self:has_floor(x, y) then return false end
  self.owned[i], self.paid[i] = true, true
  self.owned_count = self.owned_count + 1
  self.progress[i], self.linger[i], self.cracks[i], self.blighted[i] = nil, nil, nil, nil
  local shard = self.shards[i] == true
  self.shards[i], self.glinted[i] = nil, nil
  return shard
end

function Board:capture_progress(x, y)
  return self.progress[self:index(x, y)] or 0
end

-- Push the capture of `cells` forward by `amount` (1 = a whole capture). The
-- cells flip together, once the slowest is done. Those over a pit or cracked are left out.
-- Returns the cells that flipped, with `shard` set on those that hid one and `pays`
-- on those that were never yours, or nil while there is more to do.
function Board:capture(cells, amount)
  local fresh, done = {}, true
  for _, cell in ipairs(cells) do
    if is_free(self, cell.x, cell.y) then
      local i = self:index(cell.x, cell.y)
      self.progress[i] = math.min(1, (self.progress[i] or 0) + amount)
      self.linger[i] = Tuning.linger
      done = done and self.progress[i] >= 1
      table.insert(fresh, { x = cell.x, y = cell.y })
    end
  end
  if #fresh == 0 or not done then return nil end
  for _, cell in ipairs(fresh) do
    cell.pays = not self.paid[self:index(cell.x, cell.y)]
    cell.shard = self:claim(cell.x, cell.y)
  end
  return fresh
end

-- Lose the progress made on `cells`.
function Board:spoil(cells)
  for _, cell in ipairs(cells) do
    local i = self:index(cell.x, cell.y)
    self.progress[i], self.linger[i] = nil, nil
  end
end

-- Take `cells` away from you, with the progress made on them. Returns those that
-- were your ground.
function Board:erase(cells)
  local lost = {}
  for _, cell in ipairs(cells) do
    if self:owns(cell.x, cell.y) then
      self.owned[self:index(cell.x, cell.y)] = nil
      self.owned_count = self.owned_count - 1
      table.insert(lost, cell)
    end
  end
  self:spoil(cells)
  return lost
end

-- That cell becomes Blight, or fresh again if it is already. `taker` is what took it, such as a Heart.
function Board:blight(x, y, taker)
  local i = self:index(x, y)
  local was_yours = self:owns(x, y) or self.blighted[i] ~= nil and self.blighted[i].was_yours
  self:erase({ { x = x, y = y } })
  self.blighted[i] = { taker = taker, age = 0, was_yours = was_yours }
end

-- That cell of Blight is what it was before: yours, or free. Returns true if it is yours and hid
-- a shard.
function Board:undo_blight(x, y)
  local i = self:index(x, y)
  local was_yours = self.blighted[i].was_yours
  self.blighted[i] = nil
  return was_yours and self:claim(x, y)
end

function Board:is_blight(x, y)
  return self:has(x, y) and self.blighted[self:index(x, y)] ~= nil
end

-- What took that cell, or nil if it isn't Blight.
function Board:blight_taker(x, y)
  return self:is_blight(x, y) and self.blighted[self:index(x, y)].taker or nil
end

-- Blight that a Purge, or destroying the Blighter that left it, can still bring back.
function Board:is_fresh_blight(x, y)
  return self:is_blight(x, y) and self.blighted[self:index(x, y)].age < Tuning.blight_set
end

-- Has `taker` taken that cell, and is it still fresh?
function Board:is_fresh_blight_of(taker, x, y)
  return self:is_fresh_blight(x, y) and self:blight_taker(x, y) == taker
end

-- All such cells.
function Board:fresh_blight(taker)
  local cells = {}
  for y = 1, self.rows do
    for x = 1, self.cols do
      if self:is_fresh_blight_of(taker, x, y) then table.insert(cells, { x = x, y = y }) end
    end
  end
  return cells
end

-- These cells fall. What is yours, or hidden there, waits for them to come back, but the
-- progress made on them is lost. A pit stays a pit.
function Board:let_fall(cells)
  for _, cell in ipairs(cells) do
    local i = self:index(cell.x, cell.y)
    if not self.pits[i] then self.fallen[i] = true end
  end
  self:spoil(cells)
end

function Board:restore(cells)
  for _, cell in ipairs(cells) do self.fallen[self:index(cell.x, cell.y)] = nil end
end

-- Break these cells: they can't be captured until they have mended.
function Board:crack(cells)
  for _, cell in ipairs(cells) do
    if self:has_floor(cell.x, cell.y) then self.cracks[self:index(cell.x, cell.y)] = Tuning.crack_time end
  end
end

function Board:mend_all()
  self.cracks = {}
end

-- Forget captures that were left alone for too long, mend cracks, and let Blight age.
function Board:update(dt)
  for _, blight in pairs(self.blighted) do blight.age = blight.age + dt end
  for i, left in pairs(self.cracks) do
    self.cracks[i] = left > dt and left - dt or nil
  end
  for i, left in pairs(self.linger) do
    if left <= dt then
      self.linger[i], self.progress[i] = nil, nil
    else
      self.linger[i] = left - dt
    end
  end
end

return Board
