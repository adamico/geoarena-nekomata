-- The egg of a Blighter. It lies on Blight, breaks as soon as anything touches it, and hatches
-- into larvae if you let it. Once its cell isn't Blight any more it is gone.
-- Positions are in cells from the board's top left corner.

local Larva = require("src.larva")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Egg = {
  kind = "egg", mood = "lying", on_grid = true, is_harmless = true, is_fragile = true, is_in_cell = Walker.is_in_cell,
}
Egg.__index = Egg

function Egg.new(x, y)
  x, y = Walker.centre_of(x), Walker.centre_of(y)
  return setmetatable({
    x = x, y = y,
    goal_x = x, goal_y = y,
    angle = 0,
    toughness = Tuning.egg_toughness,
    flash = 0,
    left = Tuning.egg_time, -- until it hatches
  }, Egg)
end

function Egg:bounce() end

-- The first larva stays, and the others crawl to the cells around it.
local function hatch(egg, round)
  egg.dead = true
  round:emit("hatched", egg.x, egg.y)
  local spots = { { 0, 0 }, table.unpack(Walker.SIDES) }
  local count = 0
  for _, side in ipairs(spots) do
    local x, y = egg.x + side[1], egg.y + side[2]
    if count < Tuning.brood and (count == 0 or Walker.can_enter(egg, round, x, y)) then
      local larva = Larva.new(egg.x, egg.y)
      larva.goal_x, larva.goal_y = x, y
      table.insert(round.monsters, larva)
      count = count + 1
    end
  end
end

function Egg:update(dt, round)
  self.flash = math.max(0, self.flash - dt)
  if not round:is_blight_at(self.x, self.y) then
    self.dead = true
    round:emit("squashed", self.x, self.y)
    return
  end
  self.left = self.left - dt
  if self.left <= 0 then hatch(self, round) end
end

return Egg
