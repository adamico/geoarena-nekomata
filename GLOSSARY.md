# Geoarena

A single-screen puzzle/shooter in which you capture a floor cell by cell while monsters hunt you. These are the words to use for it, in talk and in code.

## Language

### The floor

**Board**:
One floor of **Cells** to clear, and everything on it.
_Avoid_: Arena, level, stage, map

**World**:
A group of **Boards** that share one idea and end in a **Boss**. In World 1 they are all floor, in Worlds 2 and 3 each has a floor of its own.
_Avoid_: Level, stage

**Cell**:
One square of the floor, and the smallest thing you can own.
_Avoid_: Tile, square (the **Square** is a **Form**)

**Pit**:
A gap in the floor that you and **Monsters** that walk can't cross, though your body can lean over its rim. **Hunters** fly across it, and sight, shots and **Noise** cross it too. It isn't made of **Cells**, so it doesn't count towards your **Share**.
_Avoid_: Wall, hole, gap, void

**Collapse**:
A patch of floor that shakes, falls, and comes back later. While it is gone it acts like a **Pit**, but its **Cells** still count towards your **Share**, and your **Ground** comes back still yours, except on a bridge that fell under the **Gatekeeper**. If your **Pivot** is on it when it falls, that is a **Hit**, even when you are **Safe**.
_Avoid_: Event, earthquake, trapdoor

**Ground**:
The **Cells** you own.
_Avoid_: Territory, owned cells, captured cells, shelter

**Blight**:
The **Cells** something else has taken, from you or free, in World 3. It doesn't count towards your **Share**, and it does the opposite of your **Ground**: while any part of you is on it, every **Monster** but the **Blighter** knows where you are and comes. You win it back by **Capturing** it. A **Cell** of it is fresh at first, and sets after a while: then a **Purge** can't bring it back any more.
_Avoid_: Corruption, infection, enemy ground

**Heart**:
The **Cell** from which **Blight** spreads over your **Ground**. It withers by itself after a while, and what it took stays **Blight**.
_Avoid_: Source, core, seed

**Purge**:
**Capturing** a **Heart**. All its fresh **Blight** becomes your **Ground** again, and the **Monsters** on it are destroyed. The **Rival** isn't hurt by it.
_Avoid_: Cleanse, cure

**Share**:
How much of the **Board** is your **Ground**.
_Avoid_: Percent captured, territory

**Goal**:
The **Share** at which the **Door** can be found. A **Board** with a **Boss** has none: its **Door** can be found once the **Boss** is destroyed.

**Door**:
The way out of a **Board**, hidden under a **Cell** you don't own. Capturing that **Cell** reveals it, and leaving through it with any part of your body clears the **Board**, whenever you choose. With a **Partner**, each of you leaves alone, and the **Board** is cleared when both are **Out**.
_Avoid_: Gate, exit, portal

**Round**:
Your play on one **Board**. It ends when you clear the **Board** or when the **Run** ends, not when you lose a **Life**.
_Avoid_: Attempt, level

**Run**:
One playthrough of the game, **Board** after **Board**, until you finish the last one or lose your last **Life**.
_Avoid_: Game, session

### You

**Piece**:
One unit of your body, bought on the **Power Bar**. A **Square** can't grow any further.
_Avoid_: Dot (the **Dot** is a **Form**), grow pickup

**Size**:
How many **Pieces** your body is made of. It is also how many **Cells** you cover, except for the **Square**: made of five, it covers nine, three by three. **Shields** don't count.

**Form**:
The shape your body takes at a given **Size**: **Dot**, **Line**, **Angle**, **Zigzag** or **Square**.

**Ladder**:
The fixed order of the **Forms**, climbed one **Piece** at a time and descended one **Hit** at a time once your **Shields** are gone.

**Shield**:
A cover on one **Cell** of your body, which takes one **Hit** in place of your body and is destroyed by it. One purchase adds one, up to one for each **Cell** and four at most.
_Avoid_: Armour, extra size

