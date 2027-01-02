-- The CPU Partner, who plays the second seat of a Run for two. It gives the same kind of intent as
-- a device, so the rules don't know that it is there. It reads the Round and never writes to it, and
-- draws nothing, plays nothing and never reads `input`. One of these lasts for one Board: see Cpu.after.
--
--   cpu_sight.lua    what it knows: the screen as it was a moment ago, and its own body as it is now
--   cpu_dangers.lua  how soon something could hurt a body in some place
--   cpu_stomp.lua    what the Stomper does to a body, and when
--   cpu_ghost.lua    where the Ghost will slide
--   cpu_search.lua   where the Door may still be
--   cpu_way.lua      the ways over the Board for its whole Form
--   cpu_build.lua    what it buys
--   cpu_shards.lua   which Shards it goes for, and which it leaves to you
--   cpu_laser.lua    what it shoots at
--   cpu_job.lua      whether it lures or Captures
--   cpu_escape.lua, cpu_room.lua, cpu_leave.lua, cpu_crush.lua, cpu_boss.lua, cpu_lure.lua, cpu_capture.lua,
--   cpu_evade.lua    what it can do: see CHOICES
--   cpu_fill.lua     how it fills the shadow of the Stomper, for cpu_boss.lua
--   cpu_call.lua     how it leaves gaps to you and calls the Stomper to them, for cpu_boss.lua
--   cpu_stomper_words.lua   when it says what about the Stomper, for cpu_boss.lua
--
-- Of these, only cpu_sight.lua touches the Round. (cpu_words.lua does too, but that is drawing, for view.lua.)
-- All others get what they know from the `cpu`:
--
--   view     what the screen showed, from cpu_sight.lua
--   me       its own body, as it is now
--   dangers  those in the view
--   search   where the Door may still be, once it hides
--   news     the events of the Round it has noticed since its last decision
--   now      seconds since the Board began
--   job      "lure" or "capture", from cpu_job.lua
--   lure     the plan to lure a Monster now, or nil if there is none: see cpu_job.lua
--   leads    the Monster it lures, by its `id` in the view, or nil. See cpu_lure.lua
--   fill, fill_news  the plan to fill the Stomper's shadow with you, and when that begins and ends: see cpu_fill.lua
--   gaps, areas, called_at       the Cells it leaves to you for the Stomper, and when it last began to call that there:
--                                see cpu_call.lua
--   you_captured_at  when it last saw you Capture, or nil. See Cpu:do_you_play
--   build, wants     what it buys, and the Slot to buy next: see cpu_build.lua
--   shards, shard_room, shuns    whose the Shards are: see cpu_shards.lua
--   finds, finds_drop            how many of them are its own, and is one of those on the floor?
--   lane     the cells to keep clear of for a while, by index, or nil: see cpu_room.lua
--   says     what it says to you in this update, by its name in cpu_words.lua, or nil
--   plan     what it does now: see CHOICES
--   aim      where it shoots, { x, y }, or nil
--   leaves_since     when it began to go for the Door, or nil. See cpu_leave.lua
--   dashes_to        its spot on the Door while it goes there without waiting, or nil
--   target   the spot it is going to, or is at, or nil

local Boss = require("src.cpu_boss")
local Build = require("src.cpu_build")
local Controls = require("src.controls")
local Dangers = require("src.cpu_dangers")
local Job = require("src.cpu_job")
local Laser = require("src.cpu_laser")
local Search = require("src.cpu_search")
local Shards = require("src.cpu_shards")
local Sight = require("src.cpu_sight")
local Tuning = require("src.tuning")
local Way = require("src.cpu_way")

local Cpu = {}
Cpu.__index = Cpu

local THINK_TIME = 0.1 -- seconds between two decisions, unless something changes before
local WAYS_FIRST = 300 -- how many spots it finds in the first update of a decision. The rest is for the second

-- What to do next is decided here, and nowhere else: the first of these that has a plan gets its
-- way, so the most urgent comes first. `choose(cpu)` returns nil, or a plan:
--
--   spot     where to go, a spot of cpu_way.lua. Without one it stays where it is
--   hold     should it hold the capture button once it is there?
--   says     the job this plan does: it tells you when that is another than it told you last
--   leads    the Monster it lures with that, by its `id` in the view
local CHOICES = {
  require("src.cpu_escape"),
  require("src.cpu_room"),
  require("src.cpu_leave"),
  require("src.cpu_crush"),
  Boss,
  require("src.cpu_lure"),
  require("src.cpu_capture"),
  require("src.cpu_evade"),
}

function Cpu.new()
  return setmetatable({
    sight = Sight.new(), search = Search.new(), now = 0, plan = {}, news = {}, heard = {}, thought_at = -math.huge,
    job = "capture", job_since = -math.huge, told = "capture", said_at = -math.huge,
  }, Cpu)
end

-- The one for the next Board of a Run: it knows nothing of it yet, and goes on with its Build.
function Cpu.after(before)
  local cpu = Cpu.new()
  for _, name in ipairs({ "build", "last_answer", "has_begun_build", "has_told_build" }) do cpu[name] = before[name] end
  return cpu
end

