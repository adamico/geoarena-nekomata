-- The search for the shortest way from cell to cell, for whoever walks on the grid.

local Walker = require("src.walker")

local Search = {}

-- Spreads out from `start`, an { x, y }, one step at a time. `may_enter(x, y, from)` says if a
-- step from the spot `from` can go there. `visit(spot)` gets every spot, the nearest first, and
-- ends the search by returning true. A spot has `x` and `y`, the `steps` it takes, the spot
-- `before` it, and the `first` step of its way, one of `sides`. Those come in the order to try
-- them, if some are better than others.
function Search.spread(start, may_enter, visit, sides)
  local seen = { [start.y * 1000 + start.x] = true }
  local queue, place = { { x = start.x, y = start.y, steps = 0 } }, 1
  while queue[place] do
    local spot = queue[place]
    place = place + 1
    if visit(spot) then return end
    for _, side in ipairs(sides or Walker.SIDES) do
      local x, y = spot.x + side[1], spot.y + side[2]
      local key = y * 1000 + x
      if not seen[key] and may_enter(x, y, spot) then
        seen[key] = true
        table.insert(queue, { x = x, y = y, steps = spot.steps + 1, before = spot, first = spot.first or side })
      end
    end
  end
end

return Search
