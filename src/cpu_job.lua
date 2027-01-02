-- The job of the CPU Partner. It is there to raise the Share, so it Captures, or looks for the Door after the
-- Goal. Only while you Capture and something could come for you, it lures: for a moment, and then it Captures
-- again for longer before the next time. It doesn't while the shadow of the Stomper shows. This decides which of
-- cpu_lure.lua and cpu_capture.lua has its turn, in `cpu.job`: "lure" or "capture".

local Lure = require("src.cpu_lure")
local Search = require("src.cpu_search")
local Tuning = require("src.tuning")

local Job = {}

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
  -- A shadow matters more, for both of you.
  if cpu.view.boss and cpu.view.boss.place == "shadow" then
    if cpu.job == "lure" then cpu.job_since = now end
    cpu.job, cpu.lure, cpu.wished_at = "capture", nil, nil
    return
  end
  local is_capturing = now - (cpu.heard_you_at or -math.huge) <= Tuning.cpu_still_capturing
  local since = now - cpu.job_since
  local has_time = cpu.job == "lure" and since < Tuning.cpu_lure_time or cpu.job ~= "lure" and since >= Tuning.cpu_lure_rest
  cpu.lure = is_capturing and has_time and Lure.find(cpu) or nil
  local job = cpu.lure and not is_chased(cpu) and "lure" or "capture"
  if job == cpu.job then
    cpu.wished_at = nil
    return
  end
  cpu.wished_at = cpu.wished_at or now
  if job == "capture" and since < Tuning.cpu_lure_time and now - cpu.wished_at < Tuning.cpu_lure_end then return end
  if me.capture_left and me.capture_left < Tuning.cpu_nearly_done then return end
  cpu.job, cpu.job_since, cpu.wished_at = job, now, nil
end

return Job
