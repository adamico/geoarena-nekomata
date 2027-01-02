# Agent notes

Read `NEKOMATA_AGENTS.md` first: how this engine's API, live reload and project
files work. `nekomata refresh` keeps it current, so this file holds what is
particular to this game.

## Notes for this game

Mode: code

Geoarena is a single-screen arcade puzzle/shooter: capture 60% of the floor
while Monsters come for the noise, then find the Door out. World 1
ends with its Boss, and Worlds 2 and 3 follow in the same Run. Use the words in `GLOSSARY.md`, and read `docs/adr/` before
changing a rule. This repository is the game's only home: older versions for other
engines are not maintained.

- **Boards** are data in `src/boards.lua` (World 1), `src/world_2.lua` and `src/world_3.lua`: their Goal or Boss and
  Pressure, in Worlds 2 and 3 their floor, and in World 2 the patches that can Collapse. `src/run.lua` plays the three Worlds in order and carries
  the player over, who starts each Board as a Dot and keeps the Ranks of one Power.
  Board 1 is frozen: don't change its numbers.
- **Rules** (`run`, `round`, `board`, `player`, `power_bar`, `spree`, `hunter`, `dasher`, `exploder`, `blighter`, its `egg` and `larva`,
  `walker` (what those from the Dasher on share), `boss`, `stomper`, `shockwave`, `gatekeeper`,
  `gatekeeper_way` (where it goes), `pull` (of its gate), `rival`, `rival_way`, `shove` (what holds for both bodies), `patch`, `search` (the way over the grid), `cells` (small helpers), `seats` (whose number is whose beside the CPU), `collapse`, `blight` (Hearts and what they take), `glints` (when the hidden Shards shine), `ghost`, `forms`)
  draw nothing, play nothing and never read `input`. They take an intent from `src/controls.lua` and
  leave what happened in `round.events`.
- **A Boss** brings its own rules (`src/stomper.lua`, `src/gatekeeper.lua`, `src/rival.lua`), drawing (`src/stomper_view.lua`), sounds and hints
  (`src/stomper_feedback.lua`) and song. `src/boss.lua` says what each of them must have, and where a new
  Boss is listed. Nothing else asks which Boss it is.
- **Presentation** is `src/view.lua` (drawing) and `src/feedback.lua` (events into sound
  and effects). What they share with those of a Boss is in `src/canvas.lua` and `src/juice.lua`.
  `src/cpu_words.lua` finds a place on the Board for what the CPU Partner says, so it reads the Round as all drawing does.
  `src/outlines.lua` holds the Monsters' shapes and how they morph,
  and `src/plates.lua` how the Stomper's plates move. Scenes are in `main.lua`,
  `src/title.lua` draws the first one, `src/victory.lua` the end of a World and of the Run, `src/join.lua` the one
  where a second person or the CPU joins, and `src/keep.lua` the card between two Boards.
- **Music** is `songs/` and `instruments/`, played by `src/music.lua`, which looks for the loops in a
  song file (its first lines say how). Andrea tunes these files by hand in the Song tab: change only what
  you are asked to, and never write one again from scratch. Keep C# out of the Boards' songs (ADR 0011).
- **The voice** is `src/voice.lua`, which says a Callout for some of `round.events` and when `main.lua` asks. Each is
  a word file in `words/`, one per voice (`speed_up_f`, `speed_up_m`), and a pair of words is one file, not two
  glued together. Ready ones ship with Nekomata; make others in the same voices with its `scripts/gen_factory_words.py`.
- **Numbers** to playtest with are in `src/tuning.lua`.
- **Default keys and pad buttons** are in `src/controls.lua`, over the engine's own. Read input and name
  buttons through it, never through `input`. For two players, say which one: each has a device.
- **Two players** (ADR 0013) are a test, in World 1 only. `Run.new(player_count, worlds)` starts a Run for one or two, and a
  Round has a list of `players`: rules go over `round:players_inside()` or ask for `round:nearest_player(x, y, test)`.
  An event says whose it is: `round:emit(name, x, y, player, detail)`, with nil for nobody's.
- **The CPU Partner** (ADR 0019) is `src/cpu.lua` and the `src/cpu_*.lua` it lists. It gives an intent like a device's, and the
  rules don't know it is there. Of those, only `src/cpu_sight.lua` reads the Round, and copies what the screen shows: never
  hand a part of the Round on from there. What it does next is chosen in one place, `CHOICES` in `src/cpu.lua`, and its job
  in `src/cpu_job.lua`. What it does to hurt a Boss is listed by kind in `src/cpu_boss.lua`
  (for the Stomper `src/cpu_fill.lua` and `src/cpu_call.lua`), with what it says about it (`src/cpu_stomper_words.lua`). What it buys is in `src/cpu_build.lua`, whose a Shard is in `src/cpu_shards.lua`, and what it
  shoots at in `src/cpu_laser.lua`. When the Stomper would hurt it is in `src/cpu_stomp.lua`. What it says is `cpu.says`.
  Test it through a Round's update, with its intent as player 2's, and never by its own functions.
- Rules measure in cells; only the drawing modules know about pixels, through `src/canvas.lua`.
- Screen: Nekomata's default 320x180, an 18x10 board of 16-pixel cells under a
  score strip. Never PICO-8's 128x128.
- Colour: blue is you and your ground, orange is your Partner, red (Hunter, Stomper, Gatekeeper), pink (Dasher)
  and orange (Exploder) are monsters, yellow is loot, also around a Carrier, green is the way out, the Spree and your best Score, purple is Blight, the Blighter and the Rival. What is about to hurt you is red for any monster, red stripes are Cracked Cells, and a red frame is a patch about to Collapse, also under an Exploder. A blue outline on the Rival means you can Shove it, a red one on you that it may Shove you.
  Orange has two meanings that never meet: the Partner is only in World 1, which has no Exploders. Settle that before two
  play a Board of World 2. And orange next to yellow is loot too, outlining the Shards on the floor and filling the pips
  left to buy in the lit Slot.

### Test

```bash
./run_tests.sh        # the rules, inside the engine without a window or sound
nekomata check .      # starts the game without a window
```

CI runs both on every pull request, with the workflow Nekomata shares between games.

The oldest supported engine version is in `.nekomata-version`, and nowhere else but
the README. Run `nekomata refresh` with that version, so that the manual and the API
stubs describe what the game can use.

### Skills

The skills come from the `mattpocock-skills` plugin, enabled in `.claude/settings.json`.
They rely on `docs/agents/`: `issue-tracker.md` (GitHub issues), `triage-labels.md` and
`domain.md` (how to use `GLOSSARY.md` and the ADRs).

### Releases

Nekomata's community page plays one fixed commit on one engine version. To update it,
tag a release here, then ask for the new version with
[the form](https://github.com/nekomata-engine/nekomata/issues/new?template=community_game.yml).
