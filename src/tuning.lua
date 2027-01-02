-- Every number worth changing while playtesting. Distances are in cells and
-- times in seconds unless a name says otherwise. Per-size lists run from Dot
-- (1) to Square (5); per-rank lists start at rank 0, so read them with
-- `Tuning.by_rank`. What differs from Board to Board is in boards.lua.

local Tuning = {
  -- Capture
  capture_time = { 1.6, 1.2, 0.9, 0.6 }, -- by C rank...
  capture_slowness = { 1, 1, 1, 1, 1.5 }, -- ...times this, by size
  linger = 2, -- how long an abandoned capture keeps its progress
  noise = { 4, 5, 6, 7, 8 }, -- how far a capture is heard, by size

  -- Player
  speed = { 6, 7.5, 9, 10.5 }, -- cells per second, by S rank
  lives = { 3, 5 }, -- of a Run, by number of players, who share them
  max_shields = 4, -- fewer on a body with fewer cells
  invulnerable = 1.5,
  exposed_by_firing = 1.5, -- your ground stops hiding you for this long after a shot

  -- Laser
  fire_interval = { false, 0.7, 0.5, 0.35 }, -- seconds between shots, by L rank; rank 0 is unarmed
  shot_speed = 14,
  shot_range = { false, 7, 12, 18 }, -- how far a shot flies, by L rank; the last is the whole width

  -- Loot
  max_rank = 3,
  secured_ranks = { 1, 2 }, -- by boards cleared in the Run, the last one from then on: see player.lua
  first_shards = { 4, 3 }, -- shards hidden near each player's start, by number of players...
  first_shard_reach = 3, -- ...within this many steps of it
  cells_per_shard = { 6, 4 }, -- captured cells that bring one more shard, by number of players...
  shard_distance = 4, -- ...at least this far from everybody...
  most_shards = { 4, 6 }, -- ...unless this many are hidden already, by number of players
  glint_interval = 2.5, -- between two waves of glints over the cells that hide a shard
  glint_speed = 20, -- of such a wave, in steps per second from the top left cell
  glint_time = 0.5, -- of each cell
  carrier_chance = 0.25, -- that a Monster arrives with a shard...
  most_carriers = 2, -- ...unless this many on the board hold one
  carrier_shell = 2, -- shots that its shell takes before the Monster does

  -- Hunters
  hunter_toughness = 3, -- shots to destroy one
  hunter_sight = 4,
  hunter_roam_speed = 1.9, -- both at full speed: see `hunter_speed` in boards.lua
  hunter_chase_speed = 3.3,
  hunter_turn = 14, -- how fast a Hunter changes velocity, cells per second²
  hunter_search_time = 1,

  -- Dashers
  dasher_toughness = 1,
  dasher_speed = 4, -- from cell to cell
  dasher_pause = 0.5, -- between steps, until it notices you
  dasher_sight = 5, -- how far it sees...
  dasher_view = 90, -- ...in degrees, centred on where it faces
  dasher_warning = 0.6, -- how long its line shows before it dashes
  dasher_dash_speed = 13,
  dasher_rest = 1.5, -- after a dash or a bounce, when it notices nothing
  dasher_bounce_speed = 6,

  -- Exploders
  exploder_toughness = 5,
  exploder_speed = 1.5, -- from cell to cell, until it hears you...
  exploder_run_speed = 5.5, -- ...and after you. Keep it below your slowest speed
  exploder_fuse = 3, -- how long it runs
  exploder_reach = 1, -- how many cells around it fall too
  exploder_pause = 0.8, -- between steps, until it hears you
  exploder_swell = 0.5, -- how long before the floor falls under it
  exploder_patience = 2, -- how long it runs on where the floor may not fall
  exploder_rest = 1.5, -- after a bounce, when it hears nothing
  exploder_bounce_speed = 6,

  -- Blighters
  blighter_first_break = 20, -- seconds until the first one comes...
  blighter_break = 20, -- ...and until the next, after you destroy one
  blighter_toughness = 2,
  blighter_speed = 1, -- from cell to cell, while it spreads Blight...
  blighter_hurry_speed = 3, -- ...and over Blight, on its way to what it can still take
  blighter_taste = 3, -- how many steps farther than to free floor it goes for your ground
  blighter_flee_speed = 5, -- keep it below your slowest speed
  blighter_sight = 4, -- how close you can come before it runs...
  blighter_calm = 0.5, -- ...and for how long it runs on after that
  blighter_fright = 0.4, -- how long it hesitates in a corner once there is a way out again
  lay_interval = 5, -- from one egg to the next, the first comes with its first Blight
  egg_time = 2.5, -- until it hatches...
  brood = 3, -- ...into so many larvae
  most_larvae = 9, -- on the board, and in the eggs: with this many it lays no more
  larva_toughness = 2, -- shots, as your body squashes it at once
  larva_speed = 4.5, -- keep it below your slowest speed

  -- The Stomper. Lists by damage run from unhurt (0) to one Stomp from its end (2).
  stomper_toughness = 3, -- Stomps on cells that are all your ground to destroy it
  stomper_side = 4, -- cells along each side of it
  stomper_arrival = 3, -- before its first shadow
  stomper_shadow = { 3.3, 2.9, 2.5 }, -- how long its shadow shows, never less than a Square's first capture time
  crack_time = 10, -- how long the cells you hadn't filled under a Stomp can't be captured
  shockwave_speed = 9, -- of what runs out from a missed Stomp, in cells per second
  stomper_landing = 0.5, -- after a Stomp, before it hops again
  stomper_roam = 3, -- how long it hops around between two Stomps
  stomper_hop_time = { 0.4, 0.32, 0.24 },
  stomper_hop_pause = { 0.35, 0.25, 0.15 },
  stomper_leap = 0.7, -- from the floor to off the screen
  stomper_stun = { 0, 1, 2, 3 }, -- by L rank

  -- The Gatekeeper. Lists by damage run from unhurt (0) to one fall from its end (2).
  gatekeeper_toughness = 3, -- falls through a bridge that is all your ground to destroy it
  gatekeeper_arrival = 3, -- before it sets off
  gatekeeper_speed = { 3, 3.5, 4 }, -- cells per second
  gatekeeper_patience = 6, -- how long it paces and hears nothing before it opens its gate anyway
  gatekeeper_elsewhere = 3, -- ...and at least how far from where it did last time
  gatekeeper_warning = 1, -- how long it trembles before that
  gatekeeper_open = 2.5, -- how long the gate stays open
  gatekeeper_reach = 5, -- of the pull, around its middle
  gatekeeper_pull = { 3, 5 }, -- cells per second, at the end of its reach and beside the gate. Keep it below your slowest speed
  gatekeeper_stun = { 0, 1, 2, 3 }, -- by L rank
  gatekeeper_respite = 3, -- how long it hears nothing after you lose a Life
  gatekeeper_falling = 0.8, -- after a fall: going down...
  gatekeeper_gone = 1.2, -- ...out of sight...
  gatekeeper_climb = 1, -- ...and coming back up

  -- The Rival. Lists by Form run from the Square to the Dot.
  rival_arrival = 8, -- before it sets off: your time to get going
  rival_even_ranks = 5, -- it is as strong as these lists say if you arrive with as many Ranks in all...
  rival_haste = 0.15, -- ...and for each one more, this much faster at all it does
  rival_speed = { 3, 3.5, 4 }, -- cells per second
  rival_capture = { 3.2, 2.6, 2 }, -- how long it holds still to take the cells under it
  rival_rest = 0.4, -- after a Capture, before it walks off its Heart...
  rival_calm = { 4, 3, 2 }, -- ...and how long all it does is walk: no Capture, no Shove, no laser
  rival_blight_pace = 1.4, -- `blight_pace` of its Hearts. Keep it above a Dot's capture time at C rank 1
  rival_taste = { free = 3, yours = 6 }, -- how many steps farther it goes for cells of that kind
  rival_hearing = 0.8, -- what each cell between it and the Noise it heard counts for, in steps
  rival_no_fall = 10, -- how many steps farther it goes for a Shove that makes you fall than for one that doesn't
  rival_stun = { 0, 1, 2, 3 }, -- by L rank
  rival_marks = { 0.45, 0.6 }, -- your Share at which it loses a Form, until you fall back under it...
  rival_tremble = 1.5, -- ...and how long it trembles before it has that Form again
  rival_warning = 0.6, -- how long its line shows before its laser fires...
  rival_reload = 4, -- ...and how long until it can aim again
  rival_stuns_you = 0.5, -- how long that shot keeps you from moving, capturing and firing
  rival_respite = 3, -- how long it hears nothing after you lose a Life
  your_fall = 0.8, -- how long you fall when it Shoves you into a Pit, before you start again...
  shove_crush = 0.35, -- ...and how long either of you takes to be Crushed at the edge
  rival_reel = 0.4, -- how long it does nothing after a Shove or a mark
  rival_falling = 0.6, -- after a fall: going down...
  rival_gone = 1.4, -- ...out of sight...
  rival_landing = 8, -- ...at least this far from you, if it can, from middle to middle...
  rival_return = 1, -- ...and showing where it comes back
  rival_wave = 14, -- how fast its Blight turns into your ground at its end, in cells per second

  -- The Collapse, on Boards that have one
  collapse_interval = { 15, 20 }, -- from one patch that starts to shake to the next: the least and the most
  collapse_warning = 3, -- how long it shakes...
  collapse_gone = 8, -- ...and then is gone
  collapse_bridge_chance = 0.5, -- that it takes a bridge, and not a patch of a hall...
  collapse_columns = 4, -- ...of this size
  collapse_rows = 3,

  -- Hearts and Blight, on Boards that have them
  heart_ground = 12, -- how many cells you own before the first one comes
  heart_interval = { -- from the end of one to the warning of the next: the least and the most, by your share then
    { below = 0.2, 15, 20 },
    { below = 0.4, 12, 16 },
    { below = math.huge, 8, 12 },
  },
  heart_warning = 3, -- before it comes...
  heart_time = 15, -- ...and how long until it withers
  heart_ends = 3, -- its last seconds, which blink and tick
  blight_pace = 0.7, -- from one cell it takes to the next
  blight_set = 10, -- how long a cell of it is fresh: a Purge brings only those back

  -- The Door, and what comes for you if you stay after the Goal
  door_distance = 4, -- it hides at least this far from everybody, if it can
  door_hot = 3, -- a Capture within this many cells of it is hot...
  door_warm = 6, -- ...or warm, and cold beyond
  leave_time = 1, -- how long to hold on the Door
  extra_interval = 10, -- after the Goal, one more Monster can come every so often...
  most_extra = 4, -- ...up to this many
  layer_shares = { 0.2, 0.4, 0.5 }, -- where a Layer joins the music of a Board

  ghost_times = { 60, 30, 15 }, -- from the Goal until the Ghost comes, then from each Life it takes on that Board...
  hurry_lead = 10, -- ...and how long before it the warning is
  ghost_speed = 3, -- on its first slide...
  ghost_speed_up = 0.5, -- ...and what each slide adds, without end
  ghost_pause = 0.6, -- before its first slide...
  ghost_pause_cut = 0.05, -- ...and what each slide takes off...
  ghost_shortest_pause = 0.2, -- ...down to this

  -- The CPU Partner
  cpu_reaction = 0.25, -- how old what it sees is
  cpu_nearly_done = 0.3, -- with less than this left of a Capture it doesn't give it up for you
  cpu_headroom = 0.4, -- how much earlier than it must it leaves for Ground. More makes it safer, but of less use
  cpu_stomp_headroom = 0.4, -- how much earlier than it must it goes from under a Stomp, or out of a red path
  cpu_fill_near = 4, -- steps. So close to the Stomper's shadow it helps to fill it with the Armor closed too
  cpu_gap_cells = 4, -- an area of the Stomper's size with at most so many Cells missing is a gap, which it leaves to you
  cpu_call_time = 4, -- how long it calls the Stomper to a gap at most...
  cpu_call_rest = 8, -- ...and how long until it does again
  cpu_warn_after = 0.4, -- for so long it has given up on a shadow before it tells you to get out...
  cpu_warn_before = 0.6, -- ...unless you have no more than this left, and the time for your way out
  cpu_you_play = 20, -- seconds since your last Capture after which it stops working on hurting a Boss
  cpu_turn_cost = 4, -- whole steps. It rather takes so many of them than a Turn, which would look restless
  cpu_still_capturing = 2, -- for so long after a Capture you count as Capturing: you are on your way to the next
  cpu_lure_time = 4, -- how long it lures at most...
  cpu_lure_rest = 8, -- ...and how long it Captures at least before it lures again. Raising the Share comes first
  cpu_lure_end = 1, -- how long something has to speak for the end of a lure before that
  cpu_own_build = 0.15, -- once you have Captured this part of the Board without buying, it picks a Build of its own
  cpu_spare_hits = 2, -- whatever its Build, it buys Pieces first until it can take so many Hits without losing a Life
  cpu_near_you = 4, -- steps. So close to you, a Shard left to you stays yours
  cpu_shard_lead = 1, -- once it has had so many Shards more than you, the next are yours...
  cpu_shard_wait = 30, -- ...for so long, and then for whoever is closer
  cpu_lane_time = 0.7, -- how long it keeps your lane clear after your last push
  cpu_leave_patience = 12, -- after so long it goes for the Door, whatever comes
  cpu_words_pause = 10, -- it says something at most this often...
  cpu_words_time = 1.8, -- ...and for so long
  cpu_careful_lives = 2, -- with so many Lives or fewer it only lures with a way back, and doesn't count on you
  cpu_crush_time = 1, -- how long it stands behind a Monster for you to Crush it...
  cpu_crush_rest = 3, -- ...and how long until it tries again

  -- The voice
  voice_delay = 0.1, -- after the sound of what it speaks about
  voice_amp = 1.5,

  -- Score
  cell_points = 10,
  daring = 2, -- what a Capture is worth while a Monster is after you...
  full = 1.5, -- ...and when it takes only new Cells
  max_multiplier = 5,
  shot_steps = 1, -- how far a kill raises the Multiplier, also one by a Stomp...
  trap_steps = 2, -- ...by a Crush, a Drop or a Purge...
  dash_steps = math.huge, -- ...and by one in the middle of a dash: all the way
  spree_time = 6, -- until the Multiplier drops a step, unless something refills it
  fall_points = 160, -- of each fall of the Gatekeeper
  shove_points = 160, -- of each Shove that costs the Rival a Form
  stomp_points = 160, -- of a Stomp that hurts the Stomper: as much as 16 cells

  -- What touches what. The CPU Partner reckons with these too
  monster_radius = 0.3,
  body_inset = 0.15, -- a body's hit area is a little smaller than its cells
  shot_radius = 0.2, -- wide enough that nothing fits between two shots side by side

  -- All Monsters
  bounce_distance = 1, -- how far touching your body throws one back
  spawn_distance = 6,
  spawn_warning = 1,
  more_for_two = 1, -- Monsters of each kind that can come, with two players
  respite = 3, -- no new warning for this long after you destroy a Monster
}

function Tuning.by_rank(list, rank)
  return list[rank + 1]
end

-- How long a capture takes a body of that size.
function Tuning.capture_seconds(size, rank)
  return Tuning.by_rank(Tuning.capture_time, rank) * Tuning.capture_slowness[size]
end

return Tuning
