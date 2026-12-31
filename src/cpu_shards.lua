-- Which of the Shards it knows of the CPU Partner goes for, and which it leaves to you. It knows those that have
-- glinted and those on the floor. It takes one only if it is closer to it than you, and as long as the Slot
-- that lights isn't past the one it wants.

local PowerBar = require("src.power_bar")

local Shards = {}

local FIRST_WISH = "speed" -- until it has a Build it takes Shards up to here: every Build starts there or later
local NEAR_YOU = 4 -- steps. So close to you, a Shard left to you stays yours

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

-- How many steps from the nearest of these `cells` to (x, y). Board 1 has no Pits to walk around.
local function steps_to(cells, x, y)
  local fewest = math.huge
  for _, cell in ipairs(cells) do fewest = math.min(fewest, math.abs(cell.x - x) + math.abs(cell.y - y)) end
  return fewest
end

-- Is its way to the cell (x, y) shorter than yours? One that `was_yours` stays so while you are near, even if the CPU
-- comes past.
local function is_closer(cpu, x, y, was_yours)
  local yours = steps_to(cpu.view.partner.cells, x, y)
  if was_yours and yours <= NEAR_YOU then return false end
  return steps_to(cpu.me.cells, x, y) < yours
end

-- Sort all it knows of: `cpu.shards`, by the index of the cell, says which are "mine" and which "yours".
-- `cpu.shard_room` is how many more it can use, and `cpu.shuns` has the cells where it would pick up one of yours.
function Shards.update(cpu)
  local view = cpu.view
  local room = view.partner.is_out and math.huge or shards_to_wish(cpu)
  local shards, shuns, left, finds = {}, {}, {}, 0
  local function sort(x, y)
    local i = view:index(x, y)
    left[i] = not view.partner.is_out and not is_closer(cpu, x, y, cpu.left_shards and cpu.left_shards[i])
    local is_mine = not left[i] and room > 0
    shards[i] = is_mine and shards[i] ~= "yours" and "mine" or "yours"
    if is_mine then finds = finds + 1 end
    return is_mine
  end
  cpu.finds_drop = false
  for i in pairs(view.shards) do
    local x, y = (i - 1) % view.cols + 1, (i - 1) // view.cols + 1
    if view:is_free(x, y) then sort(x, y) end
  end
  for _, drop in ipairs(view.drops) do
    if sort(drop.x, drop.y) then cpu.finds_drop = true else shuns[view:index(drop.x, drop.y)] = true end
  end
  cpu.shards, cpu.shard_room, cpu.shuns = shards, room, shuns
  cpu.finds = finds -- how many are its own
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