**Pivot**:
The **Cell** of your body with the white mark. Your body turns around it, and it is the only part that needs floor under it.
_Avoid_: Centre, origin

**Turn**:
A quarter rotation of your body around its **Pivot**.

**Safe**:
Having your whole body on your **Ground**, where no **Monster** but the **Ghost** can hurt you, except with a **Shockwave** or the **Pull**.
_Avoid_: Invulnerable, sheltered, protected

**Hidden**:
**Safe**, and unseen by every **Monster** but the **Ghost** and **Larvae** as well. Firing leaves you **Exposed** instead for a moment.
_Avoid_: Sheltered, covered

**Exposed**:
**Safe**, but seen by **Monsters** because you have just fired. They come for you and still can't hurt you.
_Avoid_: Vulnerable

**Invulnerable**:
Unable to be hurt for a moment after a **Hit**, wherever you stand.
_Avoid_: Safe

**Hit**:
A **Monster** or a **Collapse** hurting you, which costs you a **Shield**, or a **Piece** if you have none, or a **Life** as a **Dot**. The **Ghost**'s and the **Boss**'s always cost a **Life**, except for the **Rival**'s laser.
_Avoid_: Hit for what your shots do to a **Monster**

**Life**:
One of the chances you have to go on, lost by a **Hit** as a **Dot**, or by any **Hit** from the **Ghost** or a **Boss** except the **Rival**'s laser. Your lives last the whole **Run**.

**Partner**:
The other player of a **Run** for two. You share your **Ground**, your lives and your **Score**, but each of you has a body and a **Power Bar** of your own.
_Avoid_: Ally, teammate, opponent, and Player 2 for how one of you sees the other

**CPU Partner**:
A **Partner** that the game plays, for whoever has nobody beside them. It knows only what is on the screen and follows all the same rules. Where it doesn't matter who plays, say **Partner**.
_Avoid_: Bot, AI, NPC, computer. The screen says "CPU"

**Build**:
The **Powers**, **Pieces** and **Shields** a player goes for, in order. The **CPU Partner** complements yours, or picks one of its own if you buy nothing: **Decoy** (speed, laser, a **Shield**) or **Builder** (capture, **Pieces**, speed).
_Avoid_: Class, loadout, role

**Lure**:
To draw a **Monster** away from your **Partner**, by being nearer to it and **Capturing** where it hears you, so that you become its **Prey**. The **CPU Partner** does it while you **Capture**.
_Avoid_: Bait, distract, and **Decoy**, which is a **Build**

**Player 1**, **Player 2**:
The two players of a **Run** for two, where neither is "you", such as while they join or on the result. Player 1 is blue and starts at the top left, player 2 is orange and starts at the bottom right.
_Avoid_: First player, host, guest

**Out**:
Having left through the **Door** while your **Partner** is still on the **Board**. Nothing can see, hear, touch or hurt you any more, and you wait for them.
_Avoid_: Gone, dead, finished, escaped

### Capturing

**Capture**:
The act of holding still until the **Cells** under your body become your **Ground**, all at once.
_Avoid_: Captured, for **Cells** you own

**Linger**:
The time an abandoned **Capture** keeps its progress.

**Noise**:
The distance your **Capture** carries. It grows with your **Size**, and a **Monster** within it hears you.
_Avoid_: Hearing range, earshot

### Powers

**Shard**:
What you spend on the **Power Bar**. It is hidden in a **Cell** and collected by capturing it, or left behind by a destroyed **Carrier**. Capturing hides new ones, but only a few are hidden at any time.
_Avoid_: Powerup, capsule, star, point

**Glint**:
The shine that gives away a **Cell** where a **Shard** hides. Now and then it runs over the **Board** as a wave, from the top left to the bottom right, through all of them.

**Power Bar**:
The row of **Slots** you spend **Shards** on: piece, speed, capture, laser, shield. Each **Shard** lights the next **Slot**. Buying clears the bar, and so does leaving the **Board**.
_Avoid_: Power meter, menu, wallet

