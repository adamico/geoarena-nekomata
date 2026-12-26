-- The Multiplier of your Points, and how long before it drops. The Spree is the time
-- it is above one. This only knows what it is told: which kills and Captures count is
-- up to round.lua.

local Tuning = require("src.tuning")

local Spree = {}
Spree.__index = Spree

function Spree.new()
  return setmetatable({
    multiplier = 1,
    highest = 1, -- so far
    left = 0, -- seconds until it drops a step, while it is above one
  }, Spree)
end

function Spree:refill()
  self.left = Tuning.spree_time
end

-- Returns true unless it was at its highest already.
function Spree:raise(steps)
  local before = self.multiplier
  self.multiplier = math.min(Tuning.max_multiplier, before + steps)
  self.highest = math.max(self.highest, self.multiplier)
  self:refill()
  return self.multiplier > before
end

function Spree:finish()
  self.multiplier = 1
end

-- Returns true when the time runs out and it drops a step.
function Spree:update(dt)
  if self.multiplier == 1 then return false end
  self.left = self.left - dt
  if self.left > 0 then return false end
  self.multiplier = self.multiplier - 1
  self:refill()
  return true
end

return Spree
