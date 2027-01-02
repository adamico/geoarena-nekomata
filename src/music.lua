-- Plays the songs in songs/, one at a time, and moves them along with the game. The rules
-- know nothing of it. Its state lives in the table the caller keeps in `State`.
--
-- The songs are yours to edit in the Song tab. What this file relies on is their loops:
-- each stretch from a `loop_start` to its `loop_back` is a section, and SECTIONS below
-- names them in order. Rows before a `loop_start` play once on the way into its section.

local Tuning = require("src.tuning")

local Music = {}

local SONGS = {
  title = require("songs.title"),
  board = require("songs.board"),
  stomper = require("songs.stomper"),
  jingle_start = require("songs.jingle_start"),
  jingle_board = require("songs.jingle_board"),
  jingle_world = require("songs.jingle_world"),
  jingle_over = require("songs.jingle_over"),
  jingle_record = require("songs.jingle_record"),
}

local SECTIONS = {
  title = { "tune" },
  board = { "layer_1", "layer_2", "layer_3", "layer_4", "search", "hurry", "ghost" },
  stomper = { "closed", "open" },
}

-- The song of each Boss. They all have the sections "closed" and "open", for its armor.
local BOSS_SONGS = { stomper = "stomper", gatekeeper = "stomper", rival = "stomper" } -- only the Stomper has one of its own yet

-- In a list for `Music.play`: whatever fits the Round.
Music.ROUND = "round"

-- The sections of a song by name, each with the rows `enter`, `first` and `last`,
-- counted from 0 as the engine does.
function Music.sections(name)
  local sections, names, enter, first = {}, SECTIONS[name] or {}, 0, nil
  local count = 0
  for i, row in ipairs(SONGS[name].rows) do
    if row.loop_start then first = i - 1 end
    if row.loop_back then
      count = count + 1
      if not names[count] then break end
      sections[names[count]] = { enter = enter, first = first or enter, last = i - 1 }
      enter, first = i, nil
    end
  end
  return sections
end

-- The row to play after `row` to be in the section `to`. Without rows of its own to come in
-- on, a section takes over at the same bar, so the harmony goes on.
function Music.next_row(sections, row, to)
  local target = sections[to]
  if row >= target.enter and row <= target.last then
    return row == target.last and target.first or row + 1
  end
  if target.enter < target.first then return target.enter end
  local bar = 0
  for _, section in pairs(sections) do
    if row >= section.enter and row <= section.last then bar = row - section.first + 1 end
  end
  return target.first + bar % (target.last - target.first + 1)
end

-- The song and the section that fit how things stand in the Round.
function Music.of(round)
  if round.boss and not round.calm then
    return BOSS_SONGS[round.boss.kind], round:is_boss_armored() and "closed" or "open"
  end
  if round.calm then return "board", "layer_1" end
  if #round.ghosts > 0 then return "board", "ghost" end
  if round.overtime then return "board", round.overtime >= round:hurry_time() and "hurry" or "search" end
  local layer = 1
  for _, share in ipairs(Tuning.layer_shares) do
    if round.board:share() >= share then layer = layer + 1 end
  end
  return "board", "layer_" .. layer
end

function Music.new()
  return { list = {}, place = 0, name = nil, handle = nil }
end

local function start(music, name, section)
  if music.handle then song.stop(music.handle) end
  music.name, music.handle = name, nil
  if not name then return end
  music.handle = song.compile(SONGS[name])
  song.play(music.handle, section and Music.sections(name)[section].enter or 0)
end

-- Play these one after another. The last one goes on for as long as it loops.
function Music.play(music, list)
  music.list, music.place = list, 1
  start(music, nil)
end

-- Every frame. `round` is only needed while Music.ROUND is in the list.
function Music.update(music, round)
  local name, section = music.list[music.place], nil
  if name == Music.ROUND then name, section = Music.of(round) end
  if name ~= music.name then
    start(music, name, section)
    return
  end
  if not name then return end
  local row = song.row(music.handle)
  if row and section then
    -- Said again every frame, as the row can end at any moment.
    song.jump(music.handle, Music.next_row(Music.sections(name), row, section))
  elseif not row and SECTIONS[name] then
    start(music, name, section) -- a live reload has stopped it
  elseif not row then
    music.place = music.place + 1
  end
end

return Music
