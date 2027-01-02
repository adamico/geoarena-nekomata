-- What the CPU Partner knows. Of the Board it knows what the screen showed a moment ago, as long as a
-- person takes to react. Its own body it knows as it is now, and the Cells under it.
--
-- This is the only place where the CPU meets the Round, and it copies what it takes. So whatever is
-- in a view is public: a Shard only once it has glinted, and the Door only once it is found.

local Cells = require("src.cells")
local Seats = require("src.seats")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

-- What the screen showed at one moment.
local View = {}
View.__index = View

function View:index(x, y) return (y - 1) * self.cols + x end

function View:has(x, y) return x >= 1 and x <= self.cols and y >= 1 and y <= self.rows end

function View:has_floor(x, y)
  local i = self:index(x, y)
  return self:has(x, y) and not self.pits[i] and not self.fallen[i]
end

-- Is it Ground that keeps you Safe?
function View:is_ground(x, y) return self:has_floor(x, y) and self.owned[self:index(x, y)] == true end

-- Can it be Captured?
function View:is_free(x, y)
  local i = self:index(x, y)
  return self:has_floor(x, y) and not self.owned[i] and not self.cracks[i]
end

function View:is_all_ground(cells)
  for _, cell in ipairs(cells) do
    if not self:is_ground(cell.x, cell.y) then return false end
  end
  return true
end

function View:has_all(cells)
  for _, cell in ipairs(cells) do
    if not self:has(cell.x, cell.y) then return false end
  end
  return true
end

function View:is_partner_on(x, y)
  return not self.partner.is_out and Cells.has(self.partner.cells, x, y)
end

-- Those of `cells` that can be Captured.
function View:free_among(cells)
  local free = {}
  for _, cell in ipairs(cells) do
    if self:is_free(cell.x, cell.y) then table.insert(free, cell) end
  end
  return free
end

-- How long your Capture still takes from now on, or nil if you don't Capture.
function View:your_capture_left()
  local you = self.partner
  local free = you.capturing and not you.is_out and self:free_among(you.cells) or {}
  if #free == 0 then return nil end
  return (1 - self:progress_of(free)) * Tuning.capture_seconds(you.size, you.ranks.capture) - self.age
end

-- How far the Capture of these `free` cells is, from 0 to 1.
function View:progress_of(free)
  local least = 1
  for _, cell in ipairs(free) do least = math.min(least, self.progress[self:index(cell.x, cell.y)] or 0) end
  return least
end

local Sight = {}
Sight.__index = Sight

function Sight.new()
  return setmetatable({
    now = 0,
    views = {}, -- those taken since the one it knows, the oldest first
    felt = {}, -- cell index -> when it last had that cell of Ground under its body
    moods = setmetatable({}, { __mode = "k" }), -- what moves -> { id, mood, since, x, y }, as last seen
    monsters = 0, -- how many it has met
  }, Sight)
end

local function copy(list)
  local result = {}
  for key, value in pairs(list) do result[key] = value end
  return result
end

-- The same, with all the lists in it.
local function deep_copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, part in pairs(value) do result[key] = deep_copy(part) end
  return result
end

-- What anyone can see of a player.
local function body_of(player, board)
  local x, y = player:centre()
  return {
    number = player.number, x = player.x, y = player.y, size = player.size, rotation = player.rotation,
    cells = player:cells(), centre_x = x, centre_y = y, is_moving = player:is_moving(),
    start_x = player.start_x, start_y = player.start_y, is_out = player.is_out,
    ranks = copy(player.ranks), shields = player.shields, slot = player.bar:slot(),
    noise = Tuning.noise[player.size], -- of a Capture, also if they aren't Capturing now
    capturing = player.capturing, captured = player.captured, leaving = player.leaving,
    invulnerable = player.invulnerable, is_safe = player:is_safe(board),
  }
end

