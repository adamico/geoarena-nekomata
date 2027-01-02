-- What the CPU Partner does to hurt a Boss with you. Which Boss it is matters only here: each has its own list of
-- parts, and the first that has a plan gets its way. A part has
--   choose(cpu)   returns nil, or a plan: see CHOICES in cpu.lua
--   update(cpu)   if it has one, runs before every decision, also while another choice gets its way
-- And each has a module for what the CPU says about it, whose `tell(cpu)` runs after those.

local PARTS = { -- by the kind of the Boss
  stomper = { require("src.cpu_fill"), require("src.cpu_call") },
}

local WORDS = { -- by kind too
  stomper = require("src.cpu_stomper_words"),
}

local Boss = {}

local function parts_of(cpu)
  return cpu.view.boss and PARTS[cpu.view.boss.kind] or {}
end

function Boss.update(cpu)
  cpu.fill, cpu.fill_news, cpu.gaps = nil, nil, nil
  for _, part in ipairs(parts_of(cpu)) do
    if part.update then part.update(cpu) end
  end
end

-- Says what there is to do, if there is something new.
function Boss.tell(cpu)
  local words = WORDS[cpu.view.foe]
  if words then words.tell(cpu) end
end

function Boss.choose(cpu)
  for _, part in ipairs(parts_of(cpu)) do
    local plan = part.choose(cpu)
    if plan then return plan end
  end
  return nil
end

return Boss
