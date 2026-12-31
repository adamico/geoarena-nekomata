-- The job of the CPU Partner, which is the opposite of what you do: it lures while you Capture and
-- something could come for you, and Captures while something is after you. Else its Build decides, and
-- after the Goal it looks for the Door before all that. This decides which of
-- cpu_lure.lua and cpu_capture.lua has its turn, in `cpu.job`: "lure" or "capture".

local Lure = require("src.cpu_lure")
local Search = require("src.cpu_search")
local Tuning = require("src.tuning")

local Job = {}

local STILL = 2 -- for so many seconds after a Capture you count as Capturing: you are on your way to the next
local SURE = 2 -- for how long something has to speak for the end of a lure

-- Is something after you that keeps to you, whatever the CPU does?
local function is_chased(cpu)
  local view, dangers = cpu.view, cpu.dangers
  if view.partner.is_out then return false end
  for _, monster in ipairs(dangers.monsters) do
    if monster.is_after_partner then return true end
  end
  for _, cell in ipairs(view.partner.cells) do
    if dangers.line[view:index(cell.x, cell.y)] then return true end
  end
  return false
end

-- Decide on the job, and find out where to go for a lure, if there is a way to help you with one: `cpu.lure`.
function Job.update(cpu)
  local now, me, partner = cpu.now, cpu.me, cpu.view.partner
  -- It leaves too, and has nobody to lure for, or it looks for the Door.
  if partner.is_out or partner.leaving > 0 or Search.is_on(cpu.view) then
    cpu.job, cpu.lure, cpu.wished_at, cpu.heard_you_at = "capture", nil, nil, nil
    return
  end
  if partner.capturing then cpu.heard_you_at = now end
  local is_capturing = now - (cpu.heard_you_at or -math.huge) <= STILL
  local lures = is_capturing or cpu.build ~= nil and cpu.build.lures
  cpu.lure = lures and Lure.find(cpu) or nil
  local job = cpu.lure and not is_chased(cpu) and "lure" or "capture"
  if job == cpu.job then
    cpu.wished_at = nil
    return
  end
  cpu.wished_at = cpu.wished_at or now
  if job == "capture" and now - cpu.wished_at < SURE then return end
  if now - cpu.job_since < Tuning.cpu_job_time then return end
  if me.capture_left and me.capture_left < Tuning.cpu_nearly_done then return end
  cpu.job, cpu.job_since, cpu.wished_at = job, now, nil
end

return Job
