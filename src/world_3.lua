-- The Boards of World 3, where your Ground is attacked. No Run plays them yet: the first one is
-- for a test page. They are data like those in boards.lua, and have:
--
--   start   the Cell you start on, { x, y }, where the first one is a Pit
--   hearts  if true, Hearts come and spread Blight over your Ground: see blight.lua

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
}
