-- You: a body of one to five pieces, and its shields, that moves cell by cell.
-- The pivot's cell (x, y) changes at once when a step starts; `glide` slides the
-- body there from (from_x, from_y).

local Forms = require("src.forms")
local PowerBar = require("src.power_bar")
local Tuning = require("src.tuning")

local Player = {}
Player.__index = Player

function Player.new(x, y)
  local player = setmetatable({
    lives = Tuning.lives,
    ranks = { speed = 0, capture = 0, laser = 0 },
    bar = PowerBar.new(),
    boards_cleared = 0,
  }, Player)
  player:calm_down()
  player:place(x, y)
  return player
end

-- Start over as a Dot, standing still at (x, y).
function Player:place(x, y)
  self.size, self.rotation = Forms.DOT, 0
  self.shields = 0
  self:stand_at(x, y)
end

local function secured_after(boards)
  return Tuning.secured_ranks[math.min(boards, #Tuning.secured_ranks)] or 0
end

-- Up to this Rank nothing takes your Powers from you, also those you have yet to buy.
function Player:secured_rank()
  return secured_after(self.boards_cleared)
end

-- The same once you have cleared the board you are on.
function Player:next_secured_rank()
  return secured_after(self.boards_cleared + 1)
end

-- Is there a Rank to lose between two boards, and so a Power to choose?
function Player:has_choice()
  for _, rank in pairs(self.ranks) do
    if rank > self:next_secured_rank() then return true end
  end
  return false
end

-- You have cleared a board: keep every Rank of that Power, one of `ranks`, and the Secured
-- ones of the others.
function Player:keep(power)
  self.boards_cleared = self.boards_cleared + 1
  for other, rank in pairs(self.ranks) do
    if other ~= power then self.ranks[other] = math.min(rank, self:secured_rank()) end
  end
end

-- Start on another board, as a Dot at (x, y). Your Ranks and your Lives come along; your
-- Form, your shields and the shards you haven't spent don't.
function Player:enter(x, y)
  self.bar:clear()
  self:calm_down()
  self:place(x, y)
end

function Player:calm_down()
  self.exposed = 0 -- seconds until your ground hides you again after firing
  self.invulnerable = 0
  self.reload = 0
  self.capturing = false
  self.stunned = 0 -- seconds until you can move, capture and fire again
  self.obstacle = nil -- a body as solid as yours: see `Boss:obstacle` in boss.lua
  self.pull = nil -- { x, y, rate, due } while a Boss draws you to the point (x, y): see pull.lua
end

function Player:stand_at(x, y)
  self.x, self.y = x, y
  self.from_x, self.from_y = x, y
  self.glide = 1
  self.pushed = false -- is the body sliding because something pushed it?
  self.dragged = false -- is it making a step that a pull made?
  self.resists = false -- is it making one away from where a pull comes from?
  self.next_axis = "x"
  self.queued = nil
end

function Player:rank(power)
  return self.ranks[power]
end

function Player:cells()
  return Forms.cells(self.size, self.rotation, self.x, self.y)
end

-- Is any part of your body on that cell?
function Player:covers(x, y)
  for _, cell in ipairs(self:cells()) do
    if cell.x == x and cell.y == y then return true end
  end
  return false
end

-- Is any of these cells taken by a body as solid as yours?
function Player:is_blocked(cells)
  if not self.obstacle then return false end
  for _, cell in ipairs(cells) do
    if self.obstacle.covers(cell.x, cell.y) then return true end
  end
  return false
end

-- One for each cell of the body, up to a limit.
function Player:most_shields()
  return math.min(#self:cells(), Tuning.max_shields)
end

function Player:is_moving()
  return self.glide < 1
end

-- How far the drawn body still trails its cells, in cells.
function Player:trail()
  local behind = 1 - self.glide
  return (self.from_x - self.x) * behind, (self.from_y - self.y) * behind
end

-- The middle of the body, in cells from the board's top left corner.
function Player:centre()
  local cells, tx, ty = self:cells(), self:trail()
  local sx, sy = 0, 0
  for _, cell in ipairs(cells) do
    sx, sy = sx + cell.x - 0.5, sy + cell.y - 0.5
  end
  return sx / #cells + tx, sy / #cells + ty
end

-- Every cell of the body on your own ground, so none over a pit: nothing can hurt
-- you there. It counts from the moment a step onto it starts.
function Player:is_safe(board)
  return board:is_all_solid_ground(self:cells())
end

-- Safe and also unseen: not just after firing, nor halfway through a step.
function Player:is_hidden(board)
  if self.exposed > 0 or not self:is_safe(board) then return false end
  return not self:is_moving()
    or board:is_all_solid_ground(Forms.cells(self.size, self.rotation, self.from_x, self.from_y))
end

-- Only the pivot needs floor under it: the rest of the body can lean over a pit.
function Player:start_step(board, dx, dy)
  if dx == 0 and dy == 0 then return false end
  local cells = Forms.cells(self.size, self.rotation, self.x + dx, self.y + dy)
  if not board:has_all(cells) or not board:has_floor(self.x + dx, self.y + dy) then return false end
  if self:is_blocked(cells) and not self.obstacle.give_way(cells, dx, dy) then return false end
  self:take_step(dx, dy)
  self.pushed, self.dragged = false, false
  self.next_axis = dx ~= 0 and "y" or "x"
  return true
end

function Player:take_step(dx, dy)
  local before = self:distance_to_pull()
  self.from_x, self.from_y = self.x, self.y
  self.x, self.y = self.x + dx, self.y + dy
  self.glide = 0
  self.resists = self:distance_to_pull() > before
end

-- How far your pivot is from what pulls it. Zero if nothing does.
function Player:distance_to_pull()
  local pull = self.pull
  return pull and util.vec_dist({ x = self.x - 0.5, y = self.y - 0.5 }, pull) or 0
end

-- One step that you don't choose, also over a pit. Returns false if there is no room for it.
function Player:drag(board, dx, dy)
  if not board:has_all(Forms.cells(self.size, self.rotation, self.x + dx, self.y + dy)) then return false end
  self:take_step(dx, dy)
  self.pushed, self.dragged = true, true
  self.queued = nil
  self.capturing = false
  return true
end

-- One step that another body makes you take. There has to be room for it.
function Player:shove(dx, dy)
  local tx, ty = self:trail()
  self.from_x, self.from_y = self.x + tx, self.y + ty
  self.x, self.y = self.x + dx, self.y + dy
  self.glide = 0
  self.pushed, self.dragged, self.resists = true, false, false
  self.queued = nil
  self.capturing = false
end

-- In cells per second. A pull takes its own speed off that of a step away from it.
function Player:step_speed()
  local speed = Tuning.by_rank(Tuning.speed, self:rank("speed"))
  if not self.pull then return speed end
  if self.dragged then return self.pull.rate end
  return self.resists and speed - self.pull.rate or speed
end

-- Slide to the nearest place where no cell of the body is one that `is_taken(x, y)`.
function Player:push_out(board, is_taken)
  local tx, ty = self:trail()
  local from = { x = self.x + tx, y = self.y + ty }
  local nearest, best_x, best_y = math.huge, nil, nil
  for y = 1, board.rows do
    for x = 1, board.cols do
      local distance = util.vec_dist(from, { x = x, y = y })
      if distance < nearest and board:has_floor(x, y) then
        local cells = Forms.cells(self.size, self.rotation, x, y)
        local free = board:has_all(cells) and not self:is_blocked(cells)
        for _, cell in ipairs(cells) do free = free and not is_taken(cell.x, cell.y) end
        if free then nearest, best_x, best_y = distance, x, y end
      end
    end
  end
  if not best_x then return end
  self.from_x, self.from_y = from.x, from.y
  self.x, self.y = best_x, best_y
  self.glide = 0
  self.pushed, self.dragged, self.resists = true, false, false
  self.queued = nil
  self.capturing = false
end

-- With nothing under your pivot, slide to the nearest floor.
function Player:keep_on_floor(board)
  if board:has_floor(self.x, self.y) then return end
  self:push_out(board, function() return false end)
end

-- Holding a diagonal alternates between its two directions.
function Player:choose_step(board, dx, dy)
  if self.next_axis == "x" then
    return self:start_step(board, dx, 0) or self:start_step(board, 0, dy)
  end
  return self:start_step(board, 0, dy) or self:start_step(board, dx, 0)
end

function Player:move(dt, board, intent)
  if self:is_moving() and (intent.tap_x ~= 0 or intent.tap_y ~= 0) then
    self.queued = { x = intent.tap_x, y = intent.tap_y } -- a tap mid-step isn't lost
  end
  if not self:is_moving() then
    if not self:choose_step(board, intent.move_x, intent.move_y) then return end
  end
  self.glide = self.glide + self:step_speed() * dt
  if self.glide < 1 then return end
  -- Spend what is left of this frame on the next step, so speed stays even.
  local left = self.glide - 1
  self.glide = 1
  self.dragged = false
  local queued = self.queued
  self.queued = nil
  if self.pull and self.pull.due >= 1 then return end -- its turn
  local stepped
  if intent.move_x ~= 0 or intent.move_y ~= 0 then
    stepped = self:choose_step(board, intent.move_x, intent.move_y)
  elseif queued then
    stepped = self:choose_step(board, queued.x, queued.y)
  end
  if stepped then self.glide = left end
end

-- A quarter turn, right (1) or left (-1), refused if it would leave the board or meet another body.
function Player:turn(board, direction)
  if not Forms.can_turn(self.size) then return false end
  local rotation = (self.rotation + direction) % 4
  local cells = Forms.cells(self.size, rotation, self.x, self.y)
  if not board:has_all(cells) or self:is_blocked(cells) then return false end
  self.rotation = rotation
  return true
end

function Player:resize(board, size)
  self.size = size
  local x, y, rotation = Forms.fit(board, size, self.rotation, self.x, self.y)
  self.from_x, self.from_y = self.from_x + x - self.x, self.from_y + y - self.y
  self.x, self.y, self.rotation = x, y, rotation
  self:keep_on_floor(board)
  if self:is_blocked(self:cells()) then self:push_out(board, function() return false end) end
end

-- Is there nothing left to buy in this slot of the Power Bar?
function Player:is_maxed(slot)
  if slot == "piece" then return self.size >= Forms.SQUARE end
  if slot == "shield" then return self.shields >= self:most_shields() end
  return self:rank(slot) >= Tuning.max_rank
end

-- Buy what the Power Bar has lit and clear the bar. Returns the slot, or nil,
-- with the bar as it was, if nothing is lit or the slot is maxed.
function Player:buy(board)
  local slot = self.bar:slot()
  if not slot or self:is_maxed(slot) then return nil end
  self.bar:clear()
  if slot == "piece" then
    self:resize(board, self.size + 1)
  elseif slot == "shield" then
    self.shields = self.shields + 1
  else
    self.ranks[slot] = self.ranks[slot] + 1
  end
  return slot
end

-- Take a hit. A `deadly` one takes a Life at once. Returns what it cost: "shield",
-- "piece" or "life", and then whether you lost a Rank too.
function Player:take_hit(board, start_x, start_y, deadly)
  self.invulnerable = Tuning.invulnerable
  self.capturing = false
  if self.shields > 0 and not deadly then
    self.shields = self.shields - 1
    return "shield"
  end
  if self.size > Forms.DOT and not deadly then
    self:resize(board, self.size - 1)
    return "piece"
  end
  self.lives = self.lives - 1
  local lost_ranks = false
  for power, rank in pairs(self.ranks) do
    if rank > self:secured_rank() then self.ranks[power], lost_ranks = rank - 1, true end
  end
  self:place(start_x, start_y)
  return "life", lost_ranks
end

-- Where shots leave from when aiming at (aim_x, aim_y): one per body cell with
-- an open edge on that side. The Square fires on all four sides at once.
function Player:muzzles(aim_x, aim_y)
  local sides = { { aim_x, aim_y } }
  if Forms.fires_all_sides(self.size) then sides = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } end
  local cells, body = self:cells(), {}
  for _, cell in ipairs(cells) do
    body[cell.x .. "," .. cell.y] = true
  end
  local tx, ty = self:trail()
  local muzzles = {}
  for _, side in ipairs(sides) do
    for _, cell in ipairs(cells) do
      if not body[cell.x + side[1] .. "," .. cell.y + side[2]] then
        table.insert(muzzles, {
          x = cell.x - 0.5 + tx,
          y = cell.y - 0.5 + ty,
          dx = side[1],
          dy = side[2],
        })
      end
    end
  end
  return muzzles
end

return Player
