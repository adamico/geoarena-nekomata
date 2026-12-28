-- The outlines of the Monsters, and how they change shape with their mood. An
-- outline is a list of points around the middle of the Monster, in pixels, going
-- right when it faces right. All outlines of one kind have as many points, so
-- that each point can slide to its place in the next one.

local Outlines = {}

-- A hexagon, a little wide so that it doesn't pass for a circle. Its six corners
-- grow into spikes: every second point is a corner.
local HEXAGON = {
  { 8, 0 }, { 6, 3.5 }, { 4, 7 }, { 0, 7 }, { -4, 7 }, { -6, 3.5 },
  { -8, 0 }, { -6, -3.5 }, { -4, -7 }, { 0, -7 }, { 4, -7 }, { 6, -3.5 },
}
local SPIKED = {
  { 11, 0 }, { 5.2, 3 }, { 5.5, 9.5 }, { 0, 6 }, { -5.5, 9.5 }, { -5.2, 3 },
  { -11, 0 }, { -5.2, -3 }, { -5.5, -9.5 }, { 0, -6 }, { 5.5, -9.5 }, { 5.2, -3 },
}

-- The nose, a rear corner, the notch between the rear corners, the other corner.
local TRIANGLE = { { 9, 0 }, { -6, 7 }, { -6, 0 }, { -6, -7 } }
local SQUASHED = { { 5, 0 }, { -8, 10 }, { -5, 0 }, { -8, -10 } }
local DART = { { 14, 0 }, { -12, 6 }, { -6, 0 }, { -12, -6 } }

-- Round, from twelve straight sides.
local function ball(radius)
  local points = {}
  for i = 1, 12 do
    local corner = util.vec_from_angle(i * math.pi / 6, radius)
    points[i] = { corner.x, corner.y }
  end
  return points
end
local BALL, SWOLLEN = ball(7), ball(11.5)

local SQUARE = { { 7, 7 }, { -7, 7 }, { -7, -7 }, { 7, -7 } }
local SWEPT = { { 8, 5 }, { -8, 8 }, { -8, -8 }, { 8, -5 } } -- narrow in front

local OVAL = { { 0, -5 }, { 3, -2 }, { 4, 1 }, { 2, 4 }, { -2, 4 }, { -4, 1 }, { -3, -2 } }
local LARVA = { { 5, 0 }, { 1, 4 }, { -5, 2 }, { -5, -2 }, { 1, -4 } } -- a drop, its head in front

-- The outline for each mood, and how fast it gets there: a rate of 10 covers
-- two thirds of the way in a tenth of a second.
local BY_MOOD = {
  hunter = {
    roaming = { points = HEXAGON, rate = 16 },
    curious = { points = HEXAGON, rate = 16 },
    angry = { points = SPIKED, rate = 20 },
  },
  dasher = {
    roaming = { points = TRIANGLE, rate = 12 },
    lining_up = { points = TRIANGLE, rate = 12 },
    aiming = { points = SQUASHED, rate = 8 },
    dashing = { points = DART, rate = 30 },
    resting = { points = TRIANGLE, rate = 12 },
  },
  exploder = {
    roaming = { points = BALL, rate = 12 },
    coming = { points = BALL, rate = 12 },
    swelling = { points = SWOLLEN, rate = 4 },
    resting = { points = BALL, rate = 12 },
  },
  blighter = {
    roaming = { points = SQUARE, rate = 12 },
    fleeing = { points = SWEPT, rate = 20 },
  },
  egg = { lying = { points = OVAL, rate = 12 } },
  larva = {
    roaming = { points = LARVA, rate = 12 },
    swarming = { points = LARVA, rate = 12 },
  },
}

local CLOSE = 0.3 -- pixels

-- Moves every point towards its place in `goal`, which is what it returns once
-- they are all close: the least gap left over would still change some pixels.
local function slide(points, goal, amount)
  local moved, arrived = {}, true
  for i, point in ipairs(points) do
    moved[i] = { util.lerp(point[1], goal[i][1], amount), util.lerp(point[2], goal[i][2], amount) }
    local gap = math.max(math.abs(moved[i][1] - goal[i][1]), math.abs(moved[i][2] - goal[i][2]))
    arrived = arrived and gap < CLOSE
  end
  return arrived and goal or moved
end

-- The outline a kind of Monster has while it isn't up to anything.
function Outlines.at_rest(kind)
  local moods = BY_MOOD[kind]
  return (moods.roaming or moods.lying).points
end

-- The outlines of `monsters` a moment later, by Monster. Those of Monsters that
-- are gone are dropped.
function Outlines.update(outlines, monsters, dt)
  local updated = {}
  for _, monster in ipairs(monsters) do
    local goal = BY_MOOD[monster.kind][monster.mood]
    local points = outlines[monster]
    updated[monster] = points and slide(points, goal.points, 1 - math.exp(-goal.rate * dt)) or goal.points
  end
  return updated
end

return Outlines
