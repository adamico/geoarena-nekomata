# The game has a repository of its own

The Nekomata version of Geoarena started in a private repository, beside its PICO-8
and TIC-80 versions. Only the Nekomata version is still developed, so it moved here,
to be public and playable on Nekomata's community page. OBSI did the same.

## Considered options

- Develop there and copy each release here. That adds a step to every release, and
  players can't see the issues.
- Publish the shared repository. Its whole history would become public, and visitors
  would have to find the game among older versions.

## Consequences

- The history starts here. The earlier one stays in the private repository.
- The open issues were written again here. The other records in this folder came along
  as they were.
- The default keys moved from a script in the web page into `src/controls.lua`, because
  the community page doesn't load such scripts.

Decided by Andrea on 2026-12-26.
