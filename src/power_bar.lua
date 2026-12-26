-- The Power Bar: what shards are spent on. A Slot's place in the row is its
-- price, so reordering the list is all it takes to change the prices.

local PowerBar = {}
PowerBar.__index = PowerBar

PowerBar.SLOTS = { "piece", "speed", "capture", "laser", "shield" }

function PowerBar.new()
  return setmetatable({ lit = 0 }, PowerBar) -- the place of the lit slot, 0 for none
end

-- The name of the lit slot, or nil.
function PowerBar:slot()
  return PowerBar.SLOTS[self.lit]
end

-- Spend a shard: light the next slot, and after the last the first again.
function PowerBar:advance()
  self.lit = self.lit % #PowerBar.SLOTS + 1
end

function PowerBar:clear()
  self.lit = 0
end

return PowerBar
