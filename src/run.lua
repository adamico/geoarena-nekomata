-- One playthrough: World after World, Board after Board, until the last one is cleared
-- or your last Life is lost. For two it is a test, with only the first two Boards. It only
-- decides which Round comes next. The rules of play are all in round.lua.

local Round = require("src.round")

local WORLDS = { require("src.boards"), require("src.world_2"), require("src.world_3") }

local Run = {}
Run.__index = Run

-- `player_count` is one or two. `worlds` is a list of Worlds, each a list like boards.lua:
-- those of the game if it is left out. Two players only play the first two Boards of the
-- first: the CPU Partner knows nothing of a Boss yet.
function Run.new(player_count, worlds)
  worlds = worlds or WORLDS
  if player_count == 2 then worlds = { { worlds[1][1], worlds[1][2] } } end
  return setmetatable({
    worlds = worlds,
    world = 1,
    place = 1, -- of the Board in its World
    round = Round.new(worlds[1][1], player_count),
    banked = 0, -- Points of the Boards before this one...
    earlier = { time = 0, hits = 0 }, -- ...and their stats
  }, Run)
end

function Run:score()
  return self.banked + self.round.points
end

-- The time and the Hits of the whole Run so far.
function Run:totals()
  local stats = self.round.stats
  return { time = self.earlier.time + stats.time, hits = self.earlier.hits + stats.hits }
end

-- How things stand: nil while the Round is on, "lost", or once it is cleared
-- "board_cleared" when another Board of its World follows, "world_cleared" when another
-- World does, and "run_cleared" when nothing does.
function Run:outcome()
  if self.round.outcome ~= "cleared" then return self.round.outcome end
  if self.place < #self.worlds[self.world] then return "board_cleared" end
  return self.world < #self.worlds and "world_cleared" or "run_cleared"
end

-- Go on to the next Board, with what is left of your Lives and all Ranks of one Power:
-- the one given for each player, in order, or nil if there was nothing to choose. The rest of
-- what you keep is in player.lua.
function Run:advance(...)
  local kept = { ... }
  for number, player in ipairs(self.round.players) do player:keep(kept[number]) end
  self.place = self.place + 1
  if self.place > #self.worlds[self.world] then self.world, self.place = self.world + 1, 1 end
  self.banked, self.earlier = self:score(), self:totals()
  self.round = Round.after(self.worlds[self.world][self.place], self.round)
end

return Run
