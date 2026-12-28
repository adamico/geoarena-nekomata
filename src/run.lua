-- One playthrough: Board after Board, until the last one is cleared or your last
-- Life is lost. For two it is a test, with only the first Board. It only decides
-- which Round comes next. The rules of play are all in round.lua.

local Boards = require("src.boards")
local Round = require("src.round")

local Run = {}
Run.__index = Run

-- `boards` is a list like boards.lua, which is played if it is left out. `player_count` is
-- one or two, one if it is left out. Two players only play the first Board.
function Run.new(boards, player_count)
  boards = boards or Boards
  return setmetatable({
    boards = boards,
    place = 1,
    last_place = player_count == 2 and 1 or #boards,
    round = Round.new(boards[1], player_count),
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

-- How things stand: nil while the Round is on, "board_cleared" when another
-- Board follows, "run_cleared" after the last one, or "lost".
function Run:outcome()
  if self.round.outcome ~= "cleared" then return self.round.outcome end
  return self.place < self.last_place and "board_cleared" or "run_cleared"
end

-- Go on to the next Board, with what is left of your Lives and all Ranks of one Power:
-- `kept`, or nil if there was nothing to choose. The rest of what you keep is in player.lua.
-- A Run for two has no such choice, because it ends after its first Board.
function Run:advance(kept)
  self.round.players[1]:keep(kept)
  self.place = self.place + 1
  self.banked, self.earlier = self:score(), self:totals()
  self.round = Round.after(self.boards[self.place], self.round)
end

return Run
