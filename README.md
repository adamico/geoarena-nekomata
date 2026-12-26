# Geoarena

A puzzle shooter on a single screen. Hold still to capture the floor while monsters come
for the noise, find the door out, and use your own ground to beat the boss.

![A board half captured, with monsters closing in](docs/screenshot.png)

Made with [Nekomata](https://github.com/nekomata-engine/nekomata), a 2D game engine
for Lua. It began as a game for the PICO-8 and TIC-80 fantasy consoles.

## How to play

You need a keyboard or a gamepad. The "how to play" page names the controls of the one you use.

| Does                          | Keyboard   | Gamepad                          |
| ----------------------------- | ---------- | -------------------------------- |
| Move                          | WASD       | d-pad or left stick              |
| Capture, while you hold it    | Space      | right trigger                    |
| Turn left and right           | U and O    | bumpers                          |
| Buy the lit power             | E          | left trigger                     |
| Fire, once you have a laser   | I, J, K, L | face buttons or right stick      |

- Capturing takes a moment, and monsters hear it. The bigger you are, the further it carries.
- On your own ground nothing sees or hurts you, if your whole body fits. Step onto a monster
  there to crush it against a wall.
- Captured cells hide shards. Each one lights the next power on the bar: a bigger body,
  speed, faster captures, a laser, a shield. Buying one empties the bar.
- Captures give points, and destroying monsters multiplies them.
- Own 60% of a board and a door appears somewhere under the rest. Don't take too long
  to find it.
- Two boards lead to the boss, and you have three lives for all of them.

You can change the keys in the pause menu. It lists the engine's own keys for capturing,
buying and firing until you do.

## Run it from source

It needs Nekomata 4.0.0 or a later 4.x, which
[installs with one command](https://github.com/nekomata-engine/nekomata#readme).

```bash
nekomata run .        # play
nekomata dev .        # play with live reload (F5 resets)
./run_tests.sh        # tests, inside the engine without a window or sound
nekomata export .     # desktop, web and Android builds in export/
```

`.nekomata-version` holds the oldest engine version the game is tested on.

[AGENTS.md](AGENTS.md) explains how the code is laid out, and [GLOSSARY.md](GLOSSARY.md)
defines the game's words. All the art and sound is made by the code.

## Credits

Design, code, art and sound by [kc00l](https://github.com/adamico), with help from AI
coding agents.

## License

- **The game**: [MIT](LICENSE)
- **Engine files** (`NEKOMATA_MANUAL.md`, `NEKOMATA_AGENTS.md` and `meta/`): written by
  Nekomata, and [MIT or Apache 2.0](https://github.com/nekomata-engine/nekomata#license)
  like the engine.