**Slot**:
One entry of the **Power Bar**. Its place in the row is its price in **Shards**.

**Power**:
One of the three lasting abilities you buy on the **Power Bar**: capture, speed and laser.
_Avoid_: Powerup, bonus

**Rank**:
How far a **Power** has been built up. One purchase is one **Rank**, up to three. Between two **Boards** you choose one **Power** that keeps its **Ranks**, and the others drop to the **Secured Rank**. A lost **Life** takes one **Rank** of each **Power**, but none that is **Secured**.
_Avoid_: Level

**Secured Rank**:
The **Rank** up to which nothing takes your **Powers** from you for the rest of the **Run**. It is one once you have cleared a **Board**, and two once you have cleared another.
_Avoid_: Safe Rank, checkpoint

**Rare Power**:
An ability that is found whole and wears off: Triple, God mode or Quad damage.
_Avoid_: Powerup, bonus, **Power** on its own

### Monsters

**Monster**:
Anything on the **Board** that is against you.
_Avoid_: Enemy, mob

**Hunter**:
The hexagonal, flying **Monster** that goes to **Noise**, or to where you shoot it from, and chases what it sees. It grows spikes while it chases.

**Dasher**:
The triangular **Monster** that moves from **Cell** to **Cell**, lines up with you when it hears **Noise** or sees you in front of it, then dashes along a row or a column until the **Board**'s edge or a **Pit** stops it.
_Avoid_: Rusher, charger

**Exploder**:
The round, orange **Monster** whose **Fuse** is lit by your **Noise**, or by your shot. It runs after you, also onto your **Ground**, until it is beside you or the **Fuse** has burnt down, stops and swells. Then a **Collapse** takes the **Cells** under and around it, and the **Exploder** too. That is a **Hit** if any part of your body is on them, not only your **Pivot**. Destroying it first saves the floor. It never cuts off a part of the **Board** and never takes any of the last bridge that is whole.
_Avoid_: Bomb, bomber, blast, explosion

**Fuse**:
The three seconds, at most, that an **Exploder** runs after you. Only destroying it puts the **Fuse** out, and your body cuts it short: beside you it swells at once.
_Avoid_: Countdown, timer

**Blighter**:
The **Monster** that walks over free floor and, when it is near, your **Ground**, leaves a trail of **Blight** and lays **Eggs** on it, and runs from you and your **Noise**. Its touch is harmless. Destroying it turns the part of its trail that is still fresh back into what it was, your **Ground** or free floor, and the **Eggs** there are gone.
_Avoid_: Sneaker, eraser

**Egg**:
What a **Blighter** lays on the **Blight** it leaves. It hatches into three **Larvae** unless your body breaks it first, or its **Cell** stops being **Blight**. Shots pass over it.
_Avoid_: Nest, spawn

**Larva**:
The small **Monster** that hatches from an **Egg**. It comes at you from anywhere, also when you are **Hidden**, and dies with its first touch. That is a **Hit** only while you stand still and aren't **Safe**: moving onto it squashes it. Neither **Eggs** nor **Larvae** give **Shards**, raise the **Multiplier** or count towards the **Pressure**.
_Avoid_: Baby, minion, spawn

**Ghost**:
The **Monster** that comes when you stay too long after the **Goal**. It moves only along rows and columns, pauses between two moves, and gets faster. Nothing stops it, and it leaves only when you do or when you lose a **Life**. Each **Life** it takes makes it come back sooner on that **Board**. For two there is one for each, in their color, and its touch costs a **Life** whoever it is after.
_Avoid_: Baron, reaper, timer

**Carrier**:
A **Monster** that holds a **Shard**, and shows it from the moment it arrives, not in the warning before. Its **Shell** takes some of your shots before its **Toughness** does, and it always leaves its **Shard** when it is destroyed, whatever does it. Only an **Exploder** that bursts takes its **Shard** with it. **Hunters**, **Dashers**, **Exploders** and **Blighters** can be one, and no more than two are on the **Board** at a time.
_Avoid_: Piñata, loaded, golden, elite

