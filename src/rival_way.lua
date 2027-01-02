-- Where the Rival goes, and how it turns: like yours, its body only needs floor under its Pivot.
-- It decides again on every cell it reaches.

local Forms = require("src.forms")
local Search = require("src.search")
local Shove = require("src.shove")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Way = {}

local OFF_HEART = 100 -- how many steps farther it goes for a place where its body isn't on its Heart
local NEARER = 0.1 -- what a step counts for when it goes by what it heard: only to choose between equals

-- The cells its body can be on: inside the edge, and never one where a player starts.
local function is_open(round, x, y)
  for _, player in ipairs(round.players) do
    if x == player.start_x and y == player.start_y then return false end
  end
  return round.board:has(x, y)
end

-- Is there room for its body with its Pivot on (x, y)? `is_free(x, y)` says which cells it can be on.
local function has_room(rival, round, x, y, rotation, is_free)
  if not round.board:has_floor(x, y) then return false end
  for _, cell in ipairs(Forms.cells(rival.size, rotation, x, y)) do
    if not is_free(cell.x, cell.y) then return false end
  end
  return true
end

-- All cells it could be on now, looked at once, as a search asks for each of them many times.
local function survey(round)
  local free, board = {}, round.board
  for y = 1, board.rows do
    for x = 1, board.cols do free[board:index(x, y)] = is_open(round, x, y) end
  end
  for _, player in ipairs(round:players_inside()) do
    for _, cell in ipairs(player:cells()) do free[board:index(cell.x, cell.y)] = false end
  end
  local cols, rows = board.cols, board.rows
  return function(x, y) return x >= 1 and x <= cols and y >= 1 and y <= rows and free[(y - 1) * cols + x] end
end

-- Calls `visit(rotation)` for each way it can face, the present one first.
local function each_rotation(rival, visit)
  for turn = 0, Forms.can_turn(rival.size) and 3 or 0 do visit((rival.rotation + turn) % 4) end
end

-- The way it can face there, as it does now if it can. Nil if it doesn't fit at all.
local function rotation_at(rival, round, x, y, is_free)
  for turn = 0, Forms.can_turn(rival.size) and 3 or 0 do
    local rotation = (rival.rotation + turn) % 4
    if has_room(rival, round, x, y, rotation, is_free) then return rotation end
  end
  return nil
end

function Way.rotation_at(rival, round, x, y)
  return rotation_at(rival, round, x, y, survey(round))
end

-- What each cell is worth to it, in steps, by its index. Nothing if it can't take it.
local function appraise(round)
  local taste, board, worth = Tuning.rival_taste, round.board, {}
  for y = 1, board.rows do
    for x = 1, board.cols do
      local value = round:may_blight(x - 0.5, y - 0.5) and (board:owns(x, y) and taste.yours or taste.free)
      worth[board:index(x, y)] = value or 0
    end
  end
  return worth
end

-- Every cell its Pivot can get to, from the nearest on.
local function spread(rival, round, is_free, visit)
  Search.spread({ x = rival.x, y = rival.y }, function(x, y)
    return rotation_at(rival, round, x, y, is_free) ~= nil
  end, visit)
end

-- The best place to Capture: near what it heard, or else near itself, and off its Heart so that
-- you can get at that. Returns the `first` step
-- there, or nil if it is there already, and the `rotation` to Capture with. Nil if there is none.
function Way.to_capture(rival, round)
  local is_free, worth, heart = survey(round), appraise(round), round.blight.heart
  local most, best = -math.huge, nil
  spread(rival, round, is_free, function(spot)
    local cost = spot.steps
    if rival.heard then
      local distance = util.vec_dist(rival.heard, { x = spot.x - 0.5, y = spot.y - 0.5 })
      cost = Tuning.rival_hearing * distance + NEARER * spot.steps
    end
    each_rotation(rival, function(rotation)
      if not has_room(rival, round, spot.x, spot.y, rotation, is_free) then return end
      local cells, sum, on_heart = Forms.cells(rival.size, rotation, spot.x, spot.y), 0, false
      for _, cell in ipairs(cells) do
        sum = sum + worth[round.board:index(cell.x, cell.y)]
        on_heart = on_heart or heart ~= nil and cell.x == heart.x and cell.y == heart.y
      end
      local value = sum / #cells - cost - (on_heart and OFF_HEART or 0)
      if sum > 0 and value > most then most, best = value, { first = spot.first, rotation = rotation } end
    end)
  end)
  return best
end

