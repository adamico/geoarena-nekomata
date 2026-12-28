-- The Stomper, the Boss of World 1: a square of plates that roam in small hops, leap
-- off the screen, and Stomp the cells their shadow shows. Only a Stomp touches the
-- floor, and only a Stomp on cells that are all your ground hurts it. boss.lua says what
-- the Round asks of it.
-- (x, y) is the cell under its top left plate. As with your body it changes at once
-- when a hop starts, and `glide` slides the plates there from (from_x, from_y).

local Board = require("src.board")
local Boss = require("src.boss")
local Shockwave = require("src.shockwave")
local Tuning = require("src.tuning")

local Stomper = setmetatable({ kind = "stomper", full_toughness = Tuning.stomper_toughness }, Boss)
Stomper.__index = Stomper

local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local ON_FLOOR = { landing = true, roaming = true, stunned = true }

local SIDE = Tuning.stomper_side
local HALF = SIDE / 2

-- The cells it covers with its top left plate on (x, y).
local function cells_from(x, y)
  local cells = {}
  for dy = 0, SIDE - 1 do
    for dx = 0, SIDE - 1 do table.insert(cells, { x = x + dx, y = y + dy }) end
  end
  return cells
end

local function sign(n) return n > 0 and 1 or n < 0 and -1 or 0 end

-- The cells it is on, or will Stomp.
function Stomper:cells()
  return cells_from(self.x, self.y)
end

-- Can it be touched or shot? Not while it is in the air.
function Stomper:is_on_floor()
  return ON_FLOOR[self.mood] == true
end

local function is_covered(cell_x, cell_y, x, y)
  return cell_x >= x and cell_x < x + SIDE and cell_y >= y and cell_y < y + SIDE
end

function Stomper:covers(cell_x, cell_y)
  return is_covered(cell_x, cell_y, self.x, self.y)
end

-- How far the plates still trail its cells, in cells.
function Stomper:trail()
  local behind = 1 - self.glide
  return (self.from_x - self.x) * behind, (self.from_y - self.y) * behind
end

-- The middle of its cells, in cells from the board's top left corner.
function Stomper:cells_centre()
  return self.x - 1 + HALF, self.y - 1 + HALF
end

-- The middle of its plates, which may still be sliding there.
function Stomper:centre()
  local x, y = self:cells_centre()
  local tx, ty = self:trail()
  return x + tx, y + ty
end

function Stomper:is_touched_by(point, radius)
  local x, y = self:centre()
  return self:is_on_floor() and math.abs(point.x - x) <= HALF + radius and math.abs(point.y - y) <= HALF + radius
end

-- It remembers the last Noise that reached any of its plates.
local function listen(stomper, round)
  local noise = round:noise()
  if noise == 0 then return end
  local x, y = round.player:centre()
  local mx, my = stomper:centre()
  local dx, dy = math.max(0, math.abs(x - mx) - HALF), math.max(0, math.abs(y - my) - HALF)
  if dx * dx + dy * dy <= noise * noise then stomper.heard = { x = x, y = y } end
end

-- How many of the cells it would cover from (x, y) are your ground, or about to be: it
-- counts those you have started to capture.
local function count_yours(round, x, y)
  local count = 0
  for _, cell in ipairs(cells_from(x, y)) do
    if round.board:owns(cell.x, cell.y) or round.board:capture_progress(cell.x, cell.y) > 0 then count = count + 1 end
  end
  return count
end

local function has_cracks(round, x, y)
  for _, cell in ipairs(cells_from(x, y)) do
    if round.board:is_cracked(cell.x, cell.y) then return true end
  end
  return false
end