-- `id` tells one Monster from another. Whom it is after isn't shown, only where it faces.
local function monster_of(sight, monster, dt)
  local known = sight.moods[monster]
  if not known then
    sight.monsters = sight.monsters + 1
    known = { id = sight.monsters }
    sight.moods[monster] = known
  end
  if known.mood ~= monster.mood then known.mood, known.since = monster.mood, sight.now end
  local vx, vy = 0, 0
  if known.x and dt > 0 then vx, vy = (monster.x - known.x) / dt, (monster.y - known.y) / dt end
  known.x, known.y = monster.x, monster.y
  return {
    id = known.id, kind = monster.kind, x = monster.x, y = monster.y, angle = monster.angle,
    vx = vx, vy = vy, -- cells per second, as far as anyone can see
    mood = monster.mood, mood_age = sight.now - known.since, is_harmless = monster.is_harmless,
    is_carrier = monster.has_shard == true, -- its eye is gold
  }
end

-- `slides` is how many slides it has begun, and it looks where the one it is in ends. Its color tells
-- whom it is after.
local function ghost_of(sight, ghost)
  local known = sight.moods[ghost] or {}
  sight.moods[ghost] = known
  if known.mood ~= ghost.mood then known.mood, known.since = ghost.mood, sight.now end
  return {
    x = ghost.x, y = ghost.y, mood = ghost.mood, mood_age = sight.now - known.since,
    to_x = ghost.to_x, to_y = ghost.to_y, slides = ghost.slides,
    is_after_me = ghost.player.number == Seats.CPU,
  }
end

-- Where a Stomper is in each of its moods: "floor", "air" as it leaps off, or "shadow". In the others it isn't there
-- yet, or any more.
local STOMPER_PLACES = {
  landing = "floor", roaming = "floor", stunned = "floor", leaping = "air", aloft = "shadow",
}

-- What the screen shows of the Boss, if it is there and the CPU knows its kind. Where it will leap next isn't
-- shown, nor what it has heard.
local function boss_of(sight, round)
  local boss = round.boss
  local place = boss and boss.kind == "stomper" and STOMPER_PLACES[boss.mood]
  if not place then return nil end
  local known = sight.moods[boss] or {}
  sight.moods[boss] = known
  if known.mood ~= place then known.mood, known.since = place, sight.now end
  return {
    kind = boss.kind, place = place, place_age = sight.now - known.since,
    x = boss.x, y = boss.y, side = boss.side, cells = boss:cells(), -- where it is or will come down
    hurts = boss.full_toughness - boss.toughness, -- how often it has been hurt
    is_armored = round:is_boss_armored(), was_stunned = boss.was_stunned == true, -- since its last Stomp
  }
end

-- The Shockwave that runs: its lanes, and how many cells out its front is.
local function wave_of(sight, wave)
  if not wave then return nil end
  local known = sight.moods[wave] or { since = sight.now }
  sight.moods[wave] = known
  return { lanes = deep_copy(wave.lanes), front = wave.front, age = sight.now - known.since }
end

-- The indices of the cells whose Shard has glinted, since it was hidden.
local function known_shards(board)
  local known = {}
  for i in pairs(board.shards) do
    local x, y = Cells.at(i, board.cols)
    if board:has_glinted(x, y) then known[i] = true end
  end
  return known
end

