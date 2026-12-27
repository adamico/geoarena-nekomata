-- One playthrough: Board after Board, until the last one is cleared or your last
-- Life is lost. It only decides which Round comes next. The rules of play are
-- all in round.lua.

local Boards = require("src.boards")
local Round = require("src.round")

local Run = {}
Run.__index = Run

function Run.new()
  return setmetatable({
    place = 1,
    round = Round.new(Boards[1]),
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
  return self.place < #Boards and "board_cleared" or "run_cleared"
end

-- Go on to the next Board, with the same player, who keeps all Ranks of one Power:
-- `kept`, or nil if there was nothing to choose. The rest of what they keep is in player.lua.
function Run:advance(kept)
  self.round.player:keep(kept)
  self.place = self.place + 1
  self.banked, self.earlier = self:score(), self:totals()
  self.round = Round.new(Boards[self.place], self.round.player)
end

return Run
