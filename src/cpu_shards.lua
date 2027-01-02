-- Which of the Shards it knows of the CPU Partner goes for, and which it leaves to you. It knows those that have
-- glinted and those on the floor. It takes one only if it is closer to it than you, as long as the Slot that
-- lights isn't past the one it wants, and as long as it hasn't had more than you. What you leave lying is for anyone.

local Cells = require("src.cells")
local PowerBar = require("src.power_bar")
local Tuning = require("src.tuning")

local Shards = {}

local FIRST_WISH = "speed" -- until it has a Build it takes Shards up to here: every Build starts there or later

local function place_of(slot)
  for i, name in ipairs(PowerBar.SLOTS) do
    if name == slot then return i end
  end
  return 0 -- for none
end

-- How many Shards it takes to light the Slot it wants. After the last Slot the bar starts again.
local function shards_to_wish(cpu)
  local wish = cpu.wants or not cpu.build and FIRST_WISH
  if not wish then return 0 end
  return (place_of(wish) - place_of(cpu.me.slot)) % #PowerBar.SLOTS
end

-- How many steps from the nearest of these `cells` to (x, y). World 1 has no Pits to walk around.
local function steps_to(cells, x, y)
  local fewest = math.huge
  for _, cell in ipairs(cells) do fewest = math.min(fewest, math.abs(cell.x - x) + math.abs(cell.y - y)) end
  return fewest
end

-- Is its way to the cell (x, y) shorter than yours? One that `was_yours` stays so while you are near, even if the CPU
-- comes past.
local function is_closer(cpu, x, y, was_yours)
  local yours = steps_to(cpu.view.partner.cells, x, y)
  if was_yours and yours <= Tuning.cpu_near_you then return false end
  return steps_to(cpu.me.cells, x, y) < yours
end

-- Count who gets the Shards: `cpu.shard_lead` is how many more it has had than you, with those it came upon by
-- accident.
local function keep_count(cpu)
  for _, event in ipairs(cpu.news) do
    if event.name == "shard" then
      local change = event.player == cpu.me.number and 1 or -1
      cpu.shard_lead = (cpu.shard_lead or 0) + change
    end
  end
end

-- Sort all it knows of: `cpu.shards`, by the index of the cell, says which are "mine" and which "yours".
-- `cpu.shard_room` is how many more it can use, and `cpu.shuns` has the cells where it would pick up one of yours.
function Shards.update(cpu)
  local view, now = cpu.view, cpu.now
  keep_count(cpu)
  -- After the Goal or the last blow the Door may be under any of them.
  local is_ahead = not view.has_door and (cpu.shard_lead or 0) >= Tuning.cpu_shard_lead
  local known, seen = cpu.shards_since or {}, {} -- when it first saw each of them
  local room = view.partner.is_out and math.huge or shards_to_wish(cpu)
  local shards, shuns, left, finds = {}, {}, {}, 0
  local function sort(x, y)
    local i = view:index(x, y)
    left[i] = not view.partner.is_out and not is_closer(cpu, x, y, cpu.left_shards and cpu.left_shards[i])
    seen[i] = known[i] or now
    local is_your_turn = is_ahead and not view.partner.is_out and now - seen[i] < Tuning.cpu_shard_wait
    local is_mine = not left[i] and not is_your_turn and room > 0
    shards[i] = is_mine and shards[i] ~= "yours" and "mine" or "yours"
    if is_mine then finds = finds + 1 end
    return is_mine
  end
  cpu.finds_drop = false
  for i in pairs(view.shards) do
    local x, y = Cells.at(i, view.cols)
    if view:is_free(x, y) then sort(x, y) end
  end
  for _, drop in ipairs(view.drops) do
    if sort(drop.x, drop.y) then cpu.finds_drop = true else shuns[view:index(drop.x, drop.y)] = true end
  end
  cpu.shards, cpu.shard_room, cpu.shuns = shards, room, shuns
  cpu.finds = finds -- how many are its own
  cpu.shards_since = seen
  cpu.left_shards = left -- those you are closer to, for the next time
end

-- How many of its own it would get on the cells with these `indices`, or nil if it had better leave them to
-- you: there is one of yours, or one too many.
function Shards.count(cpu, indices)
  local count = 0
  for _, i in ipairs(indices) do
    local whose = cpu.shards[i]
    if whose == "yours" then return nil end
    if whose then count = count + 1 end
  end
  return count <= cpu.shard_room and count or nil
end

return Shards