-- Goes over all spots its body can get to, the easiest to reach first: see cpu_way.lua. Several look at them for
-- each decision, so they are kept until the next, or until there is another lane to keep clear of.
function Cpu:spread(visit)
  local known = self.spots
  if not known or known.lane ~= self.lane then
    known = { lane = self.lane, find_next = Way.spread(self) }
    self.spots = known
  end
  local i = 1
  while true do
    known[i] = known[i] or known.find_next()
    if not known[i] or visit(known[i]) then return end
    i = i + 1
  end
end

-- The first of those spots that `test(spot, cells)` accepts, or nil.
function Cpu:find(test)
  local found
  self:spread(function(spot)
    if test(spot, spot:cells()) then found = spot end
    return found ~= nil
  end)
  return found
end

-- Would a body on these cells be in the way of its Partner?
function Cpu:is_in_lane(cells)
  for _, cell in ipairs(cells) do
    if self.lane and self.lane[self.view:index(cell.x, cell.y)] then return true end
  end
  return false
end

-- Have you Captured lately, or has the Board only just begun?
function Cpu:do_you_play() return self.now - (self.you_captured_at or 0) <= Tuning.cpu_you_play end

-- May it work on hurting the Boss? With the Armor open only if you play, so that the fight stays yours.
function Cpu:may_work_on_boss()
  return self.view.boss ~= nil and (self.view.boss.is_armored or self:do_you_play())
end

-- With few Lives left it doesn't count on you.
function Cpu:is_careful() return self.view.lives <= Tuning.cpu_careful_lives end

local function choose(cpu)
  for _, choice in ipairs(CHOICES) do
    local plan = choice.choose(cpu)
    if plan then return plan end
  end
  -- With nothing to do it waits on Ground.
  if cpu.me.is_safe then return {} end
  return { spot = cpu:find(function(spot, cells)
    return cpu.view:is_all_ground(cells) and cpu.dangers:seconds_to_stomp(spot) == math.huge
  end) }
end

-- What changes of its own body when it takes a step, a Turn or a Hit, or ends a Capture.
local function posture(me)
  return ("%d,%d,%d,%d,%d"):format(me.x, me.y, me.rotation, me.size, me.captured)
end

local function is_time_to_think(cpu)
  local new = posture(cpu.me)
  if new == cpu.posture and cpu.now - cpu.thought_at < THINK_TIME then return false end
  cpu.posture, cpu.thought_at = new, cpu.now
  return true
end

-- Say something, by its name in cpu_words.lua. Returns false if it has just said something else, unless this
-- `is_warning`, which can't wait.
function Cpu:say(name, is_warning)
  if not is_warning and self.now - self.said_at < Tuning.cpu_words_pause then return false end
  self.says, self.said_at = name, self.now
  return true
end

-- Only what it does now, and not while that is only for a moment.
local function tell_job(cpu)
  local says = cpu.plan.says
  if says == cpu.job and says ~= cpu.told and cpu:say(says) then cpu.told = says end
end

-- A decision takes two updates, so that no frame has to wait for all of it. First it looks around...
local function look_around(cpu)
  cpu.spots = nil
  if cpu.view.partner.capturing then cpu.you_captured_at = cpu.now end
  cpu.dangers = Dangers.new(cpu.view, cpu.me)
  cpu.search:hear(cpu.view, cpu.news)
  Build.update(cpu)
  Shards.update(cpu)
  local count = 0
  cpu:spread(function()
    count = count + 1
    return count >= WAYS_FIRST
  end)
end

-- ...and then it chooses. This may add to the `intent`.
local function decide(cpu, intent)
  Job.update(cpu)
  Boss.update(cpu)
  Boss.tell(cpu)
  cpu.plan = choose(cpu)
  cpu.target = cpu.plan.spot
  if Build.is_time_to_buy(cpu) then
    intent.buy = true
    -- With a Piece more, a step could take it into the Stomper, so it looks again before it goes on.
    if cpu.dangers.stomp and cpu.me.slot == "piece" then cpu.target, cpu.plan = nil, {} end
  end
  Build.tell(cpu)
  tell_job(cpu)
  cpu.aim = Laser.aim(cpu)
end

-- The intent for the next update of the `round`, `dt` seconds after the last.
function Cpu:intent(dt, round)
  self.now, self.says = self.now + dt, nil
  local view
  view, self.me = self.sight:look(dt, round)
  local intent = Controls.idle()
  if not view or self.me.is_out then return intent end
  for _, event in ipairs(view.news) do table.insert(self.heard, event) end
  local has_changed = is_time_to_think(self)
  if has_changed then -- also in the middle of a decision, if its body has moved
    self.view, self.is_deciding = view, true
    for _, event in ipairs(self.heard) do table.insert(self.news, event) end
    self.heard = {}
    look_around(self)
  end
  if self.is_deciding and not has_changed then
    decide(self, intent)
    self.is_deciding, self.news = false, {}
  end
  local step = self.target and self.target:next_step(self.me)
  if step then
    intent.move_x, intent.move_y, intent.turn = step.dx, step.dy, step.turn
  else
    intent.capture = self.plan.hold == true
  end
  if self.aim then intent.aim_x, intent.aim_y, intent.capture = self.aim.x, self.aim.y, false end
  return intent
end

return Cpu
