# Two players share one ground

Two people can play a run together, on one screen, against the same monsters. They
share their ground, their lives, their score and their spree. Each has a body and a
power bar of their own, and a shard goes to whoever collects it.

Capturing alone means luring monsters away first, then standing still, and Andrea found
the luring a chore. With two it becomes the other player's job. So a monster keeps the
player it is after until it loses them, and an angry hunter ignores the noise your
partner makes. Going for the nearest player would spoil that.

Your partner's body is as solid as the edge of the board: a step or a turn into it is
refused, and nobody is ever moved. At first the two could pass through each other. But
one body would hide the other's form, shields and outline, and a cell captured twice has
no clear way to show its progress. The cost is that a partner can stand in your way. It
also gives a new move: on your ground, you can crush a monster against your partner.

A capture silences only your own laser (ADR 0012), so your partner can cover you while you
hold still.

The ghost is the exception to keeping a target. It goes for whoever is nearest at each
pause, or the other player could capture in peace for ever.

Changed by Andrea on 2027-01-02: the ghost should chase both players. Each now has their
own, in their color, that comes after them alone. Either ghost's touch costs whoever it
touches a shared life and sends both away, and one leaves with its player.

This is a design. It is first built as a test page with the first board, apart from the
game, and Andrea decides after playing it with someone. It has to answer one
question: do the two talk and plan together, as in "I'll lure it, you capture"? If each
plays alone on the same board, the design has failed, even if it is fun for a while.

A CPU can also take the second seat, and the test with it now decides instead: see ADR 0019.

## Considered Options

- Playing against each other, each with their own ground. It needs its own way to win,
  its own balance and probably its own boards. Possible later.
- One player who plays the monsters. That is close to a second game.
- Playing online. The engine has nothing for it, and the board fits on one screen.
- One power bar for both. One player could spend the slot the other was waiting for.
- Three lives each. Whoever runs out would only watch. If shared lives feel flat, the
  next thing to try is lives of your own and a partner who can bring you back.
- Passing through each other, but with only one capture at a time on a cell. The
  fallback, if solid bodies get in the way too much.
- A second player who drops in during a run. Monsters, shards and lives would have to
  change in the middle of a board.

Decided by Andrea on 2026-12-27.
