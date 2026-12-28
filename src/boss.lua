-- What every Boss shares, and all that a new one needs. Nothing else asks which Boss it is.
--
-- Its rules are a module of their own, listed by kind in `BOSSES` in round.lua, that falls
-- back on this one. The Round keeps what is the same for all: the armor, the damage as the
-- progress of its board, the calm after the last blow, and the Door. A Boss has
--   kind, full_toughness, toughness
--   mood               what it is up to, for its drawing
--   update(dt, round)  everything it does, also what it does to you and to the Monsters. It
--                      still runs in the calm after the last blow, where it can't hurt you
--   cells(), covers(x, y), centre()   where it is, also while it isn't on the floor
--   is_on_floor()      can it be touched and shot?
--   blocks(x, y)       is it in the way of Monsters on that cell? The one here will do for
--                      most
--   is_touched_by(point, radius), struck(round)   for your shots
--   life_lost(round)   you have just lost a Life, to whatever it was, and start again
-- When it is hurt it lowers its `toughness`. After the last blow it calls
-- `round:destroy_boss()`, and `round:hide_door_under(cells)` at once or later. A new one gets
-- the `board`.
--
-- How it looks and sounds is listed by kind in three other places:
--   view.lua      a module that draws it, with a function for each layer it needs. They all
--                 get (round, juice). From the bottom up:
--                   on_floor       right on the floor
--                   under_lines    under the lines of the Dashers
--                   under_player   over those lines
--                   body           between the Monsters that walk and those that fly
--                   over_monsters  over them all
--   feedback.lua  a module with
--                   reactions      by event, for its own events and on top of the shared ones
--                   killers        the text for each `killer` that costs a Life
--                   above(event)   where a text goes that shows over it
--                   beside(event, round)   where the text of a lost Life goes, if not right
--                                  where you were
--                   update(juice, round)   every frame, for hints that no event brings
--   music.lua     its song, with a section for its armor `closed` and one for `open`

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

function Boss:blocks(x, y)
  return self:is_on_floor() and self:covers(x, y)
end

-- Push you out from under it. That costs a Life unless you are `safe`, and `killer` says
-- what took it.
function Boss:push_out(round, safe, killer)
  local player = round.player
  if player.invulnerable <= 0 and not safe then round:hurt_player(killer) end
  if round:is_under_boss() then -- a lost Life may have moved you already
    player:push_out(round.board, function(x, y) return self:covers(x, y) end)
  end
end

return Boss