**Shell**:
The gold edge around a **Carrier**. It gets dull with the first shot, and breaks before the **Carrier** itself can be hurt. A **Crush**, a **Drop** or a **Purge** ignores it.
_Avoid_: Shield (that is yours), Armor (that is a **Boss**'s)

**Mood**:
What a **Hunter** is doing: roaming, curious about something it heard or lost, or angry at something it sees.

**Prey**:
The player a **Hunter** or a **Dasher** is after. It keeps to them until it loses them, whatever their **Partner** does. That of an **Exploder** is whoever has lit its **Fuse**. A **Ghost** has one player it is after all the time.
_Avoid_: Target, victim

**Bounce**:
A **Monster** being thrown back from your body when they touch, whether or not it is a **Hit**. It costs the **Monster** no **Toughness**, and your shots don't cause it.
_Avoid_: Knockback, pushback, collision

**Crush**:
Destroying a **Monster** by stepping onto it on your **Ground**, with the edge of the **Board** or your **Partner** right behind it, so that it has nowhere to be pushed. Its **Toughness** doesn't matter.
_Avoid_: Squash, smash

**Drop**:
Destroying a **Dasher**, an **Exploder** or a **Blighter** by stepping onto it on your **Ground**, with a **Pit** right behind it, by a **Collapse** under it, or by a **Pull** over a **Pit** or a fallen patch. Its **Toughness** doesn't matter. A **Hunter** flies, so it can't be dropped.
_Avoid_: Fall, push, and Drop for the **Shard** a destroyed **Carrier** leaves

**Toughness**:
How many of your shots it takes to destroy a **Monster**. For a **Boss** it counts something else: **Stomps** on your **Ground** for the **Stomper**, falls through a bridge for the **Gatekeeper**, and **Forms** for the **Rival**.
_Avoid_: Hits, health, hit points

**Pressure**:
How many **Monsters** can be on the **Board** at once, and how fast its **Hunters** are. It rises with your **Share**, or with the damage done to a **Boss**, and from the **Goal** on it rises with time. The **Ghost** doesn't count, and of **Blighters** no more come after the **Goal**.

### Bosses

**Boss**:
The one big **Monster** that ends a **World**. It doesn't count towards the **Pressure**, and it can't be **Crushed** or **Dropped**. The **Rival** is **Shoved** instead.

**Stomper**:
The **Boss** of the first **World**: sixteen plates, four by four, that roam in small hops and then leap up to **Stomp**.
_Avoid_: Tiler

**Stomp**:
The **Stomper** landing on sixteen **Cells**, where its shadow showed it would. It takes them from your **Ground**. If all of them were yours, it hurts the **Stomper**, or takes nothing while its **Armor** is closed. Those that weren't yours are left **Cracked**, and a **Shockwave** runs out from it.
_Avoid_: Landing, slam, and Stomp for its small hops

**Shockwave**:
What a **Stomp** sends out if any of its **Cells** wasn't yours: a front as wide as the **Stomper** that runs from each of its four sides to the edge of the **Board**. It hurts you on your **Ground** too, and takes none of it. Red paths show where it will go.
_Avoid_: Blast, ripple, laser

**Cracked**:
A **Cell** you can't **Capture** for a while, because a **Stomp** landed on it before it was your **Ground**. It mends by itself.
_Avoid_: Broken, burnt, blocked

**Gatekeeper**:
The **Boss** of the second **World**: two guards who carry a gate from hall to hall. It hears your **Captures** anywhere, comes right beside you, trembles, and opens its gate for a **Pull**. A bridge that is all your **Ground** falls under it, as a **Collapse** that doesn't leave the bridge yours, and hurts it. While its **Armor** is closed the bridge holds. It takes such a bridge only if there is no other way, and never while the one it fell through is gone.
_Avoid_: Guard, golem, and gate on its own (say the **Gatekeeper**'s gate; the way out is the **Door**). Texts for the player on its own **Board** may say just "the gate"

**Pull**:
What the **Gatekeeper**'s open gate does to everything within its reach: it drags you and the **Monsters** towards it, **Cell** by **Cell**. Walking away works, only slower. Going through the gate, or over a **Pit** or a fallen patch, costs you a **Life**, on your **Ground** too. **Monsters** are swallowed, or **Dropped** if they walk.
_Avoid_: Suck, vacuum, wind, magnet

**Rival**:
The **Boss** of the third **World**: a body like yours that leaves **Blight** where it **Captures**, with a **Heart** in the middle, and shoots once it has been hurt. With more than five **Ranks** in all when you arrive, it is faster at everything it does. It has three **Forms**, **Square**, **Angle** and **Dot**. It loses one when it is **Shoved** against the edge or into a **Pit**, and one for each mark your **Share** passes, until you fall back under the mark. Only a **Shove** can take the last. Its touch is harmless.
_Avoid_: Clone, twin, double, enemy player

**Shove**:
A step that pushes the other body back one **Cell**, between you and the **Rival**. It works on your **Ground** for you and on **Blight** for the **Rival**, never on free floor, and only if the one who steps has at least the other's **Size**. Against the edge of the **Board** or into a **Pit** it costs you a **Life**, or the **Rival** a **Form**. At the edge the body is crushed flat, and into a **Pit** it falls.
_Avoid_: Push, bump, and Shove for what your step does to other **Monsters** (that is a **Bounce**, a **Crush** or a **Drop**)

**Armor**:
What keeps the **Stomper** or the **Gatekeeper** from being hurt while your **Share** is too small. It opens when your **Share** is large enough, and closes again when you lose **Ground**. The **Rival** has none.
_Avoid_: Shield (that is yours), guard, Goal

**Stun**:
Your shots stopping a **Boss** for a while: the **Stomper** once between two **Stomps**, the **Gatekeeper** once between two **Pulls** and never during one, the **Rival** once between two **Captures**. It delays what comes next and costs no **Toughness**. The **Rival**'s laser does it to you too: for a moment you can't move, **Capture** or fire.
_Avoid_: Freeze, daze

### Score

**Score**:
Your total for the **Run**. It is a number to beat and never makes you stronger.
_Avoid_: Percent captured (that is your **Share**)

**Points**:
What a **Capture**, or anything that hurts a **Boss**, adds to your **Score**. A **Cell** gives **Points** only once per **Board**, even if you lose it and take it back.
_Avoid_: Shards

**Multiplier**:
What your **Points** are multiplied by when you earn them, from one to five. Destroying **Monsters** raises it.
_Avoid_: Bonus, rank

**Spree**:
The time during which your **Multiplier** is above one. Kills and **Captures** that give **Points** keep it going, and any **Hit** ends it.
_Avoid_: Combo, chain, streak

**Daring**:
Said of a **Capture** you finish while a **Monster** is after you or your **Partner**: an angry **Hunter**, a **Dasher** that lines up, aims or dashes, a **Larva**, or the **Ghost** as soon as it is there.
_Avoid_: Risky, brave

**Full**:
Said of a **Capture** in which every **Cell** under your body gives **Points**. A **Dot** is too small for it.
_Avoid_: Perfect, clean

### Music and voice

**Layer**:
A part of a **Board**'s music that joins in as your **Share** grows.
_Avoid_: Track, level

**Jingle**:
A short tune that takes the place of the music when a **Run** starts or ends, a **Board** or a **World** is cleared, or you set a new best **Score**.
_Avoid_: Sting, fanfare, and Jingle for a sound that plays over the music

**Callout**:
A word or two that the voice says about you or the **Run**, such as "speed up" or "game over". About **Monsters** it says only that you **Crushed** one, or "goodbye" when your own step **Drops** one. Only one is heard at a time, and danger and endings cut the others off.
_Avoid_: Phrase, line, announcement
