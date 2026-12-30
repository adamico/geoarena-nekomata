-- The Gatekeeper, the Boss of World 2: two guards who carry a gate from hall to hall. It
-- goes where it heard you, trembles, and opens the gate, which draws in all that is near.
-- Only a bridge that is all your ground hurts it: that falls under it. boss.lua says what the
-- Round asks of it.
-- Its body never stands where the floor is missing, and never on the cell where you start again.

local Board = require("src.board")
local Boss = require("src.boss")
local Patch = require("src.patch")
local Pull = require("src.pull")
local Tuning = require("src.tuning")
local Walker = require("src.walker")
local Way = require("src.gatekeeper_way")

local Gatekeeper = setmetatable({
  kind = "gatekeeper",
  full_toughness = Tuning.gatekeeper_toughness,
  side = 3, -- as wide as its bridges
  reach = Tuning.gatekeeper_reach,
}, Boss)
Gatekeeper.__index = Gatekeeper

local ON_FLOOR = { walking = true, pacing = true, trembling = true, pulling = true, stunned = true }
local COMING = { arriving = true, climbing = true } -- its cells are taken, but it isn't there yet

-- What it hears in each mood: any Noise, or once it is busy only a Capture that you finish. Else
-- it would come again for the one it is already here for. It answers that one later.
local HEARS = {
  walking = "noise", pacing = "noise", stunned = "noise",
  trembling = "capture", pulling = "capture", falling = "capture", gone = "capture", climbing = "capture",
}

function Gatekeeper:is_on_floor()
  return ON_FLOOR[self.mood] == true
end

-- Nothing walks onto the cells where it is about to be.
function Gatekeeper:blocks(x, y)
  return (self:is_on_floor() or COMING[self.mood] == true) and self:covers(x, y)
end

-- Where it goes -------------------------------------------------------------------------------

-- Must this patch wait before it falls? Not only what is under the body: from its first
-- step onto a bridge on, the whole way across stays.
function Gatekeeper:holds(patch)
  if not self:is_on_floor() and not COMING[self.mood] then return false end
  if Patch.overlaps(patch, Patch.square(self.x, self.y, self.side))
    or Patch.overlaps(patch, Patch.square(self.from_x, self.from_y, self.side)) then return true end
  local bridge = self.crossing and self.bridge
  if not bridge then return false end
  return Patch.overlaps(patch, { x = bridge.x - self.side, y = bridge.y, w = bridge.w + 2 * self.side, h = bridge.h })
end

-- Remember that it takes this bridge, or none.
local function head_for(keeper, bridge)
  if bridge ~= keeper.bridge then keeper.has_chosen = false end
  keeper.bridge = bridge
end

-- The Monsters that walk give way to it, to the nearest free cell.
local function shove(keeper, round)
  for _, monster in ipairs(round.monsters) do
    local is_in_way = false
    for _, cell in ipairs(keeper:cells()) do is_in_way = is_in_way or monster:is_in_cell(cell.x, cell.y) end
    if is_in_way then
      monster:bounce(0, 0, round)
      if keeper:covers(monster.goal_x + 0.5, monster.goal_y + 0.5) then
        local nearest = math.huge
        for y = 0.5, Board.ROWS do
          for x = 0.5, Board.COLS do
            local distance = util.vec_dist(monster, { x = x, y = y })
            if distance < nearest and round:is_open_at(x, y) and not Walker.is_taken(monster, round, x, y) then
              nearest, monster.goal_x, monster.goal_y = distance, x, y
            end
          end
        end
      end
    end
  end
end

local function step(keeper, round, dx, dy)
  keeper.dx, keeper.dy = dx, dy
  keeper.from_x, keeper.from_y = keeper.x, keeper.y
  keeper.x, keeper.y = keeper.x + dx, keeper.y + dy
  keeper.glide = 0
  keeper.step_count = keeper.step_count + 1
  shove(keeper, round)
  round:emit("gatekeeper_stepped", keeper:centre())
