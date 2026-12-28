-- The Boards of World 2, whose floor changes. They aren't part of a Run yet: Andrea plays
-- them on a test page first (issue #34). They are data like those in boards.lua, and have:
--
--   collapse  the patches of floor that can Collapse, each { x, y, w, h } from its top
--             left Cell: one of the `bridges` as a whole, or a part of one of the `halls`

local Boards = require("src.boards")

return {
  {
    floor = {
      ".......####.......",
      "..................",
      "..................",
      "..................",
      ".......####.......",
      ".......####.......",
      "..................",
      "..................",
      "..................",
      ".......####.......",
    },
    goal = 0.6,
    pressure = Boards[2].pressure,
    collapse = {
      bridges = { { x = 8, y = 2, w = 4, h = 3 }, { x = 8, y = 7, w = 4, h = 3 } },
      halls = { { x = 1, y = 1, w = 7, h = 10 }, { x = 12, y = 1, w = 7, h = 10 } },
    },
  },
}
