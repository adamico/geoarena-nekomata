-- One play-through of a board: everything on the floor and the rules between
-- them. It draws nothing and plays nothing. What happened during an update is
-- left in `events`, for feedback.lua to turn into sound and effects.

local Board = require("src.board")
local Collapse = require("src.collapse")
local Dasher = require("src.dasher")
local Forms = require("src.forms")
local Ghost = require("src.ghost")
local Hunter = require("src.hunter")
local Player = require("src.player")
local Shockwave = require("src.shockwave")
local Spree = require("src.spree")
local Stomper = require("src.stomper")
local Tuning = require("src.tuning")

local Round = {}
Round.__index = Round

local STARTS = { { x = 1, y = 1 }, { x = Board.COLS, y = Board.ROWS } } -- the corner of each player
local MONSTER_RADIUS = 0.3
local BODY_INSET = 0.15 -- the body's hit area is a little smaller than its cells
local SHOT_RADIUS = 0.2 -- wide enough that nothing fits between two shots side by side

-- Every kind of Monster has `kind`, `x`, `y`, `angle`, `toughness`, `flash` and
-- `mood`, `on_grid` if it can't be pushed, `flies` if pits don't stop it, and the
-- methods `update(dt, round)`, `bounce(nx, ny, round, thrower)` and `is_in_cell(x, y)`.
local KINDS = { Dasher, Hunter }

-- A Boss isn't in the list of Monsters. It has `cells()`, `covers(x, y)`,
-- `is_on_floor()`, `is_touched_by(point, radius)`, `struck(round, shooter)`, `damage()`,
-- `by_damage(list)`, `toughness` and `update(dt, round)`.
local BOSSES = { stomper = Stomper }

-- Moods worth a warning sound when a Monster falls into them.
local ALARMING = { angry = true, aiming = true }

-- Moods of a Monster that is after you.
local AFTER_YOU = { angry = true, lining_up = true, aiming = true, dashing = true }

local CLEARANCE = 0.001 -- keeps rounding from leaving a bounced Monster in touch

-- Is there room for a Monster at (x, y)?
local function on_board(x, y)
  return x >= MONSTER_RADIUS and x <= Board.COLS - MONSTER_RADIUS
    and y >= MONSTER_RADIUS and y <= Board.ROWS - MONSTER_RADIUS
end

