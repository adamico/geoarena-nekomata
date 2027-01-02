# Geoarena

A puzzle shooter where you capture the board cell by cell while monsters hunt you.
Hide on your own ground, grow into new shapes, find the door and beat the boss.

![A board half captured, with monsters closing in](docs/screenshot.png)

Made with [Nekomata](https://github.com/nekomata-engine/nekomata), a 2D game engine
for Lua. It began as a game for the PICO-8 and TIC-80 fantasy consoles.

## How to play

You need a keyboard or a gamepad. The "how to play" pages show the controls for both.

| Action                        | Keyboard   | Gamepad                          |
| ----------------------------- | ---------- | -------------------------------- |
| Move                          | WASD       | d-pad or left stick              |
| Capture (hold)                | Space      | right trigger                    |
| Turn left and right           | U and O    | bumpers                          |
| Buy the lit power             | E          | left trigger                     |
| Fire (with the laser)         | I, J, K, L | face buttons or right stick      |

- Hold still to capture. Monsters hear it, and the bigger you are, the louder you get.
- When you're fully on your own ground, monsters can't see you or hurt you. You can also
  crush them against the walls from there.
- Collect shards to light a power, then buy it: a new piece for your body, speed, capture
  speed, laser or shield.
- Captures give points, and killing monsters raises the multiplier.
- Once you own 60% of the board, find the hidden door to leave. Don't stay too long!
- Clear two boards, then beat the boss. That makes a world, and there are three. In the second
  the floor starts to fall: watch for the shaking. In the third your ground turns purple:
  capture the heart it spreads from to win it back. You have three lives.
- On the title you can also start a run for two: with somebody beside you, or with the CPU as
  your partner. For now it ends after the first world.

You can change the keys in the pause menu. Until you do, it shows the engine's
default keys for capture, buy and fire. The pause menu also changes the voice: female, male
or off.

## Run it from source

It needs Nekomata 4.2.0 or a later 4.x, which
[installs with one command](https://github.com/nekomata-engine/nekomata#readme).

```bash
nekomata run .        # play
nekomata dev .        # play with live reload (F5 resets)
./run_tests.sh        # tests, inside the engine without a window or sound
nekomata export .     # desktop, web and Android builds in export/
```

`.nekomata-version` holds the oldest engine version the game is tested on.

[AGENTS.md](AGENTS.md) explains how the code is laid out, and [GLOSSARY.md](GLOSSARY.md)
defines the game's words. [docs/adr/](docs/adr) keeps the design decisions.
All the art and sound is made by the code, except the words of the voice.

## Credits

Design, code, art and sound by [kc00l](https://github.com/adamico), with help from AI
coding agents. The voice is made with
[Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M), a text-to-speech model by hexgrad
under the Apache License 2.0. Some of its words come with Nekomata.

## License

- **The game**: [MIT](LICENSE)
- **Engine files** (`NEKOMATA_MANUAL.md`, `NEKOMATA_AGENTS.md` and `meta/`): written by
  Nekomata, and [MIT or Apache 2.0](https://github.com/nekomata-engine/nekomata#license)
  like the engine.