local function take_view(sight, round, dt)
  local board, partner = round.board, round.players[Seats.YOU]
  local view = {
    time = sight.now, cols = board.cols, rows = board.rows,
    pits = copy(board.pits), fallen = copy(board.fallen), owned = copy(board.owned), cracks = copy(board.cracks),
    progress = copy(board.progress),
    shards = known_shards(board), -- cell index -> true
    drops = {}, -- the Shards on the floor, as { x, y }
    door = board:is_door_found() and { x = board.door.x, y = board.door.y } or nil,
    foe = round.boss and round.boss.kind, -- the Boss of this Board: its name and its Armor show from the start
    is_armored = round.boss ~= nil and round:is_boss_armored(),
    boss = boss_of(sight, round), wave = wave_of(sight, round.wave),
    lives = round.lives,
    has_door = round.overtime ~= nil or round.calm, -- does one hide, or is it found?
    crater = round.boss and round.boss.crater and deep_copy(round.boss.crater), -- it glows, with the Door under it
    partner = body_of(partner, board),
    monsters = {}, warnings = {}, ghosts = {},
    hunter_speed = Tuning.hunter_chase_speed * round:hunter_speed(),
    events = deep_copy(round.events), -- all of them can be seen or heard
  }
  for i, ghost in ipairs(round.ghosts) do view.ghosts[i] = ghost_of(sight, ghost) end
  for i, monster in ipairs(round.monsters) do view.monsters[i] = monster_of(sight, monster, dt) end
  for i, warning in ipairs(round.warnings) do
    view.warnings[i] = { x = warning.x, y = warning.y, left = warning.left }
  end
  for i, drop in ipairs(round.drops) do view.drops[i] = { x = drop.x, y = drop.y } end
  return setmetatable(view, View)
end

-- Its own body, as it is now.
local function feel(sight, round, player)
  local board = round.board
  local me = body_of(player, board)
  me.has_let_go = player.has_let_go
  me.speed = Tuning.by_rank(Tuning.speed, player:rank("speed")) -- cells per second
  me.step_left = player:is_moving() and (1 - player.glide) / me.speed or 0 -- seconds until it can take the next
  me.capture_time = Tuning.capture_seconds(player.size, player:rank("capture")) -- seconds
  if player:rank("laser") > 0 then
    me.shot_range = Tuning.by_rank(Tuning.shot_range, player:rank("laser"))
    me.reload = player.reload -- seconds until it can shoot again
    me.muzzles = {} -- where shots leave it, on all sides
    for _, side in ipairs(Walker.SIDES) do
      for _, muzzle in ipairs(player:muzzles(side[1], side[2])) do table.insert(me.muzzles, muzzle) end
    end
  end
  me.touches_free = board:can_capture(me.cells)
  me.indices = {} -- of its cells
  me.progress = {} -- cell index -> how far that is Captured, of those under its body
  for _, cell in ipairs(me.cells) do
    local i = board:index(cell.x, cell.y)
    if board:has(cell.x, cell.y) and board:is_solid_ground(cell.x, cell.y) then sight.felt[i] = sight.now end
    table.insert(me.indices, i)
    me.progress[i] = board:capture_progress(cell.x, cell.y)
  end
  me.refused = player.blocked and copy(player.blocked) -- { dx, dy }, the step its Partner is in the way of
  return me
end

-- Add what its own body knows to what it sees.
local function complete(view, sight, me)
  for i, time in pairs(sight.felt) do
    if sight.now - time > Tuning.cpu_reaction then sight.felt[i] = nil else view.owned[i] = true end
  end
  for i, progress in pairs(me.progress) do view.progress[i] = progress end
  if me.touches_free and me.capturing then
    me.capture_left = (1 - view:progress_of(view:free_among(me.cells))) * me.capture_time
  end
end

-- Look at the Round, `dt` seconds after the last time. Returns the view it knows now, or nil if it hasn't
-- seen enough yet, and its own body. The view's `news` are the events since the last one, and
-- its `age` is how long ago it was.
function Sight:look(dt, round)
  self.now = self.now + dt
  table.insert(self.views, take_view(self, round, dt))
  local me = feel(self, round, round.players[Seats.CPU])
  local news = {}
  while self.views[1] and self.now - self.views[1].time >= Tuning.cpu_reaction - 1e-6 do
    self.view = table.remove(self.views, 1)
    for _, event in ipairs(self.view.events) do table.insert(news, event) end
  end
  local view = self.view
  if not view then return nil, me end
  view.news, view.age = news, self.now - view.time
  complete(view, self, me)
  return view, me
end

return Sight