end

-- Returns true once it stands on its cells.
local function glide_on(keeper, dt)
  keeper.glide = math.min(1, keeper.glide + dt * keeper:by_damage(Tuning.gatekeeper_speed))
  return keeper.glide >= 1
end

-- Once it has started onto a bridge it goes on to the other side, whatever it hears.
local function cross(keeper, round)
  if Way.bridge_at(keeper, round.board, keeper.x, keeper.y) then
    step(keeper, round, keeper.dx, 0)
    return true
  end
  keeper.crossing, keeper.was_held = false, false
  head_for(keeper, nil)
  return false
end

-- One step along its hall: straight on if it can, back only if there is no other way, and never
-- onto you or a Monster that walks.
local function pace(keeper, round)
  local open, back = {}, nil
  for _, side in ipairs(Walker.SIDES) do
    if Way.is_free(keeper, round, keeper.x + side[1], keeper.y + side[2]) then
      if side[1] == keeper.dx and side[2] == keeper.dy then
        step(keeper, round, side[1], side[2])
        return
      elseif side[1] == -keeper.dx and side[2] == -keeper.dy then
        back = side
      else
        table.insert(open, side)
      end
    end
  end
  local side = #open > 0 and open[math.random(#open)] or back
  if side then step(keeper, round, side[1], side[2]) end
end

-- Whoever has just finished a Capture, or nil.
local function last_to_capture(round)
  local number
  for _, event in ipairs(round.events) do
    if event.name == "captured" then number = event.player end
  end
  return round.players[number]
end

-- It hears a Capture anywhere on the Board, and remembers the last one.
local function listen(keeper, round)
  local hears = HEARS[keeper.mood]
  if keeper.deaf > 0 or not hears then return end
  local player = last_to_capture(round)
  if not player and hears == "noise" then
    local x, y = keeper:centre()
    player = round:nearest_player(x, y, function(other) return other:noise() > 0 end)
  end
  if not player then return end
  local x, y = player:centre()
  keeper.heard = { x = x, y = y }
end

-- The gate ------------------------------------------------------------------------------------

local function shut(keeper, round, early)
  Pull.stop(round)
  keeper.was_stunned = false
  keeper.quiet = 0
  local x, y = keeper:cells_centre()
  round:emit("gate_shut", x, y, nil, { early = early })
end

-- Its falls -----------------------------------------------------------------------------------

local moods -- below

-- The bridge goes, and it goes with it. After the last time nothing can hurt you any more,
-- so this fall can't either.
local function fall_through(keeper, round)
  local bridge, board = keeper.bridge, round.board
  local cells = Patch.cells(bridge)
  local x, y = keeper:centre()
  keeper.toughness = keeper.toughness - 1
  keeper.fallen_bridge, keeper.fall = bridge, round.collapse:drop(bridge)
  keeper.crossing, keeper.was_held = false, false
  keeper.heard, keeper.target = nil, nil
  round:earn(Tuning.fall_points, x, y, { boss = true })
  round:emit("gatekeeper_fell", x, y, nil, { bridge = bridge })
  board:erase(cells)
  if keeper.toughness <= 0 then
    moods:change(keeper, "destroyed")
    round:destroy_boss()
  else
    moods:change(keeper, "falling")
  end
  round:emit("collapsed", Patch.centre(bridge))
  round:collapse_patch(cells)
end

-- With its whole body on a bridge that is all yours, that falls, or holds if its armor is closed.
local function test_bridge(keeper, round)
  local bridge = keeper.crossing and keeper.glide >= 1 and keeper.bridge
  if not bridge or keeper.x < bridge.x or keeper.x + keeper.side > bridge.x + bridge.w then return end
  if not Way.is_yours(round, bridge) then return end
  if not round:is_boss_armored() then
    fall_through(keeper, round)
  elseif not keeper.was_held then
    keeper.was_held = true
    round:emit("gatekeeper_held", keeper:centre())
  end
