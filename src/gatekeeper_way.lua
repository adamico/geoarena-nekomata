-- Where the Gatekeeper can stand, how it gets there, and which places it picks. This only looks:
-- gatekeeper.lua does the walking.

local Board = require("src.board")
local Patch = require("src.patch")
local Search = require("src.search")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Way = {}

-- The cells of its body with the top left one on (x, y).
local function body_at(keeper, x, y)
  return Patch.square(x, y, keeper.side)
end

local function hall_at(board, x, y)
  for _, hall in ipairs(board.collapse.halls) do
    if Patch.covers(hall, x, y) then return hall end
  end
end

-- The bridge that its body would touch from (x, y), or nil.
function Way.bridge_at(keeper, board, x, y)
  return Patch.first_over(board.collapse.bridges, body_at(keeper, x, y))
end

-- Can its body be there? What shakes counts as gone already, unless it holds that up.
local function has_room(keeper, round, x, y)
  local board, collapse = round.board, round.collapse
  local body = body_at(keeper, x, y)
  if Patch.covers_any(body, collapse.starts) then return false end
  for _, cell in ipairs(Patch.cells(body)) do
    if not board:has_floor(cell.x, cell.y) then return false end
  end
  for _, fall in ipairs(collapse:falls()) do
    if fall.mood == "shaking" and Patch.overlaps(fall.patch, body) and not keeper:holds(fall.patch) then return false end
  end
  return true
end

-- Is there room for it in a hall, clear of the bridges, with none of you or of a Monster that
-- walks on those cells? What is under it already is no matter if it is there itself.
function Way.is_free(keeper, round, x, y)
  local board = round.board
  if not has_room(keeper, round, x, y) or Way.bridge_at(keeper, board, x, y) then return false end
  for _, cell in ipairs(Patch.cells(body_at(keeper, x, y))) do
    if round:is_body_on(cell.x, cell.y) then return false end
    for _, monster in ipairs(round.monsters) do
      if monster:is_in_cell(cell.x, cell.y) and not keeper:blocks(cell.x, cell.y) then return false end
    end
  end
  return true
end

function Way.is_yours(round, bridge)
  return round.board:is_all_solid_ground(Patch.cells(bridge))
end

-- Would it stand on you there?
local function is_on_you(keeper, round, x, y)
  for _, cell in ipairs(Patch.cells(body_at(keeper, x, y))) do
    if round:is_body_on(cell.x, cell.y) then return true end
  end
  return false
end

-- The shortest way to where its middle is nearest to `target`, without the bridges in `closed`.
-- It ends beside you, never on you, and with `around_you` it doesn't run into you on the way.
-- It has to end in the hall of the target, or if that is on a bridge in any of them. Returns
-- nil if it can't get there, else { dx, dy, bridge }: its first step, or no step if it is there,
-- and the first bridge on the way.
local function find(keeper, round, target, closed, around_you)
  local board = round.board
  local hall = hall_at(board, math.floor(target.x) + 1, math.floor(target.y) + 1)
  local best, nearest = nil, math.huge
  Search.spread(keeper, function(x, y)
    return has_room(keeper, round, x, y) and not Patch.first_over(closed, body_at(keeper, x, y))
      and not (around_you and is_on_you(keeper, round, x, y))
  end, function(spot)
    local touched = Way.bridge_at(keeper, board, spot.x, spot.y)
    if spot.before then spot.bridge = spot.before.bridge or touched end
    local here = not touched and hall_at(board, spot.x, spot.y)
    if not here or hall and here ~= hall or is_on_you(keeper, round, spot.x, spot.y) then return end
    local x, y = Patch.centre(body_at(keeper, spot.x, spot.y))
    local distance = util.vec_dist({ x = x, y = y }, target)
    if distance < nearest then nearest, best = distance, spot end
  end, { { keeper.dx, keeper.dy }, table.unpack(Walker.SIDES) }) -- rather straight on
  if not best then return nil end
  local first = best.first or { 0, 0 }
  return { dx = first[1], dy = first[2], bridge = best.bridge }
end

-- It knows what hurts it: a bridge that is all yours is its last choice. As long as the one
-- it fell through is gone it doesn't take that either, but waits: owning both bridges once
-- must not win the fight. It only walks into you if you block its last way.
function Way.choose(keeper, round, target)
  local yours = {}
  for _, bridge in ipairs(round.board.collapse.bridges) do
    if Way.is_yours(round, bridge) then table.insert(yours, bridge) end
  end
  local way = find(keeper, round, target, yours, true) or find(keeper, round, target, yours)
  if not way and #yours > 0 and not keeper.fall then way = find(keeper, round, target, {}) end
  return way
end

local function count_yours(board, hall)
  local count = 0
  for _, cell in ipairs(Patch.cells(hall)) do
    if board:owns(cell.x, cell.y) then count = count + 1 end
  end
  return count
end

-- Where to open the gate when it hears nothing: on your ground, in the hall where you have
-- most, but not again where it did last time.
function Way.pick_target(keeper, round)
  local board = round.board
  local here = hall_at(board, keeper.x, keeper.y)
  local best, most = nil, -1
  for _, hall in ipairs(board.collapse.halls) do
    local count = count_yours(board, hall)
    if count > most or (count == most and hall == here) then best, most = hall, count end
  end
  local places, others = {}, {}
  for _, cell in ipairs(Patch.cells(best)) do
    local spot = { x = cell.x - 0.5, y = cell.y - 0.5 }
    if not keeper.opened_at or util.vec_dist(spot, keeper.opened_at) >= Tuning.gatekeeper_elsewhere then
      table.insert(board:is_solid_ground(cell.x, cell.y) and places or others, spot)
    end
  end
  if #places == 0 then places = others end
  return places[math.random(#places)]
end

-- The hall you aren't in. From a bridge that is the one farther from you, and with two of you
-- the one farther from the nearest.
local function hall_away_from(players, halls)
  local farthest, best = -1, nil
  for _, hall in ipairs(halls) do
    local distance = math.huge
    for _, player in ipairs(players) do
      distance = math.min(distance, math.abs(player.x - 0.5 - Patch.centre(hall)))
    end
    if distance > farthest then farthest, best = distance, hall end
  end
  return best
end

-- Is that spot out of the reach of its gate for all of them?
local function is_out_of_reach(keeper, players, x, y)
  for _, player in ipairs(players) do
    if util.vec_dist({ x = x, y = y }, { x = player.x - 0.5, y = player.y - 0.5 }) <= keeper.reach then return false end
  end
  return true
end

-- Where it comes back up: on floor that stays, on nobody, and out of your reach if it can.
-- Returns nil if there is no such place right now.
function Way.pick_landing(keeper, round)
  local players = round:players_inside()
  local far_hall = hall_away_from(players, round.board.collapse.halls)
  local best, places = 0, {}
  for y = 1, Board.ROWS - keeper.side + 1 do
    for x = 1, Board.COLS - keeper.side + 1 do
      local hall = hall_at(round.board, x, y)
      if hall and Way.is_free(keeper, round, x, y) then
        local mx, my = Patch.centre(body_at(keeper, x, y))
        local worth = (hall == far_hall and 2 or 0) + (is_out_of_reach(keeper, players, mx, my) and 1 or 0)
        if worth > best then best, places = worth, {} end
        if worth == best then table.insert(places, { x = x, y = y }) end
      end
    end
  end
  return places[math.random(math.max(1, #places))]
end

return Way
