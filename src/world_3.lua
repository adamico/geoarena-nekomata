-- The Boards of World 3, where your Ground is attacked. No Run plays them yet: they are
-- for test pages, and join once Andrea has played the Rival. They are data like those in boards.lua, and have:
--
--   start   the Cell you start on, { x, y }, where the first one is a Pit
--   hearts  if true, Hearts come and spread Blight over your Ground: see blight.lua
--   blight  if true, there can be Blight but no Heart comes by itself: the Boss brings them
--
-- Their `pressure` can also bring the `blighter`, which needs one of the two.

local World2 = require("src.world_2")

return {
  {
    floor = {
      "#####........#####",
      "#####........#####",
      "#####........#####",
      "..................",
      "..................",
      "..................",
      "..................",
      "#####........#####",
      "#####........#####",
      "#####........#####",
    },
    start = { x = 1, y = 4 },
    goal = 0.6,
    pressure = World2[1].pressure,
    hearts = true,
  },
  {
    -- One winding path, with corners at its ends to trap a Blighter in.
    floor = {
      ".....##...........",
      ".....##...........",
      ".....##...........",
      ".....##....##.....",
      ".....##....##.....",
      ".....##....##.....",
      ".....##....##.....",
      "...........##.....",
      "...........##.....",
      "...........##.....",
    },
    goal = 0.6,
    -- That of 2-2, with Blighters in place of the Exploders.
    pressure = {
      { below = 0.2, dasher = 3, hunter = 1, blighter = 1, hunter_speed = 0.7, interval = 2.5 },
      { below = 0.4, dasher = 4, hunter = 2, blighter = 1, hunter_speed = 0.85, interval = 2 },
      { below = 1, dasher = 5, hunter = 4, blighter = 2, hunter_speed = 1, interval = 1.5 },
    },
    hearts = true,
  },
  {
    -- Four Pits, to Shove the Rival into from any side. It is the same for both of you.
    floor = {
      "..................",
      "..................",
      "....##......##....",
      "....##......##....",
      "..................",
      "..................",
      "....##......##....",
      "....##......##....",
      "..................",
      "..................",
    },
    boss = "rival",
    -- Not `scarce` as with the other Bosses: you have to outgrow this one, while it takes back
    -- what you own.
    first_shards = 2,
    cells_per_shard = 4,
    -- The build-up of the other Bosses, with a Blighter from its first lost Form on. It starts
    -- milder than theirs, as the Rival takes the Ground on which you would be Safe.
    pressure = {
      { below = 0.2, dasher = 2, hunter = 1, hunter_speed = 0.7, interval = 4 },
      { below = 0.4, dasher = 4, hunter = 2, blighter = 1, hunter_speed = 0.85, interval = 2 },
      { below = 1, dasher = 5, hunter = 4, blighter = 1, hunter_speed = 1, interval = 1.5 },
    },
    blight = true,
  },
}
