-- The Boards of World 1, in the order they are played. A Board is only data:
--
--   floor     a picture of its Cells, with "#" where there is a Pit instead.
--             Left out, there are no Pits
--   goal      the Share at which its Door can be found. A Board with a Boss has none:
--             destroying the Boss does the same
--   boss      the kind of Boss to destroy, if there is one
--   armor     the Share below which nothing hurts that Boss, if it has any
--   scarce    if true, no Shards start near you, and Cells you take back bring none
--   first_shards, cells_per_shard   instead of those in tuning.lua, if given: see world_3.lua
--   pressure  by your Share, or by the damage done to the Boss, both from 0 to 1:
--             the most of each kind of Monster at once, and the seconds between
--             two arrivals while there is room for more. `hunter_speed` is how much of
--             their full speed Hunters move at, all of it if left out. After the Goal,
--             time adds to the last step. Two players meet more: see tuning.lua
--
--   collapse  the patches of floor that can Collapse, if any: see world_2.lua
--   start     the Cell you start on, the top left one if left out: see world_3.lua. The second of
--             two players always starts at the bottom right
--   hearts    if true, Hearts come and spread Blight: see world_3.lua
--   blight    if true, only the Boss brings Hearts: see world_3.lua
--
-- Every other number is shared by all Boards, in tuning.lua.

return {
  {
    goal = 0.6,
    pressure = {
      { below = 0.2, dasher = 2, hunter = 0, interval = 3 },
      { below = 0.3, dasher = 2, hunter = 1, hunter_speed = 0.6, interval = 3 },
      { below = 0.4, dasher = 3, hunter = 1, hunter_speed = 0.7, interval = 2.5 },
      { below = 0.5, dasher = 3, hunter = 2, hunter_speed = 0.8, interval = 2 },
      { below = 1, dasher = 4, hunter = 3, hunter_speed = 1, interval = 1.5 },
    },
  },
  {
    goal = 0.6,
    pressure = {
      { below = 0.2, dasher = 3, hunter = 1, hunter_speed = 0.7, interval = 2.5 },
      { below = 0.4, dasher = 4, hunter = 2, hunter_speed = 0.85, interval = 2 },
      { below = 1, dasher = 5, hunter = 4, hunter_speed = 1, interval = 1.5 },
    },
  },
  {
    boss = "stomper",
    armor = 0.3,
    scarce = true,
    -- Board 2's build-up. The last step comes with the second Stomp that hurts the Stomper.
    pressure = {
      { below = 0.2, dasher = 3, hunter = 1, hunter_speed = 0.7, interval = 2.5 },
      { below = 0.4, dasher = 4, hunter = 2, hunter_speed = 0.85, interval = 2 },
      { below = 1, dasher = 5, hunter = 4, hunter_speed = 1, interval = 1.5 },
    },
  },
}
