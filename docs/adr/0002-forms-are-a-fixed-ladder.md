# Forms are a fixed ladder

Each size has exactly one form: Dot, Line, Angle, Zigzag, Square. The player
only turns it. That leaves nothing to explain, and a hit reads at a glance
because the body loses a visible step.

The alternatives were letting the player reshape among forms of the same size,
which makes a deeper puzzle but needs one more button, and attaching pieces
where they touch, which is the most surprising and the hardest to balance.

Forms are stored as lists of cell offsets, so reshaping can be added as data
plus one control. The sign to look for: late in a board, players see the gap
they want but never have the form for it.

Decided by Andrea on 2026-12-24.

Added by Andrea on 2026-12-24: a Square turns further pieces into shields, up to
four, and a hit takes a shield before it takes a form. The ladder is unchanged,
and a hit still shows on the body, because one of its yellow cells goes dark.
Unlike a piece knocked off the body, a lost shield is destroyed. If it dropped,
you could pick it straight back up and a shielded Square would hardly wear down.

Changed by Andrea on 2026-12-24: a piece knocked off the body is now destroyed
too, like a shield. Destroyed monsters leave enough pieces, and picking the lost
one back up made a hit cost almost nothing.

Changed by Andrea on 2026-12-25: pieces and shields are bought on the Power Bar,
and any form can have shields. See ADR 0004.

Changed by Andrea on 2026-12-26: the Square covers three by three cells instead of
two by two. A tester found the Zigzag stronger, and it was: both took four cells at
the same speed, but the Zigzag was wider and could turn, so without a laser the
fifth piece bought only one more hit. The Zigzag is unchanged. The bigger Square
holds a capture half as long again, needs nine cells of ground to be safe, and still
carries at most four shields. That limit is for now: shields get a balance session
of their own. A sixth form after the old Square was turned down, because it would
have kept the weak step. The boss grew with it, see ADR 0006.
