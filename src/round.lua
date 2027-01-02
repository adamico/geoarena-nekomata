-- One play-through of a board: everything on the floor and the rules between
-- them. It draws nothing and plays nothing. What happened during an update is
-- left in `events`, for feedback.lua to turn into sound and effects.

local Blight = require("src.blight")
local Blighter = require("src.blighter")
local Board = require("src.board")
local Cells = require("src.cells")
local Collapse = require("src.collapse")
local Dasher = require("src.dasher")
local Exploder = require("src.exploder")
local Forms = require("src.forms")
local Gatekeeper = require("src.gatekeeper")
local Ghost = require("src.ghost")
local Glints = require("src.glints")
local Hunter = require("src.hunter")
local Patch = require("src.patch")
local Player = require("src.player")
local Rival = require("src.rival")
local Spree = require("src.spree")
local Stomper = require("src.stomper")
local Tuning = require("src.tuning")

local Round = {}
Round.__index = Round

-- The corner of each player, where they start. The `start` of a board takes the place of the first.
local CORNERS = { { x = 1, y = 1 }, { x = Board.COLS, y = Board.ROWS } }
local MONSTER_RADIUS, BODY_INSET, SHOT_RADIUS = Tuning.monster_radius, Tuning.body_inset, Tuning.shot_radius

-- Every kind of Monster has `kind`, `x`, `y`, `angle`, `toughness`, `flash` and
-- `mood`, `on_grid` if it can't be pushed, `flies` if pits don't stop it, and the
-- methods `update(dt, round)`, `bounce(nx, ny, round, thrower)` and `is_in_cell(x, y)`,
-- `struck(round, shooter)` if a shot it survives tells it where they are, and
-- `touched(round, thrower)` if a body may do more than throw it back. While a Boss
-- has it `pulled` it does nothing by itself. One that `is_harmless` doesn't hurt you, and no
-- extra ones come after the Goal. One that `is_fragile` dies as it touches you, and if it
-- `is_squashable` that can't hurt you while you move. Shots pass over one that `is_shotproof`,
-- which has no `toughness` or `flash`. None of a kind comes for its `first_pause`, in seconds,
-- nor for its `pause` after you destroy one. A Carrier `has_shard`, and a `shell` that takes that
-- many more shots. Eggs and larvae aren't in this list, as they never
-- arrive by themselves.
local KINDS = { Dasher, Hunter, Exploder, Blighter }

-- A Boss isn't in the list of Monsters. boss.lua says what it has.
local BOSSES = { stomper = Stomper, gatekeeper = Gatekeeper, rival = Rival }

-- Moods worth a warning sound when a Monster falls into them.
local ALARMING = { angry = true, aiming = true }

-- Moods of a Monster that is after you.
local AFTER_YOU = { angry = true, lining_up = true, aiming = true, dashing = true, swarming = true }

local CLEARANCE = 0.001 -- keeps rounding from leaving a bounced Monster in touch

-- Is there room for a Monster at (x, y)?
local function on_board(x, y)
  return x >= MONSTER_RADIUS and x <= Board.COLS - MONSTER_RADIUS
    and y >= MONSTER_RADIUS and y <= Board.ROWS - MONSTER_RADIUS
end

-- The kinds of Monster that a board's `pressure` brings at some time, in the order of KINDS.
local function kinds_in(pressure)
  local kinds = {}
  for _, kind in ipairs(KINDS) do
    local most = 0
    for _, step in ipairs(pressure) do most = math.max(most, step[kind.kind] or 0) end
    if most > 0 then table.insert(kinds, kind) end
  end
  return kinds
end

-- How long each kind that has a `first_pause` stays away.
local function first_pauses()
  local pauses = {}
  for _, kind in ipairs(KINDS) do pauses[kind.kind] = kind.first_pause end
  return pauses
end

local function starts_of(definition, player_count)
  local starts = { table.unpack(CORNERS, 1, player_count) }
  if definition and definition.start then starts[1] = definition.start end
  return starts
end

-- `starts` has the cell { x, y } each of `players` starts on, and again after a lost Life.
local function begin(definition, starts, players, lives)
  local board = Board.new(starts, definition)
  local round = setmetatable({
    board = board,
    players = players, -- one or two, who play on the same Ground
    lives = lives, -- what is left of the stock they share
    kinds = kinds_in(board.pressure),
    monsters = {},
    boss = board.boss and BOSSES[board.boss].new(board, players),
    was_armored = board.armor ~= nil, -- was the Boss's armor closed a moment ago?
    collapse = board.collapse and Collapse.new(board, starts),
    blight = board.has_blight and Blight.new(board, starts),
    calm = false, -- is the Boss destroyed? Then nothing can hurt you any more
    was_door_found = false, -- a moment ago
    overtime = nil, -- seconds since the Goal, or since you lost a Life after it
    ghosts = {}, -- one for each player inside, or none
    ghost_lives = 0, -- how many Lives they have taken on this Board
    warnings = {}, -- where a Monster is about to appear
    shots = {},
    glints = Glints.new(),
    drops = {}, -- shards lying on the floor: { x, y }
    uncounted = 0, -- captured cells that haven't brought a new shard yet
    events = {},
    spawn_wait = board.pressure[1].interval,
    pauses = first_pauses(), -- seconds until one of that kind can come again
    points = 0, -- earned on this board
    spree = Spree.new(),
    taken_by = nil, -- what took the last Life somebody lost: see `hurt_player`...
    taken_from = nil, -- ...and the number of that player
    outcome = nil, -- "cleared" or "lost"
    stats = { time = 0, hits = 0 },
  }, Round)
  for _, player in ipairs(players) do player.obstacle = round.boss and round.boss:obstacle(round, player) end
  return round
