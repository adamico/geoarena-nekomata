# Shards are spent on a Power Bar

Shards have no letter. Each one lights the next slot of a bar (piece, speed,
capture, laser, shield, then piece again), and one button buys the lit slot and clears
the bar. A slot's place is its price, and one purchase is a whole rank. Slap
Fight and Gradius are the models. The bar is also the only way to grow, because
pieces lying on the floor would make its first slot worthless.

A wallet with a price per slot was considered. It is more flexible, but picking
a slot takes attention while monsters chase you. The moving highlight needs one
button and turns every shard into a choice: buy now or push on. The cost is that
one capture can uncover two shards and carry you past the slot you wanted.

Shields come last, and one purchase covers every cell of the body, whatever its
form. This changes ADR 0002, where only a Square had shields and each extra
piece gave one. A single shield would be a bad buy at the highest price, since
one shard already buys a piece that takes a hit too.

New shards arrive as you capture, not all at the start and not on a clock. A
fixed set settles the route from the first second, and a clock would pay you for
waiting safely on your own ground.

Decided by Andrea on 2026-12-25.

Built as a separate test page first. Kept by Andrea on 2026-12-25, after playing
both versions.

Changed by Andrea on 2026-12-26: one purchase covers at most four cells, because the
Square now has nine. See ADR 0002.

Changed by Andrea on 2026-12-26: one purchase adds a single shield. Filling every cell
at once made shields too strong. The doubt above still stands for small forms, but a
Square can't buy pieces, so for it a shield is the only extra hit.

Changed by Andrea on 2027-01-01: a Monster's shard is decided when it arrives, not when it
is destroyed. One in four comes as a Carrier, with a gold shell that takes two extra
shots, and always leaves its shard. A roll at death was a surprise you couldn't play for.
Now you see which Monster to go after, and pay for it. If you leave the others alone they
fill the board's limit, so fewer Carriers come: that is on purpose.

Changed by Andrea on 2027-01-02: too many Carriers. They outlive the others, so they
piled up until every Monster was one. Now no more than two are on the board at a time.
