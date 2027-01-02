# A CPU partner does what you don't

A run for two needs a second person, so most players would never see it. The CPU can take the
second seat instead. It is there to raise the share, so it captures. Only while you capture and
something could come for you, it draws that away for a few seconds, and then captures again for
longer. That is "I'll lure it, you capture" (ADR 0013) without the talking. At first it lured
whenever you captured, and with some builds also when you didn't. Andrea saw it stuck in a corner,
luring, and decided that the share comes first.

It plays by your rules, as the rival does (ADR 0018), and knows only what is on the screen: no
hidden shard before it has glinted, and no door. It spends the lives you share. Its mistakes then
look like a player's, and it can't win by cheating.

What you have bought says how you play, so the CPU reads your ranks and your form before it
collects or spends a shard, and builds what you lack. It waits for your first purchase. If you
have captured about 15% of the board without one, it picks a build of its own at random, so that
you can complement it instead. It keeps that build until you have more ranks than it in its main
power, or the two of you would keep changing places.

| You have | It builds |
|---|---|
| Capture, or a big form | speed, then laser |
| Speed or laser | capture, then pieces |
| Shields | they say nothing about how you play |

| Its own builds | |
|---|---|
| Decoy | speed, laser, a shield |
| Builder | capture, pieces, speed |

The moment decides what it does, your powers what it buys.

- It leaves a shard to you if you are closer, or if one more would light a slot past the one it
  wants.
- Once it has had more shards than you, it leaves you the next for a while. Andrea found it greedy
  when only the way counted.
- Whatever it builds, it buys pieces first until it can take two hits without losing a life. Decided
  after the same playtest.
- It puts its own safety before its share of the work: it only leaves the ground when it can take every
  step before a monster gets there, and the longer it gets nothing done, the more it dares. Andrea
  found it too careless before, and never cleared the first board with it.
- It lures a carrier before any other monster. Decided after the same playtest.
- When it has fled to your ground, it waits for a moment before it comes out again. What it fled from
  would stay near if it kept showing up.
- It rather takes a few steps more than a turn, and never turns to lure. Andrea found it distracting
  when it turned all the time.
- With two lives or fewer it only lures with a clear way back to your ground.
- It steps aside when you push into it, unless it is about to finish a capture.
- It takes a chance to crush a monster with you, as the wall behind it or by stepping in. It does so
  only from your ground, for about a second, and never gives up a capture that is nearly done.
- It says what it is up to in a few words over its body when it first buys and when it changes jobs,
  at most every ten seconds or so.
- It helps to find the door, never leaves before you go for it, and leaves at once when you are out.

There is one level, which reacts in about a quarter of a second. If you do nothing, it should last
for minutes but rarely clear the board. A run with it has its own best score.

It is first tried on the first two boards, where it keeps the power it has the most of in between, and replaces the test of ADR 0013: what decides whether runs
for two join the game is whether having a partner makes you play differently than alone. Playing
with a person comes later, for tuning. So we may ship it before we know whether two people plan
together.

## Considered Options

- Always the lure. It is simpler, but the CPU gets all the running around, and nobody covers you
  while you are chased.
- A CPU that plays its own game. That is what ADR 0013 calls a failure for two people.
- Copying what you build. You would both want the same job.
- A build of its own from the start. It couldn't answer yours.
- Free lives for the CPU. It would no longer play by your rules.
- Setting traps on purpose, by luring a monster to where you can crush it. It is hard to do well, and
  looks odd when it fails.

Decided by Andrea on 2026-12-30, and changed after playtests on 2026-12-31 and 2027-01-02.

How it is to play the other boards and the bosses is in ADR 0020.
