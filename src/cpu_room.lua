-- The CPU Partner makes room when you push into it, and keeps your lane clear for a moment.

local Tuning = require("src.tuning")

local Room = {}

local AHEAD = 3 -- how many steps of yours it leaves free

-- The cells you want to go over, by index.
local function lane_of(view, push)
  local lane = {}
  for steps = 1, AHEAD do
    for _, cell in ipairs(view.partner.cells) do
      local x, y = cell.x + push.dx * steps, cell.y + push.dy * steps
      if view:has(x, y) then lane[view:index(x, y)] = true end
    end
  end
  return lane
end

function Room.choose(cpu)
  local view, me = cpu.view, cpu.me
  for _, event in ipairs(cpu.news) do
    if event.name == "blocked" and event.player == view.partner.number then
      cpu.lane, cpu.lane_until = lane_of(view, event.detail), cpu.now + Tuning.cpu_lane_time
    end
  end
  if cpu.lane and cpu.now > cpu.lane_until then cpu.lane = nil end
  if me.capture_left and me.capture_left < Tuning.cpu_nearly_done then return nil end
  if not cpu:is_in_lane(me.cells) then return nil end
  local spot = cpu:find(function(spot, cells)
    return not cpu:is_in_lane(cells) and cpu.dangers:seconds_to_stomp(spot) > spot.seconds
  end)
  return spot and { spot = spot }
end

return Room