end

-- The first Round of a Run. `definition` is an entry of boards.lua, the first one if it
-- is left out, and `player_count` is one or two, one if it is left out.
function Round.new(definition, player_count)
  local starts, players = starts_of(definition, player_count or 1), {}
  for number, start in ipairs(starts) do players[number] = Player.new(number, start.x, start.y) end
  if #players == 2 then players[1].partner, players[2].partner = players[2], players[1] end
  return begin(definition, starts, players, Tuning.lives[#players])
end

-- The Round that follows `before`, with the same players and the Lives they have left.
-- What else they keep is in player.lua.
function Round.after(definition, before)
  local starts = starts_of(definition, #before.players)
  for number, player in ipairs(before.players) do player:enter(starts[number].x, starts[number].y) end
  return begin(definition, starts, before.players, before.lives)
end

-- An event that concerns a player has their number in `player`. "blocked" comes in every update
-- in which their Partner's body refuses their step, with its direction { dx, dy } in `detail`.
function Round:emit(name, x, y, player, detail)
  table.insert(self.events, { name = name, x = x, y = y, detail = detail, player = player and player.number })
end

-- The same, in the middle of that player's body.
function Round:emit_at(player, name, detail)
  local x, y = player:centre()
  self:emit(name, x, y, player, detail)
end

-- The players who haven't left through the Door. Whoever is out no longer takes part.
function Round:players_inside()
  local inside = {}
  for _, player in ipairs(self.players) do
    if not player.is_out then table.insert(inside, player) end
  end
  return inside
end

-- Whoever is still inside and has their middle nearest to the spot (x, y), and how far away
-- that is. With a `test(player, distance)`, only among those it accepts: nil if there is none.
function Round:nearest_player(x, y, test)
  local nearest, best = nil, math.huge
  for _, player in ipairs(self:players_inside()) do
    local px, py = player:centre()
    local distance = Cells.distance(x, y, px, py)
    if distance < best and (not test or test(player, distance)) then nearest, best = player, distance end
  end
  return nearest, best
end

-- Is anybody's body on that cell?
function Round:is_body_on(x, y)
  for _, player in ipairs(self:players_inside()) do
    if player:covers(x, y) then return true end
  end
  return false
end

local function remove_where(list, test)
  for i = #list, 1, -1 do
    if test(list[i]) then table.remove(list, i) end
  end
end

-- The hit area of each cell of that player's body, where it is drawn right now.
local function body_rects(player)
  local rects, tx, ty = {}, player:trail()
  local size = 1 - 2 * BODY_INSET
  for i, cell in ipairs(player:cells()) do
    rects[i] = { x = cell.x - 1 + BODY_INSET + tx, y = cell.y - 1 + BODY_INSET + ty, w = size, h = size }
  end
  return rects
end

-- It is asked for every Monster in every update, and often for many spots, so it does without `util` and its checks.
local function touches(player, x, y)
  local tx, ty = player:trail()
  local size = 1 - 2 * BODY_INSET
  for _, cell in ipairs(player:cells()) do
    local left, top = cell.x - 1 + BODY_INSET + tx, cell.y - 1 + BODY_INSET + ty
    local dx = x < left and x - left or x > left + size and x - (left + size) or 0
    local dy = y < top and y - top or y > top + size and y - (top + size) or 0
    if dx * dx + dy * dy < MONSTER_RADIUS * MONSTER_RADIUS then return true end
  end
  return false
end

-- The players whose bodies a Monster at (x, y) would touch.
function Round:touched_players(x, y)
  local touched = {}
  for _, player in ipairs(self:players_inside()) do
    if touches(player, x, y) then table.insert(touched, player) end
  end
  return touched
end

-- Would a Monster at (x, y) touch anybody?
function Round:touches_body(x, y)
  return #self:touched_players(x, y) > 0
end

-- The nearest spot to the Monster where it is on the board, clear of every body and,
-- unless it flies, not over a pit. It lies level with the Monster or along the side
-- of a cell, so trying every pair of those lines finds it, also in a corner or in
-- the crook of an Angle.
function Round:nearest_free_spot(monster)
  local x, y = monster.x, monster.y
  local reach = MONSTER_RADIUS + CLEARANCE
  local xs, ys = { x }, { y }
  for _, player in ipairs(self:players_inside()) do
    for _, rect in ipairs(body_rects(player)) do
      table.insert(xs, rect.x - reach)
      table.insert(xs, rect.x + rect.w + reach)
      table.insert(ys, rect.y - reach)
      table.insert(ys, rect.y + rect.h + reach)
    end
  end
  local nearest, best_x, best_y = math.huge, x, y
  for _, sx in ipairs(xs) do
    for _, sy in ipairs(ys) do
      local distance = Cells.distance(x, y, sx, sy)
      if distance < nearest and on_board(sx, sy) and (monster.flies or self:is_open_at(sx, sy))
        and not self:touches_body(sx, sy) then
        nearest, best_x, best_y = distance, sx, sy
      end
    end
  end
  return best_x, best_y
end

function Round:fire(player, intent)
  local rank = player:rank("laser")
  local interval, range = Tuning.by_rank(Tuning.fire_interval, rank), Tuning.by_rank(Tuning.shot_range, rank)
  if not interval or (intent.aim_x == 0 and intent.aim_y == 0) then return false end
  if player.reload <= 0 then
    player.reload = interval
    player.exposed = Tuning.exposed_by_firing
    for _, muzzle in ipairs(player:muzzles(intent.aim_x, intent.aim_y)) do
      muzzle.shooter, muzzle.left = player, range
      table.insert(self.shots, muzzle)
    end
    self:emit_at(player, "fired")
  end
  return true
end

function Round:collect_shard(player, x, y)
  player.bar:advance()
  self:emit("shard", x, y, player, player.bar:slot())
end

function Round:buy(player)
  local slot = player:buy(self.board)
  local x, y = player:centre()
  y = y - 1 -- above the body, so that the text can be read
  if not slot then
    self:emit("refused", x, y, player)
  elseif slot == "piece" then
    self:emit("grew", x, y, player, Forms.name(player.size))
  elseif slot == "shield" then
    self:emit("shielded", x, y, player)
  else
    self:emit("rank_up", x, y, player, slot)
  end
end

-- Capturing is what brings new shards, so waiting earns nothing. On a scarce board
-- only cells that were never yours count. Two players count their cells together.
-- What would come while enough are hidden is lost.
function Round:hide_new_shards(captured)
  local price, centres = self.board.cells_per_shard, {}
  for i, player in ipairs(self:players_inside()) do
    local x, y = player:centre()
    centres[i] = { x = x, y = y }
  end
  for _, cell in ipairs(captured) do
    if cell.pays or not self.board.scarce then self.uncounted = self.uncounted + 1 end
  end
  while self.uncounted >= price do
    self.uncounted = self.uncounted - price
    if not self.board:is_full_of_shards() then self.board:hide_shard(centres) end
  end
end

function Round:is_hunted()
  if #self.ghosts > 0 then return true end
  for _, monster in ipairs(self.monsters) do
    if AFTER_YOU[monster.mood] then return true end
  end
  return false
end

-- Add Points, times the Multiplier. `detail` is for the text that shows them, which
-- also gets to know how many there were. `player` is who earned them, if it was one.
function Round:earn(points, x, y, detail, player)
  detail.points = util.round(points * self.spree.multiplier)
  self.points = self.points + detail.points
  self:emit("scored", x, y, player, detail)
end

-- `fresh` is what the Capture took, out of the `cells` under the body.
function Round:score_capture(player, cells, fresh)
  local floor, paying = 0, 0
  for _, cell in ipairs(cells) do
    if self.board:has_floor(cell.x, cell.y) then floor = floor + 1 end
  end
  for _, cell in ipairs(fresh) do
    if cell.pays then paying = paying + 1 end
  end
  if paying == 0 then return end
  local daring = self:is_hunted()
  local full = paying == floor and player.size > Forms.DOT
  local worth = (daring and Tuning.daring or 1) * (full and Tuning.full or 1)
  local x, y = player:centre()
  self:earn(paying * Tuning.cell_points * worth, x, y, { daring = daring, full = full, cells = cells }, player)
  self.spree:refill()
end

function Round:update_capture(dt, player, intent)
  local board = self.board
  local was_capturing = player.capturing
  local cells = player:cells()
  player.capturing = intent.capture and not player:is_moving() and not player.pull and board:can_capture(cells)
  if not player.capturing then return nil end
  player.has_let_go = false
  if not was_capturing then self:emit_at(player, "charging", player.size) end
  local time = Tuning.capture_seconds(player.size, player:rank("capture"))
  local fresh = board:capture(cells, dt / time)
  if not fresh then return nil end
  player.capturing = false
  player.captured = player.captured + #fresh
  for _, cell in ipairs(fresh) do
    self:emit("captured", cell.x - 0.5, cell.y - 0.5, player, #fresh)
    if cell.shard then self:collect_shard(player, cell.x - 0.5, cell.y - 0.5) end
  end
  self:score_capture(player, cells, fresh)
  self:purge_heart(player, fresh)
  self:hide_new_shards(fresh)
  return fresh
end

-- If the Heart is under one of the cells that player has just captured, all its fresh Blight is
-- yours again, and the Monsters on it are destroyed.
function Round:purge_heart(player, captured)
  local board, heart = self.board, self.blight and self.blight:purge(captured)
  if not heart then return end
  local cells = board:fresh_blight(heart)
  self:emit("heart_purged", heart.x - 0.5, heart.y - 0.5, player, { cells = cells })
  for _, monster in ipairs(self.monsters) do
    local x, y = math.floor(monster.x) + 1, math.floor(monster.y) + 1
    if board:is_fresh_blight_of(heart, x, y) then self:kill_by("purged", monster, player, 0, 0) end
  end
  self:remove_dead()
  self:undo_blight(player, cells)
end

-- These cells of Blight are what they were before. Those that are yours again bring that
-- player the shards that hid there.
function Round:undo_blight(player, cells)
  for _, cell in ipairs(cells) do
    if self.board:undo_blight(cell.x, cell.y) then self:collect_shard(player, cell.x - 0.5, cell.y - 0.5) end
  end
end

-- Hold the capture button with any part of your body on the Door to leave: a Square's
-- Pivot can't reach the outer cells. It takes a new press, or finding the Door would
-- throw you out at once, and whatever is left to capture goes first. The first of two to
-- leave is out and safe, and whoever leaves last clears the Board: somebody is always on it.
function Round:update_leaving(dt, player, intent, firing)
  local board = self.board
  if not intent.capture then player.has_let_go = true end
  local leaves = intent.capture and player.has_let_go and not firing and board:is_door_open()
    and player:covers(board.door.x, board.door.y)
    and not player:is_moving() and not board:can_capture(player:cells())
  if not leaves then
    player.leaving = 0
    return
  end
  if player.leaving == 0 then self:emit_at(player, "leaving") end
  player.leaving = math.min(1, player.leaving + dt / Tuning.leave_time)
  if player.leaving < 1 then return end
  if #self:players_inside() > 1 then
    player.is_out = true
    remove_where(self.ghosts, function(ghost) return ghost.player == player end)
    self:emit_at(player, "got_out")
    return
  end
  self.outcome = "cleared"
  self:emit_at(player, "cleared")
end

-- At the Goal the Door hides, away from everybody if it can, and the clock starts. `player`
-- is whose Capture reached it.
function Round:reach_goal(player)
  local hidden = self.board:hide_door(function(x, y)
    local _, distance = self:nearest_player(x - 0.5, y - 0.5)
    return distance >= Tuning.door_distance
  end)
  if not hidden then self.board:hide_door(function() return true end) end
  self.overtime = 0
  self:emit_at(player, "goal_reached")
end

-- How close to the Door the nearest of these cells is.
function Round:warmth(cells)
  local door, nearest = self.board.door, math.huge
  for _, cell in ipairs(cells) do nearest = math.min(nearest, util.vec_dist(cell, door)) end
  return nearest <= Tuning.door_hot and "hot" or nearest <= Tuning.door_warm and "warm" or "cold"
end

-- `fresh` are the cells that player has just captured, or nil.
function Round:update_door(player, fresh)
  local board = self.board
  if not board.door and board:is_goal_reached() then self:reach_goal(player) end
  if not board.door then return end
  local found = board:is_door_found()
  if found and not self.was_door_found then
    self:emit("door_found", board.door.x - 0.5, board.door.y - 0.5, player)
  elseif fresh and not found then
    self:emit_at(player, "searched", { warmth = self:warmth(fresh), cells = fresh, body = player:cells() })
  end
  self.was_door_found = found
end

-- Stunned, all you can still do is buy.
local function stunned_intent(intent)
  return { move_x = 0, move_y = 0, tap_x = 0, tap_y = 0, aim_x = 0, aim_y = 0, turn = 0, capture = false, buy = intent.buy }
end

function Round:update_player(dt, player, intent)
  if player.stunned > 0 then intent = stunned_intent(intent) end
  player.stunned = math.max(0, player.stunned - dt)
  player.exposed = math.max(0, player.exposed - dt)
  player.invulnerable = math.max(0, player.invulnerable - dt)
  player.reload = math.max(0, player.reload - dt)
  if intent.turn ~= 0 and player:turn(self.board, intent.turn) then self:emit_at(player, "turned") end
  player:move(dt, self.board, intent)
  if player.blocked then self:emit_at(player, "blocked", player.blocked) end
  if intent.buy then self:buy(player) end
  local fresh = self:update_capture(dt, player, intent)
  local firing = not player.capturing and self:fire(player, intent) -- a Capture keeps your own laser silent
  self:update_door(player, fresh)
  self:update_leaving(dt, player, intent, firing)
end

function Round:update_drops()
  remove_where(self.drops, function(drop)
    for _, player in ipairs(self:players_inside()) do
      if player:covers(drop.x, drop.y) then
        self:collect_shard(player, drop.x - 0.5, drop.y - 0.5)
        return true
      end
    end
    return false
  end)
end

-- `player` is who destroyed it, if it was one. `steps` is how far it raises the Multiplier, if
-- not as far as a shot does. An egg or a larva is worth nothing: there is no end of them.
function Round:kill(monster, player, steps)
  monster.dead = true
  if monster.is_fragile then
    self:emit("squashed", monster.x, monster.y, player)
    return
  end
  if self.collapse then self.collapse:call_off(monster) end
  if self.spree:raise(steps or Tuning.shot_steps) then
    self:emit("spree_up", monster.x, monster.y, player, self.spree.multiplier)
  end
  self.spawn_wait = math.max(self.spawn_wait, Tuning.respite)
  self.pauses[monster.kind] = monster.pause
  self:emit("killed", monster.x, monster.y, player)
  local trail = self.board:fresh_blight(monster)
  if #trail > 0 then
    self:emit("trail_undone", monster.x, monster.y, player, { cells = trail })
    self:undo_blight(player or self:nearest_player(monster.x, monster.y), trail)
  end
  if monster.has_shard then
    local x, y = self.board:nearest_cell(monster.x, monster.y)
    table.insert(self.drops, { x = x, y = y })
  end
end

-- Take those off the floor that have been killed.
function Round:remove_dead()
  remove_where(self.monsters, function(monster) return monster.dead end)
end

-- `fate` is "crushed", "dropped" or "purged", with a push of (dx, dy). `player` is who did it,
-- or nil for a Collapse or a Boss.
function Round:kill_by(fate, monster, player, dx, dy)
  self:emit(fate, monster.x, monster.y, player, { dx = dx, dy = dy, angle = monster.angle, kind = monster.kind })
  self:kill(monster, player, monster.mood == "dashing" and Tuning.dash_steps or Tuning.trap_steps)
end

function Round:update_shots(dt)
  local step = Tuning.shot_speed * dt
  remove_where(self.shots, function(shot)
    shot.x, shot.y = shot.x + shot.dx * step, shot.y + shot.dy * step
    shot.left = shot.left - step
    if shot.left <= 0 or shot.x < 0 or shot.y < 0 or shot.x > Board.COLS or shot.y > Board.ROWS then return true end
    if self.boss and self.boss:is_touched_by(shot, SHOT_RADIUS) then
      self.boss:struck(self, shot.shooter)
      return true
    end
    for _, monster in ipairs(self.monsters) do
      if not monster.dead and not monster.is_shotproof
        and util.vec_dist(shot, monster) < MONSTER_RADIUS + SHOT_RADIUS then
        local has_shell = (monster.shell or 0) > 0
        local taker = has_shell and "shell" or "toughness"
        monster[taker] = monster[taker] - 1
        monster.flash = 0.1
        if monster.toughness <= 0 then
          self:kill(monster, shot.shooter)
        else
          self:emit(has_shell and "shell_struck" or "struck", monster.x, monster.y, shot.shooter, monster.shell)
          if monster.struck and not shot.shooter.is_out then monster:struck(self, shot.shooter) end
        end
        return true
      end
    end
    return false
  end)
  self:remove_dead()
end

-- A Hit on that player ends the Spree.
function Round:end_spree(player)
  if self.spree.multiplier == 1 then return end
  self.spree:finish()
  self:emit_at(player, "spree_over")
end

-- A Hit by a `killer` costs a Life, whatever that player has to lose before it: "ghost", or
-- what the Boss calls its own. Any other Hit says what it is `from`: the kind of a Monster, or
-- "fall" or "laser". What took the last Life stays in `taken_by`, and whose it was in `taken_from`.
function Round:hurt_player(player, killer, from)
  if self.outcome then return end -- a Hit on their Partner has just cost the last Life
  local x, y = player:centre()
  self:end_spree(player)
  self.stats.hits = self.stats.hits + 1
  self.board:spoil(player:cells())
  local cost, lost_ranks = player:take_hit(self.board, killer ~= nil)
  if cost == "shield" then
    self:emit("lost_shield", x, y, player)
  elseif cost == "piece" then
    self:emit("lost_piece", x, y, player)
  else
    self.lives = self.lives - 1
    self.taken_by, self.taken_from = killer or from, player.number
    self:emit("lost_life", x, y, player, killer)
    if lost_ranks then self:emit("lost_ranks", x, y, player) end
    -- A Boss may have taken the cell you start again on.
    if self.board:claim(player.start_x, player.start_y) then
      self:collect_shard(player, player.start_x - 0.5, player.start_y - 0.5)
    end
    if self.overtime then self.overtime = 0 end
    if killer == "ghost" then self.ghost_lives = self.ghost_lives + 1 end
    self.ghosts = {}
    if self.boss then self.boss:life_lost(self, player) end
    if self.lives <= 0 then self.outcome = "lost" end
  end
end

-- Keep Monsters from stacking into one another. One that is `on_grid` never
-- gives way: the other moves the whole distance.
local function push_apart(monsters)
  for i = 1, #monsters do
    for j = i + 1, #monsters do
      local a, b = monsters[i], monsters[j]
      local distance = util.vec_dist(a, b)
      local overlap = 2 * MONSTER_RADIUS - distance
      if overlap > 0 and distance > 0 then
        local px, py = (a.x - b.x) / distance * overlap, (a.y - b.y) / distance * overlap
        local a_part = a.on_grid and 0 or b.on_grid and 1 or 0.5
        local b_part = b.on_grid and 0 or 1 - a_part
        a.x, a.y = a.x + px * a_part, a.y + py * a_part
        b.x, b.y = b.x - px * b_part, b.y - py * b_part
      end
    end
  end
end

-- Is the spot (x, y) on your ground, and is that still there?
function Round:is_ground_at(x, y)
  return self.board:is_solid_ground(math.floor(x) + 1, math.floor(y) + 1)
end

function Round:is_blight_at(x, y)
  return self.board:is_blight(math.floor(x) + 1, math.floor(y) + 1)
end

-- Is there floor at the spot (x, y)?
function Round:is_floor_at(x, y)
  return self.board:has_floor(math.floor(x) + 1, math.floor(y) + 1)
end

-- Can a Monster that walks be at the spot (x, y)? Not over a pit, nor under a Boss.
function Round:is_open_at(x, y)
  local boss = self.boss
  if boss and boss:blocks(math.floor(x) + 1, math.floor(y) + 1) then return false end
  return self:is_floor_at(x, y)
end

-- What that player's step does to the Monster it runs into on their ground: "crushed"
-- against the edge of the board or their Partner, "dropped" into a pit unless it flies,
-- or nil if it has room to be pushed.
function Round:trap(monster, player)
  if not player:is_moving() or player.pushed then return nil end
  if not self:is_ground_at(monster.x, monster.y) then return nil end
  local x, y = math.floor(monster.x) + 1, math.floor(monster.y) + 1
  local dx, dy = player.x - player.from_x, player.y - player.from_y
  local fate
  if not self.board:has(x + dx, y + dy) or player:is_partner_on(x + dx, y + dy) then
    fate = "crushed"
  elseif self.board:is_pit(x + dx, y + dy) and not monster.flies then
    fate = "dropped"
  end
  for _, cell in ipairs(player:cells()) do
    if cell.x == x and cell.y == y then return fate end
  end
  return nil
end

-- A body is solid: move the Monster clear of those it has `touched` and throw it back.
function Round:bounce(monster, touched)
  local x, y = self:nearest_free_spot(monster)
  local away = util.vec_normalize({ x = x - monster.x, y = y - monster.y })
  monster.x, monster.y = x, y
  local thrower = #touched == 1 and touched[1] or nil
  if monster.touched and monster:touched(self, thrower) then return end
  monster:bounce(away.x, away.y, self, thrower)
end

-- The Monster breaks on the players it touches, is destroyed by the step of one of them, or is
-- thrown back. Unless it was destroyed that way, it hurts them.
function Round:touch(monster, touched)
  if monster.is_fragile then
    self:kill(monster, touched[1])
  else
    for _, player in ipairs(touched) do
      local fate = self:trap(monster, player)
      if fate then
        self:kill_by(fate, monster, player, player.x - player.from_x, player.y - player.from_y)
        return
      end
    end
    self:bounce(monster, touched)
  end
  if monster.is_harmless then return end
  for _, player in ipairs(touched) do
    local is_squashed = monster.is_squashable and player:is_moving()
    if not is_squashed and player.invulnerable <= 0 and not player:is_safe(self.board) then
      self:hurt_player(player, nil, monster.kind)
    end
  end
end

function Round:update_monsters(dt)
  for _, monster in ipairs(self.monsters) do
    local mood = monster.mood
    if not monster.pulled then monster:update(dt, self) end
    if monster.mood ~= mood then
      if ALARMING[monster.mood] then self:emit("spotted", monster.x, monster.y) end
      if monster.mood == "fleeing" then self:emit("fled", monster.x, monster.y) end
      if monster.mood == "dashing" then self:emit("dashed", monster.x, monster.y) end
    end
  end
  push_apart(self.monsters)
  for _, monster in ipairs(self.monsters) do
    monster.x = util.clamp(monster.x, MONSTER_RADIUS, Board.COLS - MONSTER_RADIUS)
    monster.y = util.clamp(monster.y, MONSTER_RADIUS, Board.ROWS - MONSTER_RADIUS)
    local touched = monster.dead and {} or self:touched_players(monster.x, monster.y)
    if #touched > 0 then self:touch(monster, touched) end
  end
  self:remove_dead()
end

-- Is any cell of that player's body under the Boss?
function Round:is_under_boss(player)
  for _, cell in ipairs(player:cells()) do
    if self.boss:covers(cell.x, cell.y) then return true end
  end
  return false
end

-- Is your share too small to hurt the Boss?
function Round:is_boss_armored()
  return not self.calm and self.board.armor ~= nil and self.board:share() < self.board.armor
end

-- Monsters that walk and are on their way to these cells, or across them, stop short.
function Round:turn_back(cells)
  for _, monster in ipairs(self.monsters) do
    for _, cell in ipairs(cells) do
      if monster:is_in_cell(cell.x, cell.y) then
        monster:bounce(0, 0, self)
        break
      end
    end
  end
end

-- The tests let the Stomper come down at once with this.
function Round:stomp()
  self.boss:stomp(self)
end

-- After the last blow all other Monsters go with their Boss, and nothing can hurt you any
-- more.
function Round:destroy_boss()
  self.calm = true
  self.board:mend_all()
  self:emit("destroyed", self.boss:centre())
  for _, monster in ipairs(self.monsters) do
    self:emit("vanished", monster.x, monster.y, nil, { kind = monster.kind })
  end
  self.monsters, self.warnings = {}, {}
  if self.collapse then self.collapse:settle() end
end

-- The Boss leaves its Door under one of these cells, if one of them has floor and isn't yours.
function Round:hide_door_under(cells)
  local hidden = self.board:hide_door(function(x, y)
    for _, cell in ipairs(cells) do
      if cell.x == x and cell.y == y then return true end
    end
    return false
  end)
  if hidden then self:emit("door_hidden", self.boss:centre()) end
end

function Round:update_boss(dt)
  local boss = self.boss
  if not boss then return end
  boss:update(dt, self)
  local armored = self:is_boss_armored()
  if armored ~= self.was_armored then self:emit(armored and "armor_closed" or "armor_opened", boss:centre()) end
  self.was_armored = armored
end

-- What lies on the patch goes with it, and so do the Monsters that walk there. The
-- `owner` that made it fall is no kill of yours.
function Round:collapse_patch(cells, owner)
  local board = self.board
  if owner and not owner.dead then
    owner.dead = true
    self:emit("burst", owner.x, owner.y, nil, { dx = 0, dy = 0, angle = owner.angle, kind = owner.kind })
  end
  board:let_fall(cells)
  remove_where(self.drops, function(drop) return board:is_fallen(drop.x, drop.y) end)
  for _, monster in ipairs(self.monsters) do
    if not monster.dead and not monster.flies and not self:is_floor_at(monster.x, monster.y) then
      self:kill_by("dropped", monster, nil, 0, 0)
    end
  end
  self:remove_dead()
  self:turn_back(cells)
  for _, player in ipairs(self:players_inside()) do self:fall_with_patch(player, owner) end
end

-- If that player's Pivot was on the patch, being Safe doesn't help. One that fell because of its
-- `owner`, an Exploder, takes them by any part of their body.
function Round:fall_with_patch(player, owner)
  local board = self.board
  local is_taken = not board:has_floor(player.x, player.y)
  for _, cell in ipairs(owner and player:cells() or {}) do
    is_taken = is_taken or board:is_fallen(cell.x, cell.y)
  end
  if not is_taken then return end
  if player.invulnerable <= 0 and not self.calm then
    self:emit_at(player, "fell")
    self:hurt_player(player, nil, owner and owner.kind or "fall")
  end
  player:keep_on_floor(self.board) -- unless the Hit has moved them already
end

function Round:update_collapse(dt)
  local collapse = self.collapse
  if not collapse then return end
  local boss = self.boss
  local changes = collapse:update(dt, function(patch) return boss ~= nil and boss:holds(patch) end)
  for _, change in ipairs(changes) do
    self:emit(change.name, Patch.centre(change.fall.patch))
    if change.name == "collapsed" then self:collapse_patch(change.cells, change.fall.owner) end
    if change.name == "restored" then self.board:restore(change.cells) end
  end
end

-- May a Blighter or the Rival leave Blight on the cell at the spot (x, y)?
function Round:may_blight(x, y)
  return self.blight:may_cover(math.floor(x) + 1, math.floor(y) + 1, self:held_test())
end

-- How many seconds you still have to capture the Heart. Nil if none beats.
function Round:heart_time_left()
  local heart = self.blight and self.blight.heart
  if not heart or heart.mood ~= "beating" then return nil end
  return math.min(heart.left, self.boss and self.boss:time_to_heart() or math.huge)
end

-- The Rival has Captured these cells, and leaves a Heart on (x, y). The Heart before withers.
function Round:take_with_heart(cells, x, y)
  local before = self.blight.heart
  if before then self:emit("withered", before.x - 0.5, before.y - 0.5) end
  self.blight:beat_at(x, y, Tuning.rival_blight_pace)
  for _, cell in ipairs(cells) do
    if cell.x ~= x or cell.y ~= y then self.board:blight(cell.x, cell.y, self.blight.heart) end
  end
end

-- The `monster` leaves Blight on the cell at the spot (x, y), if it may. Returns true if it did.
function Round:leave_blight(monster, x, y)
  if not self:may_blight(x, y) then return false end
  self.board:blight(math.floor(x) + 1, math.floor(y) + 1, monster)
  self:emit("trailed", x, y)
  return true
end

-- For the Blight, which takes neither a cell a body is on nor the one under a Blighter: that
-- stays your ground, so that you can Crush it there.
function Round:held_test()
  return function(x, y)
    if self:is_body_on(x, y) then return true end
    for _, monster in ipairs(self.monsters) do
      if monster.kind == "blighter" and math.floor(monster.x) + 1 == x and math.floor(monster.y) + 1 == y then return true end
    end
    return false
  end
end

function Round:update_blight(dt)
  if not self.blight then return end
  local change = self.blight:update(dt, self:held_test())
  if change then self:emit(change.name, change.x - 0.5, change.y - 0.5) end
  for _, player in ipairs(self:players_inside()) do
    local given_away = player:is_given_away(self.board)
    if given_away and not player.was_given_away then self:emit_at(player, "given_away") end
    player.was_given_away = given_away
  end
end

-- How far the round is, from 0 to 1.
function Round:progress()
  return self.boss and self.boss:damage() or self.board:share()
end

-- The step of the board's `pressure` you are at: the most of each kind, by kind, and
-- the `interval` between arrivals.
function Round:pressure()
  local progress, steps = self:progress(), self.board.pressure
  for _, step in ipairs(steps) do
    if progress < step.below then return step end
  end
  return steps[#steps]
end

-- How much of their full speed Hunters move at.
function Round:hunter_speed()
  return self:pressure().hunter_speed or 1
end

-- How many more Monsters than that can come, because you stay after the Goal.
function Round:extra_monsters()
  return math.min(Tuning.most_extra, (self.overtime or 0) // Tuning.extra_interval)
end

-- The most Monsters of the kind at that place of `kinds`. Two players meet more of each kind
-- that comes at all. Those that can hurt you take turns
-- to get the extra ones.
function Round:most_of(place)
  local kind, turn, count = self.kinds[place], 0, 0
  local most = self:pressure()[kind.kind] or 0
  if #self.players == 2 and most > 0 then most = most + Tuning.more_for_two end
  if kind.is_harmless then return most end
  for i, other in ipairs(self.kinds) do
    if not other.is_harmless then
      count = count + 1
      if i <= place then turn = turn + 1 end
    end
  end
  return most + (self:extra_monsters() + count - turn) // count
end

-- A kind of Monster there is still room for, or nil. One whose `pause` is over goes first, so that
-- it comes about as often however many others you destroy.
function Round:missing_kind()
  local count, missing = {}, {}
  for _, monster in ipairs(self.monsters) do count[monster.kind] = (count[monster.kind] or 0) + 1 end
  for _, warning in ipairs(self.warnings) do count[warning.kind.kind] = (count[warning.kind.kind] or 0) + 1 end
  for place, kind in ipairs(self.kinds) do
    local pause = self.pauses[kind.kind]
    if (count[kind.kind] or 0) < self:most_of(place) and (pause or 0) <= 0 then
      if pause then return kind end
      table.insert(missing, kind)
    end
  end
  return missing[math.random(math.max(1, #missing))]
end

-- Monsters arrive away from you, never on your ground and never over a pit. With no
-- such cell left, nothing comes until there is one.
function Round:warn_of_monster(kind)
  local spots = {}
  for y = 0.5, Board.ROWS do
    for x = 0.5, Board.COLS do
      local _, distance = self:nearest_player(x, y)
      if distance >= Tuning.spawn_distance and self:is_open_at(x, y) and not self:is_ground_at(x, y) then
        table.insert(spots, { x = x, y = y, left = Tuning.spawn_warning, kind = kind })
      end
    end
  end
  if #spots == 0 then return end
  local spot = spots[math.random(#spots)]
  table.insert(self.warnings, spot)
  self:emit("warning", spot.x, spot.y)
end

function Round:carrier_count()
  local count = 0
  for _, monster in ipairs(self.monsters) do
    if monster.has_shard then count = count + 1 end
  end
  return count
end

-- Some bring a shard, which shows at once. The others die sooner, so without a limit
-- those that do would pile up.
function Round:arrive(kind, x, y)
  local monster = kind.new(x, y)
  if self:carrier_count() < Tuning.most_carriers and math.random() < Tuning.carrier_chance then
    monster.has_shard, monster.shell = true, Tuning.carrier_shell
    self:emit("carrier_came", x, y)
  end
  table.insert(self.monsters, monster)
end

function Round:update_spawns(dt)
  remove_where(self.warnings, function(warning)
    if self:is_ground_at(warning.x, warning.y) then return true end -- captured just in time
    warning.left = warning.left - dt
    if warning.left > 0 then return false end
    if not self:is_open_at(warning.x, warning.y) then return true end -- the Boss is there
    self:arrive(warning.kind, warning.x, warning.y)
    return true
  end)
  for kind, left in pairs(self.pauses) do self.pauses[kind] = left - dt end
  self.spawn_wait = self.spawn_wait - dt
  if self.spawn_wait > 0 then return end
  self.spawn_wait = self:pressure().interval
  local kind = self:missing_kind()
  if kind then self:warn_of_monster(kind) end
end

-- The cell at the edge of the board that is farthest from everybody, and from the Ghosts there are.
function Round:farthest_edge()
  local farthest, best_x, best_y = -1, nil, nil
  for y = 0.5, Board.ROWS do
    for x = 0.5, Board.COLS do
      local at_edge = x < 1 or y < 1 or x > Board.COLS - 1 or y > Board.ROWS - 1
      local _, distance = self:nearest_player(x, y)
      for _, ghost in ipairs(self.ghosts) do distance = math.min(distance, util.vec_dist(ghost, { x = x, y = y })) end
      if at_edge and distance > farthest then farthest, best_x, best_y = distance, x, y end
    end
  end
  return best_x, best_y
end

-- When the Ghost comes, on the clock below. Sooner after each Life it took: else losing
-- one to it would buy time to look for shards.
function Round:ghost_time()
  return Tuning.ghost_times[math.min(self.ghost_lives + 1, #Tuning.ghost_times)]
end

function Round:hurry_time()
  return self:ghost_time() - Tuning.hurry_lead
end

-- The clock that runs from the Goal on, and the Ghosts at its end, one after each player. Their
-- touch hurts you on your own ground too, also that of your Partner's.
function Round:update_overtime(dt)
  if not self.overtime then return end
  local before = self.overtime
  self.overtime = before + dt
  if before < self:hurry_time() and self.overtime >= self:hurry_time() then self:emit("hurry") end
  if #self.ghosts == 0 then
    if self.overtime < self:ghost_time() then return end
    for _, player in ipairs(self:players_inside()) do
      local x, y = self:farthest_edge()
      table.insert(self.ghosts, Ghost.new(x, y, player))
    end
    self:emit("ghost_came", self.ghosts[1].x, self.ghosts[1].y)
  end
  for _, ghost in ipairs(self.ghosts) do
    ghost:update(dt, ghost.player.x - 0.5, ghost.player.y - 0.5)
    for _, player in ipairs(self:touched_players(ghost.x, ghost.y)) do
      if player.invulnerable <= 0 then
        self:hurt_player(player, "ghost")
        return -- the Ghosts are gone
      end
    end
  end
end

-- After `dt` comes an intent for each player, in the order of `players`.
function Round:update(dt, ...)
  self.events = {}
  if self.outcome then return end
  self:update_rules(dt, { ... })
  self.glints:update(dt, self.board) -- last: they show how the board is now
end

function Round:update_rules(dt, intents)
  self.stats.time = self.stats.time + dt
  if self.spree:update(dt) then
    self:emit(self.spree.multiplier > 1 and "spree_down" or "spree_over")
  end
  for i, player in ipairs(self.players) do
    if not player.is_out then self:update_player(dt, player, intents[i]) end
  end
  self.board:update(dt)
  self:update_drops()
  if self.outcome then return end
  if self.calm then
    self:update_collapse(dt) -- what is gone still comes back
    if self.boss then self.boss:update(dt, self) end -- it may still have a Door to hide
    self:update_shots(dt)
    return
  end
  self:update_collapse(dt)
  self:update_blight(dt)
  self:update_spawns(dt)
  self:update_monsters(dt)
  self:update_boss(dt)
  self:update_overtime(dt)
  self:update_shots(dt)
end

return Round