local function start(definition, players, lives)
  local starts = { table.unpack(STARTS, 1, #players) }
  local board = Board.new(starts, definition)
  return setmetatable({
    board = board,
    players = players, -- one or two, who play on the same Ground
    lives = lives, -- what is left of the stock they share
    monsters = {},
    boss = board.boss and BOSSES[board.boss].new(),
    was_armored = true, -- was the Boss's armor closed a moment ago?
    collapse = board.collapse and Collapse.new(board.collapse, starts),
    calm = false, -- is the Boss destroyed? Then nothing can hurt you any more
    wave = nil, -- the Shockwave of its last Stomp, while it runs
    crater = {}, -- the cells of its last Stomp, where the Door is
    was_door_found = false, -- a moment ago
    overtime = nil, -- seconds since the Goal, or since you lost a Life after it
    ghost = nil,
    warnings = {}, -- where a Monster is about to appear
    shots = {},
    drops = {}, -- shards lying on the floor: { x, y }
    uncounted = 0, -- captured cells that haven't brought a new shard yet
    events = {},
    spawn_wait = board.pressure[1].interval,
    points = 0, -- earned on this board
    spree = Spree.new(),
    outcome = nil, -- "cleared" or "lost"
    stats = { time = 0, hits = 0 },
  }, Round)
end

-- The first Round of a Run. `definition` is an entry of boards.lua, the first one if it
-- is left out, and `player_count` is one or two, one if it is left out.
function Round.new(definition, player_count)
  local players = {}
  for number = 1, player_count or 1 do
    players[number] = Player.new(number, STARTS[number].x, STARTS[number].y)
  end
  if #players == 2 then players[1].partner, players[2].partner = players[2], players[1] end
  return start(definition, players, Tuning.lives[#players])
end

-- The Round that follows `before`, with the same players and the Lives they have left.
-- What else they keep is in player.lua.
function Round.after(definition, before)
  for _, player in ipairs(before.players) do player:enter() end
  return start(definition, before.players, before.lives)
end

-- An event that concerns a player has their number in `player`.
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
    local distance = util.vec_dist({ x = x, y = y }, { x = px, y = py })
    if distance < best and (not test or test(player, distance)) then nearest, best = player, distance end
  end
  return nearest, best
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

local function touches(player, x, y)
  for _, rect in ipairs(body_rects(player)) do
    if util.circ_rect_overlap({ x = x, y = y, r = MONSTER_RADIUS }, rect) then return true end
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
      local distance = util.vec_dist({ x = x, y = y }, { x = sx, y = sy })
      if distance < nearest and on_board(sx, sy) and (monster.flies or self:is_open_at(sx, sy))
        and not self:touches_body(sx, sy) then
        nearest, best_x, best_y = distance, sx, sy
      end
    end
  end
  return best_x, best_y
end

function Round:fire(player, intent)
  local interval = Tuning.by_rank(Tuning.fire_interval, player:rank("laser"))
  if not interval or (intent.aim_x == 0 and intent.aim_y == 0) then return false end
  if player.reload <= 0 then
    player.reload = interval
    player.exposed = Tuning.exposed_by_firing
    for _, muzzle in ipairs(player:muzzles(intent.aim_x, intent.aim_y)) do
      muzzle.shooter = player
      muzzle.left = Tuning.shot_range
      muzzle.struck = {} -- Monsters a piercing shot has already struck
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
function Round:hide_new_shards(captured)
  local price, centres = Tuning.cells_per_shard[#self.players], {}
  for i, player in ipairs(self:players_inside()) do
    local x, y = player:centre()
    centres[i] = { x = x, y = y }
  end
  for _, cell in ipairs(captured) do
    if cell.pays or not self.board.scarce then self.uncounted = self.uncounted + 1 end
  end
  while self.uncounted >= price do
    self.uncounted = self.uncounted - price
    self.board:hide_shard(centres)
  end
end

function Round:is_hunted()
  if self.ghost then return true end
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
  player.capturing = intent.capture and not player:is_moving() and board:can_capture(cells)
  if not player.capturing then return nil end
  player.has_let_go = false
  if not was_capturing then self:emit_at(player, "charging", player.size) end
  local time = Tuning.capture_seconds(player.size, player:rank("capture"))
  local fresh = board:capture(cells, dt / time)
  if not fresh then return nil end
  player.capturing = false
  for _, cell in ipairs(fresh) do
    self:emit("captured", cell.x - 0.5, cell.y - 0.5, player, #fresh)
    if cell.shard then self:collect_shard(player, cell.x - 0.5, cell.y - 0.5) end
  end
  self:score_capture(player, cells, fresh)
  self:hide_new_shards(fresh)
  return fresh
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

function Round:update_player(dt, player, intent)
  player.exposed = math.max(0, player.exposed - dt)
  player.invulnerable = math.max(0, player.invulnerable - dt)
  player.reload = math.max(0, player.reload - dt)
  if intent.turn ~= 0 and player:turn(self.board, intent.turn) then self:emit_at(player, "turned") end
  player:move(dt, self.board, intent)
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

-- `player` is who destroyed it, if it was one. `steps` is how far it raises the
-- Multiplier, if not as far as a shot does.
function Round:kill(monster, player, steps)
  monster.dead = true
  if self.spree:raise(steps or Tuning.shot_steps) then
    self:emit("spree_up", monster.x, monster.y, player, self.spree.multiplier)
  end
  self.spawn_wait = math.max(self.spawn_wait, Tuning.respite)
  self:emit("killed", monster.x, monster.y, player)
  if math.random() < Tuning.drop_chance then
    local x, y = self.board:nearest_cell(monster.x, monster.y)
    table.insert(self.drops, { x = x, y = y })
  end
end

-- `fate` is "crushed" or "dropped", with a push of (dx, dy). `player` is whose step it was,
-- or nil for a Collapse.
function Round:kill_by(fate, monster, player, dx, dy)
  self:emit(fate, monster.x, monster.y, player, { dx = dx, dy = dy, angle = monster.angle })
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
      if not monster.dead and not shot.struck[monster]
        and util.vec_dist(shot, monster) < MONSTER_RADIUS + SHOT_RADIUS then
        shot.struck[monster] = true
        monster.toughness = monster.toughness - 1
        monster.flash = 0.1
        if monster.toughness <= 0 then
          self:kill(monster, shot.shooter)
        else
          self:emit("struck", monster.x, monster.y, shot.shooter)
        end
        if shot.shooter:rank("laser") < Tuning.pierce_rank then return true end
      end
    end
    return false
  end)
  remove_where(self.monsters, function(monster) return monster.dead end)
end

-- A Hit on that player ends the Spree.
function Round:end_spree(player)
  if self.spree.multiplier == 1 then return end
  self.spree:finish()
  self:emit_at(player, "spree_over")
end

-- A Hit by a `killer` costs a Life, whatever that player has to lose before it: "ghost", or
-- "stomp", "touch" and "shockwave" for the Boss.
function Round:hurt_player(player, killer)
  if self.outcome then return end -- a Hit on their Partner has just cost the last Life
  local x, y = player:centre()
  self:end_spree(player)
  self.stats.hits = self.stats.hits + 1
  self.board:spoil(player:cells())
  local cost = player:take_hit(self.board, killer ~= nil)
  if cost == "shield" then
    self:emit("lost_shield", x, y, player)
  elseif cost == "piece" then
    self:emit("lost_piece", x, y, player)
  else
    self.lives = self.lives - 1
    self:emit("lost_life", x, y, player, killer)
    -- A Boss may have taken the cell you start again on.
    if self.board:claim(player.start_x, player.start_y) then
      self:collect_shard(player, player.start_x - 0.5, player.start_y - 0.5)
    end
    if self.overtime then self.overtime = 0 end
    self.ghost = nil
    if self.wave then self.wave.spared[player] = true end -- it could still reach the cell you start again on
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

-- Is there floor at the spot (x, y)?
function Round:is_floor_at(x, y)
  return self.board:has_floor(math.floor(x) + 1, math.floor(y) + 1)
end

-- Can a Monster that walks be at the spot (x, y)? Not over a pit, nor under a Boss.
function Round:is_open_at(x, y)
  local boss = self.boss
  if boss and boss:is_on_floor() and boss:covers(math.floor(x) + 1, math.floor(y) + 1) then return false end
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
  monster:bounce(away.x, away.y, self, #touched == 1 and touched[1] or nil)
end

-- The Monster is destroyed by the step of one of the players it touches, or thrown back,
-- which hurts them.
function Round:touch(monster, touched)
  for _, player in ipairs(touched) do
    local fate = self:trap(monster, player)
    if fate then
      self:kill_by(fate, monster, player, player.x - player.from_x, player.y - player.from_y)
      return
    end
  end
  self:bounce(monster, touched)
  for _, player in ipairs(touched) do
    if player.invulnerable <= 0 and not player:is_safe(self.board) then self:hurt_player(player) end
  end
end

function Round:update_monsters(dt)
  for _, monster in ipairs(self.monsters) do
    local mood = monster.mood
    monster:update(dt, self)
    if monster.mood ~= mood then
      if ALARMING[monster.mood] then self:emit("spotted", monster.x, monster.y) end
      if monster.mood == "dashing" then self:emit("dashed", monster.x, monster.y) end
    end
  end
  push_apart(self.monsters)
  for _, monster in ipairs(self.monsters) do
    monster.x = util.clamp(monster.x, MONSTER_RADIUS, Board.COLS - MONSTER_RADIUS)
    monster.y = util.clamp(monster.y, MONSTER_RADIUS, Board.ROWS - MONSTER_RADIUS)
    local touched = self:touched_players(monster.x, monster.y)
    if #touched > 0 then self:touch(monster, touched) end
  end
end

-- Is any cell of that player's body under the Boss?
function Round:is_under_boss(player)
  for _, cell in ipairs(player:cells()) do
    if self.boss:covers(cell.x, cell.y) then return true end
  end
  return false
end

-- Push that player out from under the Boss, whose `killer` costs a Life unless they are `safe`.
function Round:leave_boss(player, safe, killer)
  if player.invulnerable <= 0 and not safe then self:hurt_player(player, killer) end
  if self:is_under_boss(player) then -- a lost Life may have moved you already
    player:push_out(self.board, function(x, y) return self.boss:covers(x, y) end)
  end
end

-- Is your share too small to hurt the Boss?
function Round:is_boss_armored()
  return not self.calm and self.board:share() < self.board.armor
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

-- The Stomper comes down and destroys the Monsters below. If you had all the cells
-- there, it is hurt, or with its armor closed it bounces off and you keep them.
-- Otherwise, and when it is hurt, it takes them from you. Those you didn't have crack, and
-- a Shockwave runs out from it.
function Round:stomp()
  local boss, board = self.boss, self.board
  local cells = boss:cells()
  local filled, armored = board:owns_all(cells), self:is_boss_armored()
  local safe = {} -- by player, before they lose any Ground
  for i, player in ipairs(self:players_inside()) do safe[i] = player:is_safe(board) end
  local hurts, blocked = filled and not armored, filled and armored
  local missing = {}
  for _, cell in ipairs(cells) do
    if not board:owns(cell.x, cell.y) then table.insert(missing, cell) end
  end
  local x, y = boss:centre()
  if hurts then
    boss.toughness = boss.toughness - 1
    self:earn(Tuning.stomp_points, x, y, { boss = true })
  end
  self:emit("stomped", x, y, nil, {
    hurts = hurts, blocked = blocked, cracks = not filled, lost = blocked and {} or board:erase(cells),
  })
  if boss.toughness <= 0 then
    self:destroy_boss()
    return
  end
  board:crack(missing)
  self.wave = not filled and Shockwave.new(boss) or nil
  for _, monster in ipairs(self.monsters) do
    if not monster.dead and not monster.flies and boss:covers(math.floor(monster.x) + 1, math.floor(monster.y) + 1) then
      self:kill(monster)
    end
  end
  remove_where(self.monsters, function(monster) return monster.dead end)
  self:turn_back(cells)
  for i, player in ipairs(self:players_inside()) do
    if self:is_under_boss(player) then self:leave_boss(player, safe[i], "stomp") end
  end
end

-- All other Monsters go with their Boss, and nothing can hurt you any more. The Door is
-- where it came down.
function Round:destroy_boss()
  self.calm = true
  self.wave = nil
  self.crater = self.boss:cells()
  self.board:mend_all()
  self.board:hide_door(function(x, y) return self.boss:covers(x, y) end)
  self:emit("destroyed", self.boss:centre())
  for _, monster in ipairs(self.monsters) do self:emit("vanished", monster.x, monster.y) end
  self.monsters, self.warnings = {}, {}
end

-- The front of the Shockwave hurts you wherever you are, also on your ground.
function Round:update_wave(dt)
  local wave = self.wave
  if not wave then return end
  wave:update(dt)
  for _, player in ipairs(self:players_inside()) do
    if not wave.spared[player] and player.invulnerable <= 0 and wave:hits(player) then
      self:hurt_player(player, "shockwave")
    end
  end
  if wave:is_over() then self.wave = nil end
end

function Round:update_boss(dt)
  local boss = self.boss
  if not boss then return end
  boss:update(dt, self)
  for _, player in ipairs(self:players_inside()) do
    if boss:is_on_floor() and self:is_under_boss(player) then
      self:leave_boss(player, player:is_safe(self.board), "touch")
    end
  end
  self:update_wave(dt)
  local armored = self:is_boss_armored()
  if armored ~= self.was_armored then self:emit(armored and "armor_closed" or "armor_opened", boss:centre()) end
  self.was_armored = armored
end

-- What lies on the patch goes with it, and so do the Monsters that walk there.
function Round:collapse_patch()
  local board, cells = self.board, self.collapse:cells()
  board:let_fall(cells)
  remove_where(self.drops, function(drop) return board:is_fallen(drop.x, drop.y) end)
  for _, monster in ipairs(self.monsters) do
    if not monster.flies and not self:is_floor_at(monster.x, monster.y) then
      self:kill_by("dropped", monster, nil, 0, 0)
    end
  end
  remove_where(self.monsters, function(monster) return monster.dead end)
  self:turn_back(cells)
  for _, player in ipairs(self:players_inside()) do self:fall_with_patch(player) end
end

-- If that player's Pivot was on the patch, being Safe doesn't help.
function Round:fall_with_patch(player)
  if self.board:has_floor(player.x, player.y) then return end
  if player.invulnerable <= 0 then
    self:emit_at(player, "fell")
    self:hurt_player(player)
  end
  player:keep_on_floor(self.board) -- unless the Hit has moved them already
end

function Round:update_collapse(dt)
  local collapse = self.collapse
  if not collapse then return end
  local change = collapse:update(dt)
  if not change then return end
  self:emit(change, collapse:centre())
  if change == "collapsed" then self:collapse_patch() end
  if change == "restored" then self.board:restore(collapse:cells()) end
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

-- The most Monsters of the kind at that place of KINDS. Two players meet more of each kind
-- that comes at all. The kinds take turns to get the extra ones.
function Round:most_of(place)
  local most = self:pressure()[KINDS[place].kind]
  if #self.players == 2 and most > 0 then most = most + Tuning.more_for_two end
  return most + (self:extra_monsters() + #KINDS - place) // #KINDS
end

-- A kind of Monster there is still room for, or nil.
function Round:missing_kind()
  local count, missing = {}, {}
  for _, monster in ipairs(self.monsters) do count[monster.kind] = (count[monster.kind] or 0) + 1 end
  for _, warning in ipairs(self.warnings) do count[warning.kind.kind] = (count[warning.kind.kind] or 0) + 1 end
  for place, kind in ipairs(KINDS) do
    if (count[kind.kind] or 0) < self:most_of(place) then table.insert(missing, kind) end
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

function Round:update_spawns(dt)
  remove_where(self.warnings, function(warning)
    if self:is_ground_at(warning.x, warning.y) then return true end -- captured just in time
    warning.left = warning.left - dt
    if warning.left > 0 then return false end
    if not self:is_open_at(warning.x, warning.y) then return true end -- the Boss is there
    table.insert(self.monsters, warning.kind.new(warning.x, warning.y))
    return true
  end)
  self.spawn_wait = self.spawn_wait - dt
  if self.spawn_wait > 0 then return end
  self.spawn_wait = self:pressure().interval
  local kind = self:missing_kind()
  if kind then self:warn_of_monster(kind) end
end

-- The cell at the edge of the board that is farthest from you.
function Round:farthest_edge()
  local farthest, best_x, best_y = -1, nil, nil
  for y = 0.5, Board.ROWS do
    for x = 0.5, Board.COLS do
      local at_edge = x < 1 or y < 1 or x > Board.COLS - 1 or y > Board.ROWS - 1
      local _, distance = self:nearest_player(x, y)
      if at_edge and distance > farthest then farthest, best_x, best_y = distance, x, y end
    end
  end
  return best_x, best_y
end

-- The clock that runs from the Goal on, and the Ghost at its end. Its touch hurts you
-- on your own ground too.
function Round:update_overtime(dt)
  if not self.overtime then return end
  local before = self.overtime
  self.overtime = before + dt
  if before < Tuning.hurry_time and self.overtime >= Tuning.hurry_time then self:emit("hurry") end
  if not self.ghost then
    if self.overtime < Tuning.ghost_time then return end
    self.ghost = Ghost.new(self:farthest_edge())
    self:emit("ghost_came", self.ghost.x, self.ghost.y)
  end
  local ghost = self.ghost
  local target = self:nearest_player(ghost.x, ghost.y)
  ghost:update(dt, target.x - 0.5, target.y - 0.5)
  for _, player in ipairs(self:touched_players(ghost.x, ghost.y)) do
    if player.invulnerable <= 0 then
      self:hurt_player(player, "ghost")
      return -- the Ghost is gone
    end
  end
end

-- After `dt` comes an intent for each player, in the order of `players`.
function Round:update(dt, ...)
  self.events = {}
  if self.outcome then return end
  self.stats.time = self.stats.time + dt
  if self.spree:update(dt) then
    self:emit(self.spree.multiplier > 1 and "spree_down" or "spree_over")
  end
  local intents = { ... }
  for i, player in ipairs(self.players) do
    if not player.is_out then self:update_player(dt, player, intents[i]) end
  end
  self.board:update(dt)
  self:update_drops()
  if self.outcome then return end
  if self.calm then
    self:update_shots(dt)
    return
  end
  self:update_collapse(dt)
  self:update_spawns(dt)
  self:update_monsters(dt)
  self:update_boss(dt)
  self:update_overtime(dt)
  self:update_shots(dt)
end

return Round