-- With that player's Pivot on (x, y), does their body only touch floor there that is Blight, where
-- the Rival's `cells` meet it?
local function meets_on_blight(round, player, cells, x, y)
  local yours = Forms.cells(player.size, player.rotation, x, y)
  return Shove.is_on_own_floor(round.board, cells, function(cx, cy)
    for _, cell in ipairs(yours) do
      if cell.x == cx and cell.y == cy then return true end
    end
    return false
  end, function(cx, cy) return round.board:is_blight(cx, cy) end)
end

-- Can its step from there to the side (dx, dy) Shove that player? Returns how many such steps in a
-- row it would take to push them over the edge or into a Pit, or math.huge if they never do. Nil if
-- it can't, also if their Partner is right behind them.
local function shoves_to_fall(rival, round, player, x, y, rotation, dx, dy)
  local fall_is_off = player.invulnerable > 0 -- then they stop at the rim
  for count = 1, math.huge do
    local rx, ry = x + dx * count, y + dy * count
    local px, py = player.x + dx * (count - 1), player.y + dy * (count - 1)
    local onto = Forms.cells(player.size, player.rotation, px + dx, py + dy)
    local can = meets_on_blight(round, player, Forms.cells(rival.size, rotation, rx, ry), px, py)
      and not player:meets_partner(onto)
      and has_room(rival, round, rx, ry, rotation, function(cx, cy) return is_open(round, cx, cy) end)
    local falls = can and Shove.falls(round.board, onto, px + dx, py + dy)
    if falls and not fall_is_off then return count end
    if falls or not can then return count > 1 and math.huge or nil end
  end
end

-- Can it Shove that player where they are: on Blight, and no bigger than it is?
function Way.can_shove(rival, round, player)
  return rival.size >= player.size and player:is_given_away(round.board)
end

-- The way to Shove a `player` who is on Blight, the shortest to a fall if there is one. Returns
-- the `first` step there, or if it is there already the side to `shove` to. Nil if it can't.
function Way.to_shove(rival, round)
  local origin_x, origin_y = rival:centre()
  local player = round:nearest_player(origin_x, origin_y, function(other) return Way.can_shove(rival, round, other) end)
  if not player then return nil end
  local least, best = math.huge, nil
  local is_free = survey(round)
  spread(rival, round, is_free, function(spot)
    local rotation = rotation_at(rival, round, spot.x, spot.y, is_free) or rival.rotation
    for _, side in ipairs(Walker.SIDES) do
      local count = shoves_to_fall(rival, round, player, spot.x, spot.y, rotation, side[1], side[2])
      local cost = count and spot.steps + math.min(count, Tuning.rival_no_fall)
      if cost and cost < least then
        least, best = cost, { player = player, first = spot.first, rotation = rotation, shove = not spot.first and side or nil }
      end
    end
  end)
  return best
end

-- The side to fire to, to hit that player: they are in the row or the column of its Pivot, and could
-- be hurt. Nil if not.
local function side_of(rival, round, player)
  if player.invulnerable > 0 or player:is_safe(round.board) then return nil end
  for _, cell in ipairs(player:cells()) do
    local dx, dy = cell.x - rival.x, cell.y - rival.y
    if dx == 0 then return { 0, dy > 0 and 1 or -1 } end
    if dy == 0 then return { dx > 0 and 1 or -1, 0 } end
  end
end

-- The same for the nearest player it can hit.
function Way.to_aim(rival, round)
  local x, y = rival:centre()
  local player = round:nearest_player(x, y, function(other) return side_of(rival, round, other) ~= nil end)
  return player and side_of(rival, round, player)
end

-- The nearest spot with room for its body, as it has just grown. Nil if there is none.
function Way.nearest_room(rival, round)
  local is_free = survey(round)
  local nearest, best = math.huge, nil
  for y = 1, round.board.rows do
    for x = 1, round.board.cols do
      local distance = util.vec_dist(rival, { x = x, y = y })
      local rotation = distance < nearest and rotation_at(rival, round, x, y, is_free)
      if rotation then nearest, best = distance, { x = x, y = y, rotation = rotation } end
    end
  end
  return best
end

-- Where it comes back after a fall: a spot away from you, or the farthest there is.
function Way.pick_landing(rival, round)
  local is_free = survey(round)
  local far, farthest, best = {}, -1, nil
  for y = 1, round.board.rows do
    for x = 1, round.board.cols do
      local rotation = rotation_at(rival, round, x, y, is_free)
      if rotation then
        local spot = { x = x, y = y, rotation = rotation }
        local _, distance = round:nearest_player(x - 0.5, y - 0.5)
        if distance >= Tuning.rival_landing then table.insert(far, spot) end
        if distance > farthest then farthest, best = distance, spot end
      end
    end
  end
  return far[math.random(math.max(1, #far))] or best
end

return Way
