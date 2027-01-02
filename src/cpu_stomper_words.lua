-- What the CPU Partner says about the Stomper. Its texts are in cpu_words.lua.

local Cells = require("src.cells")
local Fill = require("src.cpu_fill")
local Tuning = require("src.tuning")

local StomperWords = {}

local function are_you_in_shadow(cpu)
  local you = cpu.view.partner
  if you.is_out then return false end
  for _, cell in ipairs(you.cells) do
    if Cells.has(cpu.view.boss.cells, cell.x, cell.y) then return true end
  end
  return false
end

-- Is it time to warn you, now that it has given up? It often begins again a moment later, so it waits to be sure, but
-- not for so long that you couldn't get away any more. And you may still end it without its help.
local function is_time_to_warn(cpu)
  if not are_you_in_shadow(cpu) then return false end
  local you, stomp = cpu.view.partner, cpu.dangers.stomp
  local way_out = stomp:time_to_clear(you.cells, Tuning.by_rank(Tuning.speed, you.ranks.speed))
  local is_late = stomp.stomp_in <= way_out + Tuning.cpu_warn_before
  if not is_late and cpu.now - cpu.gave_up_at < Tuning.cpu_warn_after then return false end
  local is_busy = you.capturing or you.is_moving
  return not ((is_busy or not is_late) and Fill.can_you_end_it(cpu))
end

-- Runs for every decision, after Fill.update.
function StomperWords.tell(cpu)
  if not cpu.has_told_armor then
    cpu.has_told_armor = true
    if cpu.view.is_armored then cpu:say("armor") end
  end
  local stomp = cpu.dangers.stomp
  if not stomp or not stomp.stomp_in or stomp.is_filled or cpu.fill then
    cpu.gave_up_at = nil
  elseif cpu.fill_news == "gives_up" then
    cpu.gave_up_at = cpu.now
  end
  if cpu.fill_news == "goes" and not cpu.view.boss.is_armored then cpu:say("fill") end
  if cpu.gave_up_at and is_time_to_warn(cpu) then
    cpu:say("get_out", true)
    cpu.gave_up_at = nil
  end
end

return StomperWords
