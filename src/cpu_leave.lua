-- The CPU Partner leaves through the Door once you hold on it or are Out.

local Leave = {}

local function covers(cells, door)
  for _, cell in ipairs(cells) do
    if cell.x == door.x and cell.y == door.y then return true end
  end
  return false
end

-- The spot on the Door, or as near to it as it can get while you stand there.
local function way_to(cpu, door)
  local best, nearest = nil, math.huge
  return cpu:find(function(spot, cells)
    local distance = math.abs(spot.x - door.x) + math.abs(spot.y - door.y)
    if distance < nearest then best, nearest = spot, distance end
    return covers(cells, door)
  end) or best
end

function Leave.choose(cpu)
  local door, partner, me = cpu.view.door, cpu.view.partner, cpu.me
  if not door or not (partner.is_out or partner.leaving > 0) then return nil end
  if not covers(me.cells, door) then return { spot = way_to(cpu, door) } end
  -- What is left to Capture under it goes first, and then it takes a new press.
  return { hold = me.touches_free or me.has_let_go }
end

return Leave