end

-- What it is up to ----------------------------------------------------------------------------

local function timed(time, after)
  return {
    enter = function(keeper) keeper:set_wait(Tuning[time]) end,
    update = function(keeper, dt, round)
      if keeper:wait_over(dt) then return after(keeper, round) end
    end,
  }
end

moods = util.state_machine({
  -- Not there yet.
  arriving = timed("gatekeeper_arrival", function(keeper, round)
    shove(keeper, round)
    return "pacing"
  end),
  -- Around its hall. It has heard nothing, or there is no way to where it did.
  pacing = {
    update = function(keeper, dt, round)
      keeper.quiet = keeper.quiet + dt
      if not glide_on(keeper, dt) then return end
      keeper.target = keeper.heard or keeper.target
      if not keeper.target and keeper.quiet >= Tuning.gatekeeper_patience then
        keeper.target = Way.pick_target(keeper, round)
      end
      if keeper.target and not keeper.must_pace and Way.choose(keeper, round, keeper.target) then return "walking" end
      keeper.must_pace = false
      pace(keeper, round)
    end,
  },
  -- On its way to the last Capture it heard, or to where it opens the gate for want of one.
  walking = {
    update = function(keeper, dt, round)
      if not glide_on(keeper, dt) then return end
      test_bridge(keeper, round)
      if keeper.mood ~= "walking" or (keeper.crossing and cross(keeper, round)) then return end
      keeper.target = keeper.heard or keeper.target
      local way = keeper.target and Way.choose(keeper, round, keeper.target)
      head_for(keeper, way and way.bridge)
      if not way then return "pacing" end
      if way.dx == 0 and way.dy == 0 then
        if Pull.traps_anyone(keeper, round) then
          keeper.must_pace = true -- then it tries again
          return "pacing"
        end
        keeper.heard = nil -- what it hears from now on it answers later
        round:emit("gate_warning", keeper:centre())
        return "trembling"
      end
      if way.bridge and not keeper.has_chosen and keeper.y == way.bridge.y and way.dy == 0 then
        keeper.has_chosen = true
        local x, y = keeper:centre()
        round:emit("chose_bridge", x, y, nil, { bridge = way.bridge })
      end
      keeper.crossing = way.bridge ~= nil and Way.bridge_at(keeper, round.board, keeper.x + way.dx, keeper.y + way.dy) ~= nil
      step(keeper, round, way.dx, way.dy)
    end,
  },
  -- The warning.
  trembling = timed("gatekeeper_warning", function(keeper, round)
    local x, y = keeper:centre()
    keeper.target, keeper.opened_at = nil, { x = x, y = y }
    round:emit("gate_opened", x, y)
    return "pulling"
  end),
  pulling = {
    enter = function(keeper) keeper:set_wait(Tuning.gatekeeper_open) end,
    update = function(keeper, dt, round)
      if keeper:wait_over(dt) then
        shut(keeper, round, false)
        return "pacing"
      end
      Pull.update(keeper, round, dt)
    end,
  },
  -- It finishes the step it was in, then doesn't move. Afterwards it goes on with what it was at.
  stunned = {
    update = function(keeper, dt)
      glide_on(keeper, dt)
      if keeper:wait_over(dt) then return (keeper.crossing or keeper.target) and "walking" or "pacing" end
    end,
  },
  falling = timed("gatekeeper_falling", function() return "gone" end),
  gone = timed("gatekeeper_gone", function(keeper, round)
    local spot = Way.pick_landing(keeper, round)
    if not spot then return end -- it looks again
    keeper.x, keeper.y, keeper.from_x, keeper.from_y = spot.x, spot.y, spot.x, spot.y
    keeper.glide, keeper.quiet, keeper.dx, keeper.dy = 1, 0, 0, 1
    head_for(keeper, nil)
    return "climbing"
  end),
  climbing = timed("gatekeeper_climb", function(keeper, round)
    shove(keeper, round)
    round:emit("climbed", keeper:centre())
    return "pacing"
  end),
  destroyed = { update = function() end },
}, { field = "mood" })

