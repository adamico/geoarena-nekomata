-- What every Boss shares, and all that a new one needs. Nothing else asks which Boss it is.
--
-- Its rules are a module of their own, listed by kind in `BOSSES` in round.lua, that falls
-- back on this one. The Round keeps what is the same for all: the armor, the damage as the
-- progress of its board, the calm after the last blow, and the Door. A Boss has
--   kind, full_toughness, toughness
--   side               how many cells it is wide and high, unless it has `cells`, `covers`,
--                      `cells_centre` and `is_touched_by` of its own
--   x, y               the top left cell of its body, or its Pivot if it has no `side`. As with yours they change at once when a
--                      step starts, and `glide` slides the body there from (from_x, from_y)
--   mood               what it is up to, for its drawing
--   update(dt, round)  everything it does, also what it does to you and to the Monsters. It
--                      still runs in the calm after the last blow, where it can't hurt you
--   is_on_floor()      can it be touched and shot?
--   struck(round, shooter)   a shot of that player has hit it
--   marks, passed      the shares of yours that cost it a Form, if any do, and by their place
--                      which of them do so now
--   life_lost(round, player)   that player has just lost a Life, to whatever it was, and starts again
-- and from here, where it doesn't need its own:
--   cells(), covers(x, y), cells_centre(), trail(), centre()   where it is, also while it
--                      isn't on the floor
--   blocks(x, y)       is it in the way of Monsters on that cell?
--   is_touched_by(point, radius)   for your shots
--   threatens(round, player)   is that player where it may push them?
--   time_to_heart()    seconds until it leaves a Heart, which ends the one there is
--   warned(round)      where the screen shows that it is about to hurt you, as a list of areas in cells, each
--                      { left, top, right, bottom }. No words go over them
--   holds(patch)       must that patch wait before it falls?
--   obstacle(round, player)   what it puts in the way of that player's body: a table with
--                      `covers(x, y)`, and `give_way(cells, dx, dy)` for a step of theirs onto
--                      those cells, which returns true if there is room now. Nil if they can
--                      walk under it
--   timed(time, after), set_wait(time), wait_over(dt)   how long it stays in its mood
-- When it is hurt it lowers its `toughness`. After the last blow it calls
-- `round:destroy_boss()`, and `round:hide_door_under(cells)` at once or later. A new one gets
-- the `board` and the `players`.
--
-- How it looks and sounds is listed by kind in three other places:
--   view.lua      a module that draws it, with a function for each layer it needs. They all
--                 get (round, juice). From the bottom up:
--                   on_floor       right on the floor
--                   under_lines    under the lines of the Dashers
--                   under_player   over those lines
--                   body           between the Monsters that walk and those that fly
--                   over_monsters  over them all
--                 and `colors`, its `fill` and `edge`, and the `warning` under its name, if they
--                 aren't those of the first two
--   feedback.lua  a module with
--                   reactions      by event, for its own events and on top of the shared ones
--                   killers        the text for each `killer` that costs a Life
--                   causes         the same as a sentence for the last card, at most 31 letters,
--                                  also for its Hits that don't always cost one
--                   above(event)   where a text goes that shows over it
--                   beside(event, round)   where the text of a lost Life goes, if not right
--                                  where you were
--                   update(juice, round)   every frame, for hints that no event brings
--   music.lua     its song, with a section for its armor `closed` and one for `open`

local Board = require("src.board")
local Patch = require("src.patch")
local Tuning = require("src.tuning")
local Walker = require("src.walker")

local Boss = {}
Boss.__index = Boss

-- Every number that changes with the damage done is a list from unhurt on.
function Boss:by_damage(list)
  return list[self.full_toughness - self.toughness + 1]
end

-- From 0, unhurt, to 1, destroyed.
function Boss:damage()
  return (self.full_toughness - self.toughness) / self.full_toughness
end

-- The cells it is on, or will come down on.
function Boss:cells()
  return Patch.cells(Patch.square(self.x, self.y, self.side))
end

function Boss:covers(x, y)
  return Patch.covers(Patch.square(self.x, self.y, self.side), x, y)
end

-- How far the body still trails its cells, in cells.
function Boss:trail()
  local behind = 1 - self.glide
  return (self.from_x - self.x) * behind, (self.from_y - self.y) * behind
end

-- The middle of its cells, in cells from the board's top left corner.
function Boss:cells_centre()
  return Patch.centre(Patch.square(self.x, self.y, self.side))
end

-- The middle of its body, which may still be sliding there.
function Boss:centre()
  local x, y = self:cells_centre()
  local tx, ty = self:trail()
  return x + tx, y + ty
end

function Boss:is_touched_by(point, radius)
  local x, y = self:centre()
  local reach = self.side / 2 + radius
  return self:is_on_floor() and math.abs(point.x - x) <= reach and math.abs(point.y - y) <= reach
end

function Boss:holds()
  return false
end

-- A mood that lasts for the number `time` of tuning.lua and ends with `after(boss, round)`, which
-- returns the next one. Until it does it is asked again every frame.
function Boss.timed(time, after)
  return {
    enter = function(boss) boss:set_wait(Tuning[time]) end,
    update = function(boss, dt, round)
      if boss:wait_over(dt) then return after(boss, round) end
    end,
  }
end

function Boss:threatens()
  return false
end

function Boss:warned()
  return {}
end

function Boss:time_to_heart()
  return math.huge
end

function Boss:obstacle()
  return nil
end

function Boss:set_wait(time)
  self.wait, self.wait_time = time, time
end

function Boss:wait_over(dt)
  self.wait = self.wait - dt
  return self.wait <= 0
end

function Boss:blocks(x, y)
  return self:is_on_floor() and self:covers(x, y)
end

-- The Monsters that walk give way to it, to the nearest free cell. An egg stays where it lies.
function Boss:make_way(round)
  for _, monster in ipairs(round.monsters) do
    local is_in_way = false
    for _, cell in ipairs(self:cells()) do is_in_way = is_in_way or monster:is_in_cell(cell.x, cell.y) end
    if is_in_way and not monster.is_shotproof then
      monster:bounce(0, 0, round)
      if self:covers(monster.goal_x + 0.5, monster.goal_y + 0.5) then
        local nearest = math.huge
        for y = 0.5, Board.ROWS do
          for x = 0.5, Board.COLS do
            local distance = util.vec_dist(monster, { x = x, y = y })
            if distance < nearest and round:is_open_at(x, y) and not Walker.is_taken(monster, round, x, y) then
              nearest, monster.goal_x, monster.goal_y = distance, x, y
            end
          end
        end
      end
    end
  end
end

-- Push that player out from under it. That costs a Life unless they are `safe`, and `killer`
-- says what took it.
function Boss:push_out(round, player, safe, killer)
  if player.invulnerable <= 0 and not safe then round:hurt_player(player, killer) end
  if round:is_under_boss(player) then -- a lost Life may have moved them already
    player:push_out(round.board, function(x, y) return self:covers(x, y) end)
  end
end

return Boss
