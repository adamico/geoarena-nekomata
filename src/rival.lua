-- The Rival, the Boss of World 3: a body like yours that Captures the floor for itself. boss.lua
-- says what the Round asks of it, and rival_way.lua is where it goes.
-- Its (x, y) is the cell of its Pivot, as yours, and not its top left one.

local Boss = require("src.boss")
local Forms = require("src.forms")
local Shove = require("src.shove")
local Tuning = require("src.tuning")
local Way = require("src.rival_way")

local MARKS = Tuning.rival_marks
local FORMS = { Forms.SQUARE, 3, Forms.DOT } -- its Sizes, from unhurt on

local Rival = setmetatable({ kind = "rival", full_toughness = #FORMS, marks = MARKS }, Boss)
Rival.__index = Rival

local moods -- below

local ON_FLOOR = { walking = true, capturing = true, resting = true, reeling = true, stunned = true, aiming = true }
local COMING = { arriving = true, returning = true } -- its cells are taken, but it isn't there yet

-- Where it is ---------------------------------------------------------------------------------

function Rival:is_on_floor()
  return ON_FLOOR[self.mood] == true
end

function Rival:blocks(x, y)
  return (self:is_on_floor() or COMING[self.mood] == true) and self:covers(x, y)
end

function Rival:cells()
  return Forms.cells(self.size, self.rotation, self.x, self.y)
end

function Rival:covers(x, y)
  for _, cell in ipairs(self:cells()) do
    if cell.x == x and cell.y == y then return true end
  end
  return false
end

function Rival:cells_centre()
  local cells, sx, sy = self:cells(), 0, 0
  for _, cell in ipairs(cells) do sx, sy = sx + cell.x - 0.5, sy + cell.y - 0.5 end
  return sx / #cells, sy / #cells
end

function Rival:is_touched_by(point, radius)
  if not self:is_on_floor() then return false end
  local tx, ty = self:trail()
  for _, cell in ipairs(self:cells()) do
    local rect = { x = cell.x - 1 + tx, y = cell.y - 1 + ty, w = 1, h = 1 }
    if util.circ_rect_overlap({ x = point.x, y = point.y, r = radius }, rect) then return true end
  end
  return false
end

-- Stand still with its Pivot on (x, y).
function Rival:put(x, y)
  self.x, self.y, self.from_x, self.from_y, self.glide = x, y, x, y, 1
end

-- As many as the Forms it has left.
function Rival:update_toughness()
  self.toughness = self.full_toughness - self.shoved
  for mark in ipairs(MARKS) do
    if self.passed[mark] then self.toughness = self.toughness - 1 end
  end
end

-- Take on the Form that is left after what it has lost.
function Rival:take_form()
  self:update_toughness()
  self.size = FORMS[self.full_toughness - self.toughness + 1]
end

-- Slide its Pivot to (x, y) from where it is seen now, at `rate` cells per second.
local function move_to(rival, x, y, rate)
  local tx, ty = rival:trail()
  rival.from_x, rival.from_y = rival.x + tx, rival.y + ty
  rival.x, rival.y, rival.glide, rival.rate = x, y, 0, rate
end

-- In cells per second.
function Rival:walking_speed()
  return self:by_damage(Tuning.rival_speed) * self.haste
end

-- How big it is once it has a Form back.
function Rival:next_size()
  return FORMS[math.max(1, self.full_toughness - self.toughness)]
end

-- Shoves --------------------------------------------------------------------------------------

-- Whatever it was at, it stops. A stun goes on.
local function interrupt(rival)
  if rival.mood == "stunned" then return end
  moods:change(rival, "reeling")
  rival:set_wait(Tuning.rival_reel) -- also if it was reeling already
end

-- That player has Shoved it off the floor.
local function fall(rival, round, player, dx, dy)
  local x, y = rival:centre()
  rival.shoved = rival.shoved + 1
  rival:update_toughness()
  local hole = round.board:pit_middle(rival.x + dx, rival.y + dy)
  rival.thrown = { x = dx, y = dy, is_crush = not hole }
  rival.tremble = nil -- what it is owed takes a whole tremble once it is back
  round:earn(Tuning.shove_points, x, y, { boss = true }, player)
  round:emit(hole and "rival_fell" or "rival_crushed", x, y, player)
  if rival.toughness <= 0 then
    moods:change(rival, "destroyed")
    round:destroy_boss()
  else
    moods:change(rival, "falling")
  end
end

-- That player steps onto `cells`, some of which are the Rival's. Returns true if it has made room.
local function give_way(rival, round, player, cells, dx, dy)
  if not rival:is_on_floor() then return false end
  local board = round.board
  local is_yours = Shove.is_on_own_floor(board, cells, function(x, y) return rival:covers(x, y) end,
    function(x, y) return board:owns(x, y) end)
  if not is_yours then return false end
  if player.size < rival.size then
    local x, y = rival:centre()
    round:emit("too_small", x, y, player)
    return false
  end
  local x, y = rival.x + dx, rival.y + dy
  local onto = Forms.cells(rival.size, rival.rotation, x, y)
  if player:meets_partner(onto) then return false end -- nobody is ever moved by their Partner
  if Shove.falls(board, onto, x, y) then
    fall(rival, round, player, dx, dy)
    return true
  end
  move_to(rival, x, y, player:step_speed())
  rival:make_way(round)
  interrupt(rival)
  local at_x, at_y = rival:centre()
  round:emit("shoved", at_x, at_y, player)
  return true
end

-- Can one of you Shove it from at least one side, wherever you meet it there?
function Rival:can_be_shoved(round)
  local is_big_enough = false
  for _, player in ipairs(round:players_inside()) do is_big_enough = is_big_enough or player.size >= self.size end
  if not self:is_on_floor() or not is_big_enough then return false end
  return Shove.has_open_side(round.board, self:cells(), function(x, y) return round.board:owns(x, y) end)
end

function Rival:threatens(round, player)
  return self:is_on_floor() and self.calm <= 0 and Way.can_shove(self, round, player)
end

-- Known only once it Captures.
function Rival:time_to_heart()
  return self.mood == "capturing" and self.wait or math.huge
end

function Rival:obstacle(round, player)
  return {
    covers = function(x, y) return self:blocks(x, y) end,
    give_way = function(cells, dx, dy) return give_way(self, round, player, cells, dx, dy) end,
  }
end

-- Its steps -----------------------------------------------------------------------------------

-- Returns true once it stands on its cells.
local function glide_on(rival, dt)
  rival.glide = math.min(1, rival.glide + dt * rival.rate)
  return rival.glide >= 1
end

local function step(rival, round, dx, dy)
  local x, y = rival.x + dx, rival.y + dy
  local rotation = Way.rotation_at(rival, round, x, y)
  if not rotation then return end
  rival.rotation = rotation
  rival.dx, rival.dy = dx, dy
  move_to(rival, x, y, rival:walking_speed())
  rival:make_way(round)
end

-- That player falls into the Pit, or it Crushes them at the edge. They start again once that is over.
local function take_life(round, player, dx, dy)
  local tx, ty = player:trail()
  local hole = round.board:pit_middle(player.x + dx, player.y + dy)
  round:emit(hole and "you_fell" or "you_were_crushed", player.x - 0.5 + tx, player.y - 0.5 + ty, player, {
    dx = dx, dy = dy, hole = hole,
    cells = Forms.cells(player.size, player.rotation, 0, 0), -- around their Pivot
  })
  round:hurt_player(player, hole and "shoved" or "crushed")
  local time = hole and Tuning.your_fall or Tuning.shove_crush
  player.stunned = time
  player.invulnerable = player.invulnerable + time
end

-- Its step pushes that player. After a fall they are gone from there, and it stands where they were.
local function shove_player(rival, round, player, dx, dy)
  local cells = Forms.cells(player.size, player.rotation, player.x + dx, player.y + dy)
  local falls = Shove.falls(round.board, cells, player.x + dx, player.y + dy)
  round:emit_at(player, "shoved_you")
  if falls then
    take_life(round, player, dx, dy)
  else
    player:shove(dx, dy)
  end
  step(rival, round, dx, dy)
end

-- Its laser ------------------------------------------------------------------------------------

-- The cells its shot goes through, from its Pivot to the edge.
function Rival:line()
  local cells, x, y = {}, self.x + self.aim[1], self.y + self.aim[2]
  while self.board:has(x, y) do
    if not self:covers(x, y) then table.insert(cells, { x = x, y = y }) end
    x, y = x + self.aim[1], y + self.aim[2]
  end
  return cells
end

-- An ordinary Hit, and a moment in which you can do nothing. While you are Safe it does neither.
local function hit_with_laser(round, player, cells)
  if player.invulnerable > 0 or player:is_safe(round.board) then return end
  for _, cell in ipairs(cells) do
    if player:covers(cell.x, cell.y) then
      round:emit_at(player, "lasered")
      round:hurt_player(player, nil, "laser")
      player.stunned = Tuning.rival_stuns_you
      player.queued = nil -- a tap from before doesn't count either
      return
    end
  end
end

local function fire(rival, round)
  local cells = rival:line()
  local x, y = rival:centre()
  rival.reload = Tuning.rival_reload / rival.haste
  round:emit("rival_fired", x, y, nil, { cells = cells, is_level = rival.aim[2] == 0 })
  for _, player in ipairs(round:players_inside()) do hit_with_laser(round, player, cells) end
end

-- The marks on your Share ----------------------------------------------------------------------

-- Passing a mark costs it a Form, but never the last.
local function pass_marks(rival, round)
  local share = round.board:share()
  for mark, needed in ipairs(MARKS) do
    if share >= needed and not rival.passed[mark] and rival.toughness > 1 then
      rival.passed[mark] = true
      round:emit("mark_passed", rival:centre())
      rival:take_form()
      interrupt(rival)
    end
  end
end

-- Back under a mark it trembles, then it has that Form again. The highest one comes first.
local function return_forms(rival, dt, round)
  local lost
  for mark, needed in ipairs(MARKS) do
    if rival.passed[mark] and round.board:share() < needed then lost = mark end
  end
  if not lost then
    rival.tremble = nil
    return
  end
  if not rival.tremble then
    rival.tremble = Tuning.rival_tremble
    round:emit("trembled", rival:centre())
  end
  rival.tremble = rival.tremble - dt
  if rival.tremble > 0 then return end
  rival.tremble = nil
  rival.passed[lost] = nil
  rival:take_form()
  local spot = Way.nearest_room(rival, round)
  if spot and (spot.x ~= rival.x or spot.y ~= rival.y) then
    move_to(rival, spot.x, spot.y, rival:walking_speed())
  end
  if spot then rival.rotation = spot.rotation end
  rival:make_way(round)
  interrupt(rival)
  round:emit("regrew", rival:centre())
end

-- Its end --------------------------------------------------------------------------------------

-- The Door hides under one cell of Blight, where it fell but not under anybody.
local function hide_door(rival, round)
  local nearest, best = math.huge, nil
  for y = 1, round.board.rows do
    for x = 1, round.board.cols do
      local distance = util.vec_dist(rival, { x = x, y = y })
      if distance < nearest and round.board:has_floor(x, y) and not round:is_body_on(x, y) then
        nearest, best = distance, { x = x, y = y }
      end
    end
  end
  round.board:blight(best.x, best.y, rival)
  round:hide_door_under({ best })
end

-- All other Blight becomes yours, in a wave from there.
local function win_back(rival, dt, round)
  if not rival.wave then
    rival.wave = 0
    round.blight:lose_heart()
    hide_door(rival, round)
  end
  rival.wave = rival.wave + Tuning.rival_wave * dt
  local board, won = round.board, {}
  for y = 1, board.rows do
    for x = 1, board.cols do
      local is_door = board.door.x == x and board.door.y == y
      if board:is_blight(x, y) and not is_door and util.vec_dist(rival, { x = x, y = y }) <= rival.wave then
        board:claim(x, y)
        table.insert(won, { x = x, y = y })
      end
    end
  end
  if #won > 0 then round:emit("won_back", rival.x - 0.5, rival.y - 0.5, nil, { cells = won }) end
end

-- What it is up to -----------------------------------------------------------------------------

-- It hears a Capture anywhere on the Board, and remembers the last one.
local function listen(rival, round)
  if rival.deaf > 0 then return end
  local from_x, from_y = rival:centre()
  local player = round:nearest_player(from_x, from_y, function(other) return other:noise() > 0 end)
  if not player then return end
  local x, y = player:centre()
  rival.heard = { x = x, y = y }
end

-- The cells under it that aren't its own yet.
local function cells_to_take(rival, round)
  local cells = {}
  for _, cell in ipairs(rival:cells()) do
    if round:may_blight(cell.x - 0.5, cell.y - 0.5) then table.insert(cells, cell) end
  end
  return cells
end

moods = util.state_machine({
  -- Not there yet.
  arriving = Boss.timed("rival_arrival", function(rival, round)
    rival:make_way(round)
    return "walking"
  end),
  -- On its way to Shove you if it can, or else to where it Captures next.
  walking = {
    update = function(rival, dt, round)
      if not glide_on(rival, dt) then return end
      local is_calm = rival.calm > 0
      rival.aim = not is_calm and rival.reload <= 0 and rival.toughness < rival.full_toughness and Way.to_aim(rival, round) or nil
      if rival.aim then
        round:emit("rival_aimed", rival:centre())
        return "aiming"
      end
      local hunt = not is_calm and Way.to_shove(rival, round) or nil
      if hunt and hunt.shove then
        rival.rotation = hunt.rotation
        shove_player(rival, round, hunt.player, hunt.shove[1], hunt.shove[2])
        return
      end
      local way = hunt or Way.to_capture(rival, round)
      if not way then return "resting" end -- then it looks again
      if way.first then
        step(rival, round, way.first[1], way.first[2])
        return
      end
      rival.rotation = way.rotation
      if is_calm then return end -- it waits where it will Capture
      round:emit("rival_charging", rival:centre())
      return "capturing"
    end,
  },
  capturing = {
    enter = function(rival)
      rival.heard = nil -- it answers what it hears from now on later
      rival:set_wait(rival:by_damage(Tuning.rival_capture) / rival.haste)
    end,
    update = function(rival, dt, round)
      if #cells_to_take(rival, round) == 0 then return "walking" end
      if not rival:wait_over(dt) then return end
      local cells = cells_to_take(rival, round)
      rival.was_stunned = false
      round:take_with_heart(cells, rival.x, rival.y)
      local x, y = rival:centre()
      round:emit("rival_captured", x, y, nil, { cells = cells })
      rival.calm = rival:by_damage(Tuning.rival_calm) / rival.haste
      return "resting"
    end,
  },
  -- Its line shows, and doesn't move any more.
  aiming = Boss.timed("rival_warning", function(rival, round)
    fire(rival, round)
    return rival.mood == "aiming" and "walking" or nil -- a lost Life may have moved it
  end),
  resting = Boss.timed("rival_rest", function() return "walking" end),
  -- A Shove has thrown it out of what it did.
  reeling = {
    update = function(rival, dt)
      if glide_on(rival, dt) and rival:wait_over(dt) then return "walking" end
    end,
  },
  -- It finishes the step it was in, then doesn't move.
  stunned = {
    update = function(rival, dt)
      glide_on(rival, dt)
      if rival:wait_over(dt) then return "walking" end
    end,
  },
  falling = Boss.timed("rival_falling", function() return "gone" end),
  gone = Boss.timed("rival_gone", function(rival, round)
    rival:take_form()
    local spot = Way.pick_landing(rival, round)
    if not spot then return end -- it looks again
    rival.rotation = spot.rotation
    rival:put(spot.x, spot.y)
    return "returning"
  end),
  returning = Boss.timed("rival_return", function(rival, round)
    rival:make_way(round)
    round:emit("rival_returned", rival:centre())
    return "walking"
  end),
  destroyed = { update = win_back },
}, { field = "mood" })

-- It starts in the corner that is farthest from that of the first player, and is as strong as the
-- strongest of the `players`.
function Rival.new(board, players)
  local ranks = 0
  for _, player in ipairs(players) do
    local sum = 0
    for _, rank in pairs(player.ranks) do sum = sum + rank end
    ranks = math.max(ranks, sum)
  end
  local rival = setmetatable({
    board = board,
    rotation = 0,
    dx = -1, dy = 0, -- the way it walks or walked last
    haste = 1 + Tuning.rival_haste * math.max(0, ranks - Tuning.rival_even_ranks), -- it grew as strong as you
    rate = 0, -- how fast it glides, in cells per second
    thrown = nil, -- { x, y, is_crush }, the way of the Shove that cost it a Form, and if that was at the edge
    passed = {}, -- mark -> true, for each that has cost it a Form
    tremble = nil, -- seconds until it has one of those again
    aim = nil, -- { dx, dy }, the way its laser points
    reload = 0, -- seconds until it can aim again
    calm = 0, -- seconds in which it only walks, after a Capture
    deaf = 0, -- seconds until it hears you again, after you lost a Life
    wave = nil, -- how far its end has turned Blight into your ground, in cells
    was_stunned = false, -- since its last Capture?
    shoved = 0, -- how many Forms it has lost to a Shove
    heard = nil, -- { x, y }, the last Capture that it has yet to answer
  }, Rival)
  rival:take_form()
  rival:put(board.cols - 1, board.rows - 1)
  moods:change(rival, "arriving")
  return rival
end

-- A shot has hit it. Once between two of its Captures that Stuns it, for longer with a better
-- laser. All other shots do nothing.
function Rival:struck(round, shooter)
  local x, y = self:centre()
  if self.was_stunned then
    round:emit("deflected", x, y, shooter)
    return
  end
  self.was_stunned = true
  moods:change(self, "stunned")
  self:set_wait(Tuning.by_rank(Tuning.rival_stun, shooter:rank("laser")))
  round:emit("stunned", x, y, shooter)
end

-- It forgets where it heard you. If it is where that player starts again, it leaves.
function Rival:life_lost(_, player)
  self.heard, self.deaf = nil, Tuning.rival_respite
  if self.mood == "aiming" then moods:change(self, "walking") end
  if self:is_on_floor() and player:is_blocked(player:cells()) then moods:change(self, "gone") end
end

function Rival:update(dt, round)
  self.deaf = math.max(0, self.deaf - dt)
  self.reload = math.max(0, self.reload - dt)
  self.calm = math.max(0, self.calm - dt)
  listen(self, round)
  if self:is_on_floor() then
    pass_marks(self, round)
    return_forms(self, dt, round)
  end
  moods:update(self, dt, round)
end

return Rival
