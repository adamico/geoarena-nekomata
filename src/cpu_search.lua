-- Where the Door may still be, as far as the CPU Partner can tell. All it goes by is the "searched" of each
-- Capture once it hides, its own or yours: how hot it was, and which Cells it took. The Stomper hides it in its crater.

local Cells = require("src.cells")
local Tuning = require("src.tuning")

local Search = {}
Search.__index = Search

-- How far away the Door is, in cells: more than the first and up to the second.
local BANDS = {
  hot = { -1, Tuning.door_hot },
  warm = { Tuning.door_hot, Tuning.door_warm },
  cold = { Tuning.door_warm, math.huge },
}

function Search.new()
  return setmetatable({ ruled_out = {} }, Search) -- cell index -> true, where it can't be
end

local function rule_out(search, view, told)
  local band = BANDS[told.warmth]
  for y = 1, view.rows do
    for x = 1, view.cols do
      local nearest = math.huge
      for _, cell in ipairs(told.cells) do nearest = math.min(nearest, util.vec_dist(cell, { x = x, y = y })) end
      if nearest <= band[1] or nearest > band[2] then search.ruled_out[view:index(x, y)] = true end
    end
  end
end

-- Learn from the events in `news`, which the CPU has noticed since the last time.
function Search:hear(view, news)
  if not view.has_door then
    self.ruled_out = {} -- before the Goal or the last blow, there is no Door yet
    return
  end
  for _, event in ipairs(news) do
    if event.name == "searched" then rule_out(self, view, event.detail) end
  end
end

-- May the Door be under the free Cell (x, y)?
function Search:may_hide(view, x, y)
  if view.crater and not Cells.has(view.crater, x, y) then return false end
  return not self.ruled_out[view:index(x, y)]
end

-- Is there a Door to look for?
function Search.is_on(view)
  return view.has_door and view.door == nil
end

return Search
