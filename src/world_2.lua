-- The Boards of World 2, whose floor changes, in the order a Run plays them after World 1.
-- They are data like those in boards.lua, and have:
--
--   collapse  the patches of floor that can Collapse, each { x, y, w, h } from its top
--             left Cell: one of the `bridges` as a whole, or a part of one of the `halls`.
--             With `bridges_stay` only the halls do, until something else takes a bridge
--
-- Their `pressure` can also bring the `exploder`, which needs a `collapse`.

local Boards = require("src.boards")

-- All have the same halls and bridges, so that only the Exploder is new on the second, and
-- the Gatekeeper on the third.
local FLOOR = {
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
}

local COLLAPSE = {
  bridges = { { x = 8, y = 2, w = 4, h = 3 }, { x = 8, y = 7, w = 4, h = 3 } },
  halls = { { x = 1, y = 1, w = 7, h = 10 }, { x = 12, y = 1, w = 7, h = 10 } },
}

return {
  {
    floor = FLOOR,
    goal = 0.6,
    pressure = Boards[2].pressure,
    collapse = COLLAPSE,
  },
  {
    floor = FLOOR,
    goal = 0.6,
    pressure = {
      { below = 0.2, dasher = 3, hunter = 1, exploder = 1, hunter_speed = 0.7, interval = 2.5 },
      { below = 0.4, dasher = 4, hunter = 2, exploder = 1, hunter_speed = 0.85, interval = 2 },
      { below = 1, dasher = 5, hunter = 4, exploder = 2, hunter_speed = 1, interval = 1.5 },
    },
    collapse = COLLAPSE,
  },
  {
    floor = FLOOR,
    boss = "gatekeeper",
    armor = 0.3,
    scarce = true,
    -- The Stomper's build-up, with an Exploder from the first fall on.
    pressure = {
      { below = 0.2, dasher = 3, hunter = 1, hunter_speed = 0.7, interval = 2.5 },
      { below = 0.4, dasher = 4, hunter = 2, exploder = 1, hunter_speed = 0.85, interval = 2 },
      { below = 1, dasher = 5, hunter = 4, exploder = 1, hunter_speed = 1, interval = 1.5 },
    },
    collapse = { bridges = COLLAPSE.bridges, halls = COLLAPSE.halls, bridges_stay = true },
  },
}
