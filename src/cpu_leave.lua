-- The CPU Partner leaves through the Door once you hold on it or are Out. If something would get it on its way,
-- or before it is Out, it waits for a better moment, but it gets less careful the longer that takes.

local Cells = require("src.cells")
local Escape = require("src.cpu_escape")
local Evade = require("src.cpu_evade")
local Tuning = require("src.tuning")

local Leave = {}

local SPARE = 0.2 -- seconds it wants to be ahead of what comes

-- The spot on the Door, or as near to it as it can get while you stand there.
local function way_to(cpu, door)
  local best, nearest = nil, math.huge
  return cpu:find(function(spot, cells)
    local distance = math.abs(spot.x - door.x) + math.abs(spot.y - door.y)
    if distance < nearest then best, nearest = spot, distance end
    return Cells.has(cells, door.x, door.y)
  end) or best
end

-- How long it has to hold still on the Door from there.
local function time_there(cpu, spot)
  local capture = #cpu.view:free_among(spot:cells()) > 0 and cpu.me.capture_time or 0
  return capture + Tuning.leave_time
end

-- Can it go to that `spot` and leave, before anything gets it? `care` is how sure it wants to be, from 0 to 1.
local function is_clear(cpu, spot, care)
  local needed = (spot.seconds + time_there(cpu, spot) + SPARE) * care
  if cpu.dangers:seconds_to(spot, 0, needed) < needed then return false end
  return Escape.can_pass(cpu, spot, care)
end

-- The last spot on the way that can be got to over Ground.
local function last_ground(cpu, spot)
  local last
  while spot do
    if not cpu.view:is_all_ground(spot:cells()) then last = nil else last = last or spot end
    spot = spot.before
  end
  return last
end

function Leave.choose(cpu)
  cpu.dashes_to = nil
  local door, partner, me = cpu.view.door, cpu.view.partner, cpu.me
  if not door or not (partner.is_out or partner.leaving > 0) then
    cpu.leaves_since = nil
    return nil
  end
  cpu.leaves_since = cpu.leaves_since or cpu.now
  -- What is left to Capture under it goes first, and then it takes a new press.
  if Cells.has(me.cells, door.x, door.y) then return { hold = me.touches_free or me.has_let_go } end
  local spot = way_to(cpu, door)
  local care = math.max(0, 1 - (cpu.now - cpu.leaves_since) / Tuning.cpu_leave_patience)
  local is_on_ground = cpu.view:is_all_ground(me.cells)
  if not is_on_ground or not spot or is_clear(cpu, spot, care) then
    cpu.dashes_to = spot
    return { spot = spot }
  end
  return Evade.choose(cpu) or { spot = last_ground(cpu, spot) }
end

return Leave