-- Where to Stomp. It knows what hurts it, so it only picks cells that are all
-- yours, or some you can't capture for their cracks, when there is nowhere else. It
-- goes for the last Noise it heard, where it takes most from you, else for any part of
-- your ground, else for you.
local function choose_target(stomper, round)
  local px, py = round.player:centre()
  local from = stomper.heard or { x = px, y = py }
  local best, nearby, on_ground, anywhere = -math.huge, nil, {}, {}
  for y = 1, Board.ROWS - SIDE + 1 do
    for x = 1, Board.COLS - SIDE + 1 do
      local yours = count_yours(round, x, y)
      local target = { x = x, y = y }
      table.insert(anywhere, target)
      if yours < SIDE * SIDE and not has_cracks(round, x, y) then
        if yours > 0 then table.insert(on_ground, target) end
        local dx, dy = math.abs(x - 1 + HALF - from.x), math.abs(y - 1 + HALF - from.y)
        local score = yours - 0.1 * (dx + dy) -- the nearest of those with as much ground
        if dx <= HALF and dy <= HALF and score > best then best, nearby = score, target end
      end
    end
  end
  if stomper.heard and nearby then return nearby end
  if #on_ground > 0 then return on_ground[math.random(#on_ground)] end
  return nearby or anywhere[math.random(#anywhere)]
end

local function is_free(stomper, round, side)
  local x, y = stomper.x + side[1], stomper.y + side[2]
  for _, cell in ipairs(cells_from(x, y)) do
    if not round.board:has_floor(cell.x, cell.y) then return false end
    for _, monster in ipairs(round.monsters) do
      if monster:is_in_cell(cell.x, cell.y) then return false end
    end
  end
  for _, cell in ipairs(round.player:cells()) do
    if is_covered(cell.x, cell.y, x, y) then return false end
  end
  return true
end

-- A small hop to a random side, never onto you or a Dasher, and back where it came
-- from only if there is no other way.
local function hop(stomper, round)
  local open, back = {}, nil
  for _, side in ipairs(SIDES) do
    if is_free(stomper, round, side) then
      if side[1] == -stomper.dx and side[2] == -stomper.dy then back = side else table.insert(open, side) end
    end
  end
  local side = #open > 0 and open[math.random(#open)] or back
  if not side then return end
  stomper.dx, stomper.dy = side[1], side[2]
  stomper.from_x, stomper.from_y = stomper.x, stomper.y
  stomper.x, stomper.y = stomper.x + side[1], stomper.y + side[2]
  stomper.glide = 0
  round:emit("hopped", stomper:centre())
end

local function glide_on(stomper, dt)
  stomper.glide = math.min(1, stomper.glide + dt / stomper:by_damage(Tuning.stomper_hop_time))
  return stomper.glide >= 1
end

local function set_wait(stomper, time)
  stomper.wait, stomper.wait_time = time, time
end

local function wait_over(stomper, dt)
  stomper.wait = stomper.wait - dt
  return stomper.wait <= 0
end

local moods = util.state_machine({
  -- Not there yet.
  arriving = {
    enter = function(stomper) set_wait(stomper, Tuning.stomper_arrival) end,
    update = function(stomper, dt) if wait_over(stomper, dt) then return "aloft" end end,
  },
  -- Off the screen. Its shadow is on (x, y) and doesn't move any more.
  aloft = {
    enter = function(stomper) set_wait(stomper, stomper:by_damage(Tuning.stomper_shadow)) end,
    update = function(stomper, dt, round)
      if not wait_over(stomper, dt) then return end
      stomper:stomp(round)
      if stomper.toughness > 0 then return "landing" end
    end,
  },
  landing = {
    enter = function(stomper)
      set_wait(stomper, Tuning.stomper_landing)
      stomper.roam_left = Tuning.stomper_roam
      stomper.was_stunned = false
    end,
    update = function(stomper, dt) if wait_over(stomper, dt) then return "roaming" end end,
  },
  roaming = {
    enter = function(stomper) set_wait(stomper, 0) end,
    update = function(stomper, dt, round)
      stomper.roam_left = stomper.roam_left - dt
      if not glide_on(stomper, dt) then return end
      if stomper.roam_left <= 0 then
        local target = choose_target(stomper, round)
        stomper.target_x, stomper.target_y = target.x, target.y
        stomper.dx, stomper.dy = sign(target.x - stomper.x), sign(target.y - stomper.y)
        round:emit("leapt", stomper:centre())
        return "leaping"
      end
      if wait_over(stomper, dt) then
        set_wait(stomper, stomper:by_damage(Tuning.stomper_hop_pause))
        hop(stomper, round)
      end
    end,
  },
  leaping = {
    enter = function(stomper) set_wait(stomper, Tuning.stomper_leap) end,
    update = function(stomper, dt, round)
      if not wait_over(stomper, dt) then return end
      -- You may have finished that area since it left the floor.
      if count_yours(round, stomper.target_x, stomper.target_y) == SIDE * SIDE then
        local target = choose_target(stomper, round)
        stomper.target_x, stomper.target_y = target.x, target.y
      end
      stomper.heard = nil
      stomper.x, stomper.y = stomper.target_x, stomper.target_y
      stomper.from_x, stomper.from_y = stomper.x, stomper.y
      round:emit("loomed", stomper:centre())
      return "aloft"
    end,
  },
  -- It finishes the hop it was in, then doesn't move. Its next Stomp comes as much later.
  stunned = {
    update = function(stomper, dt)
      glide_on(stomper, dt)
      if wait_over(stomper, dt) then return "roaming" end
    end,
  },
  destroyed = { update = function() end },
}, { field = "mood" })

-- It comes from above, onto the middle of the board.
function Stomper.new()
  local x, y = (Board.COLS - SIDE) // 2 + 1, (Board.ROWS - SIDE) // 2 + 1
  local stomper = setmetatable({
    x = x, y = y, from_x = x, from_y = y, glide = 1,
    dx = 0, dy = 1, -- the way it hops or leaps
    toughness = Stomper.full_toughness,
    crater = nil, -- the cells of its last Stomp, once it is destroyed
  }, Stomper)
  moods:change(stomper, "arriving")
  return stomper
end

-- A shot has hit it. Once between two Stomps that Stuns it, for longer with a better
-- laser. All other shots do nothing.
function Stomper:struck(round)
  local x, y = self:centre()
  if self.was_stunned then
    round:emit("deflected", x, y)
    return
  end
  self.was_stunned = true
  moods:change(self, "stunned")
  set_wait(self, Tuning.by_rank(Tuning.stomper_stun, round.player:rank("laser")))
  round:emit("stunned", x, y)
end

-- It comes down and destroys the Monsters below. If you had all the cells
-- there, it is hurt, or with its armor closed it bounces off and you keep them.
-- Otherwise, and when it is hurt, it takes them from you. Those you didn't have crack, and
-- a Shockwave runs out from it, which is `round.wave` for as long as it runs.
function Stomper:stomp(round)
  local board, cells = round.board, self:cells()
  local safe, filled, armored = round.player:is_safe(board), board:owns_all(cells), round:is_boss_armored()
  local hurts, blocked = filled and not armored, filled and armored
  local missing = {}
  for _, cell in ipairs(cells) do
    if not board:owns(cell.x, cell.y) then table.insert(missing, cell) end
  end
  local x, y = self:centre()
  if hurts then
    self.toughness = self.toughness - 1
    round:earn(Tuning.stomp_points, x, y, { boss = true })
  end
  round:emit("stomped", x, y, {
    hurts = hurts, blocked = blocked, cracks = not filled, lost = blocked and {} or board:erase(cells),
  })
  if self.toughness <= 0 then
    self:end_in_crater(round)
    return
  end
  board:crack(missing)
  round.wave = not filled and Shockwave.new(self) or nil
  for _, monster in ipairs(round.monsters) do
    if not monster.dead and not monster.flies and self:covers(math.floor(monster.x) + 1, math.floor(monster.y) + 1) then
      round:kill(monster)
    end
  end
  round:remove_dead()
  round:turn_back(cells)
  if round:is_under_boss() then self:push_out(round, safe, "stomp") end
end

-- The Door is where it came down.
function Stomper:end_in_crater(round)
  moods:change(self, "destroyed")
  round.wave = nil
  self.crater = self:cells()
  round:hide_door_under(self.crater)
  round:destroy_boss()
end

-- The front of the Shockwave hurts you wherever you are, also on your ground.
local function update_wave(round, dt)
  local wave = round.wave
  if not wave then return end
  wave:update(dt)
  if not wave.spent and round.player.invulnerable <= 0 and wave:hits(round.player) then
    round:hurt_player("shockwave")
  end
  if wave:is_over() then round.wave = nil end
end

-- The Shockwave could still reach the cell you start again on.
function Stomper:life_lost(round)
  if round.wave then round.wave.spent = true end
end

function Stomper:update(dt, round)
  if self:is_on_floor() then listen(self, round) end
  moods:update(self, dt, round)
  if self:is_on_floor() and round:is_under_boss() then
    self:push_out(round, round.player:is_safe(round.board), "touch")
  end
  update_wave(round, dt)
end

return Stomper