-- It starts in the middle of the last hall, which is the one you aren't in.
function Gatekeeper.new(board)
  local hall = board.collapse.halls[#board.collapse.halls]
  local x, y = hall.x + (hall.w - Gatekeeper.side) // 2, hall.y + (hall.h - Gatekeeper.side) // 2
  local keeper = setmetatable({
    x = x, y = y, from_x = x, from_y = y, glide = 1,
    dx = 0, dy = 1, -- the way it walks or walked last
    step_count = 0,
    toughness = Gatekeeper.full_toughness,
    heard = nil, -- { x, y }, the last Capture that it has yet to answer
    target = nil, -- { x, y }, where it goes: there, or a place it picked itself
    deaf = 0, -- seconds until it hears you again, after you lost a Life
    must_pace = false, -- for a step, before it tries again?
    quiet = 0, -- seconds of pacing without a Noise
    opened_at = nil, -- { x, y }, its middle when it last opened the gate
    bridge = nil, -- the patch it is heading across, or is on...
    crossing = false, -- ...once it has started onto it
    has_chosen = false, -- has it told so?
    was_held = false, -- has this bridge held it, for its armor?
    was_stunned = false, -- since the gate was open?
    fall = nil, -- of the last bridge it fell through: see collapse.lua
    fallen_bridge = nil, -- which one that was
  }, Gatekeeper)
  moods:change(keeper, "arriving")
  return keeper
end

-- A shot of `shooter` has hit it. Once between two openings of the gate that Stuns it, for
-- longer with a better laser. All other shots do nothing.
function Gatekeeper:struck(round, shooter)
  local x, y = self:centre()
  if self.was_stunned or self.mood == "pulling" then
    round:emit("deflected", x, y, shooter)
    return
  end
  self.was_stunned = true
  moods:change(self, "stunned")
  self:set_wait(Tuning.by_rank(Tuning.gatekeeper_stun, shooter:rank("laser")))
  round:emit("stunned", x, y, shooter)
end

-- The gate shuts, and it forgets where it heard you and hears nothing for a moment, so that you
-- can get away from where you start again.
function Gatekeeper:life_lost(round)
  self.heard, self.target = nil, nil
  self.quiet, self.deaf = 0, Tuning.gatekeeper_respite
  if self.mood == "pulling" then shut(self, round, true) end
  if self.mood == "pulling" or self.mood == "trembling" then moods:change(self, "pacing") end
end

-- Being dragged over a Pit or a fallen patch costs a Life, and so does the open gate. The
-- guards' touch is as the Stomper's: your ground saves you from it.
local function test_player(keeper, round, player)
  if not round.board:has_floor(player.x, player.y) then
    if player.invulnerable <= 0 then round:hurt_player(player, "gate_pit") end
    player:keep_on_floor(round.board)
  end
  if keeper:is_on_floor() and round:is_under_boss(player) then
    local open = keeper.mood == "pulling"
    keeper:push_out(round, player, not open and player:is_safe(round.board), open and "gate" or "touch")
  end
end

function Gatekeeper:update(dt, round)
  self.deaf = math.max(0, self.deaf - dt)
  listen(self, round)
  moods:update(self, dt, round)
  test_bridge(self, round)
  if not round.calm then
    for _, player in ipairs(round:players_inside()) do test_player(self, round, player) end
  end
  if self.fall and self.fall.mood == "still" then
    self.fall = nil
    round:emit("bridge_returned", Patch.centre(self.fallen_bridge))
  end
  -- The Door is under the bridge, as soon as any of it is back.
  if self.mood == "destroyed" and not self.fall and not round.board.door then
    round:hide_door_under(Patch.cells(self.fallen_bridge))
  end
end

return Gatekeeper
