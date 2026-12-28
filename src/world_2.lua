-- The Boards of World 2, whose floor changes, in the order a Run plays them after World 1.
-- They are data like those in boards.lua, and have:
--
--   collapse  the patches of floor that can Collapse, each { x, y, w, h } from its top
--             left Cell: one of the `bridges` as a whole, or a part of one of the `halls`.
--             With `bridges_stay` only the halls do, until something else takes a bridge
--
-- Their `pressure` can also bring the `exploder`, which needs a `collapse`.

local Boards = require("src.boards")

-- Every Board has two halls and two bridges, each time laid out in another way. The bridges are
-- 3 Cells wide, so that a Square can be Safe there and the Gatekeeper fits.
local SIDE_BY_SIDE = {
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
  bridges = { { x = 8, y = 2, w = 4, h = 3 }, { x = 8, y = 7, w = 4, h = 3 } },
  halls = { { x = 1, y = 1, w = 7, h = 10 }, { x = 12, y = 1, w = 7, h = 10 } },
}

local ONE_ABOVE_THE_OTHER = {
  floor = {
    "..................",
    "..................",
    "..................",
    "..................",
    "###...######...###",
    "###...######...###",
    "..................",
    "..................",
    "..................",
    "..................",
  },
  bridges = { { x = 4, y = 5, w = 3, h = 2 }, { x = 13, y = 5, w = 3, h = 2 } },
  halls = { { x = 1, y = 1, w = 18, h = 4 }, { x = 1, y = 7, w = 18, h = 4 } },
}

local AROUND_A_PIT = {
  floor = {
    "..................",
    "..................",
    "..................",
    ".......####.......",
    ".......####.......",
    ".......####.......",
    ".......####.......",
    "..................",
    "..................",
    "..................",
  },
  bridges = { { x = 8, y = 1, w = 4, h = 3 }, { x = 8, y = 8, w = 4, h = 3 } },
  halls = { { x = 1, y = 1, w = 7, h = 10 }, { x = 12, y = 1, w = 7, h = 10 } },
}

return {
  {
    floor = SIDE_BY_SIDE.floor,
    goal = 0.6,
    pressure = Boards[2].pressure,
    collapse = { bridges = SIDE_BY_SIDE.bridges, halls = SIDE_BY_SIDE.halls },
  },
  {
    floor = ONE_ABOVE_THE_OTHER.floor,
    goal = 0.6,
    pressure = {
      { below = 0.2, dasher = 3, hunter = 1, exploder = 1, hunter_speed = 0.7, interval = 2.5 },
      { below = 0.4, dasher = 4, hunter = 2, exploder = 1, hunter_speed = 0.85, interval = 2 },
      { below = 1, dasher = 5, hunter = 4, exploder = 2, hunter_speed = 1, interval = 1.5 },
    },
    collapse = { bridges = ONE_ABOVE_THE_OTHER.bridges, halls = ONE_ABOVE_THE_OTHER.halls },
  },
  {
    floor = AROUND_A_PIT.floor,
    boss = "gatekeeper",
    armor = 0.3,
    scarce = true,
    -- The Stomper's build-up, with an Exploder from the first fall on.
    pressure = {
      { below = 0.2, dasher = 3, hunter = 1, hunter_speed = 0.7, interval = 2.5 },
      { below = 0.4, dasher = 4, hunter = 2, exploder = 1, hunter_speed = 0.85, interval = 2 },
      { below = 1, dasher = 5, hunter = 4, exploder = 1, hunter_speed = 1, interval = 1.5 },
    },
    collapse = { bridges = AROUND_A_PIT.bridges, halls = AROUND_A_PIT.halls, bridges_stay = true },
  },
}
