# Accelerated Decay — port notes (pilot / P3 logic tier)

Ported from: Accelerated Decay 21.0.0 by nanite (repo `github.com/nanite/AcceleratedDecay`);
original author ErrorMikey. Licence: Modrinth metadata = LGPL-3.0-only,
repository LICENSE.md = GPL-3.0 (conflict noted). **Local-only; never publish.**

**Format: the SDK package (2026-11-18).** The retired `.hnmod` container was replaced by one flat
`.hmod` — `horizon-mod.toml` + `Cargo.toml` + `src/lib.rs` (`impl mod_api::Hooks`) + `src/runtime.rs`
— at SDK nightly **`0b14f8acfd97fa2c750e42795249dcc981178ca4`** (mod API `0.2`, mixins
**`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`**), version **0.2.0**. The
[`## Migration to the SDK format`](#migration-to-the-sdk-format-2026-11-18-sdk-0b14f8a) section at
the end carries the file map, the helper→hook table and every trap; the retired 0.1.0 tree is kept
at `../_shared/evidence/accelerateddecay/retired-hnmod-0.1.0/`.

Status: `ported-partial`, migrated to the SDK format on 2026-11-18 (0.2.0, same rules, same tests)
and before that re-pinned to the campaign pin **`1d63e0a5` /
`5a64af93`** on 2026-11-10 (from `83ad384f` / `e8cd0aa` on 2026-11-06).
Runtime library (`runtime.rs`) is pure, standalone, unit-tested (15/15 pass),
compiled clean (`clippy -D warnings` clean). Hooks scaffolded, bundled and
staged against the pinned Horizon source; the staged compile (`check`) and
embedded tests (`test`) pass.

The re-pin keeps the current removal writer (`native_set_block` with
`UPDATE_ALL`). `REPIN-AUDIT.md` A1–A5 would be closed by
`native_machine_destroy_block`, but that helper is an **unstamped draft**
(`tools/native-hook-fragments/machine_breaking.json`, absent from
`native-hooks.json`), so the campaign does not use it; A1 (loot), A3 (level
event 2001), A4 (`BLOCK_DESTROY`) and A5 (arbitrary-fluid legacy block) remain
the gap. A2 (a cancelable break event) stays blocked.

## Pin ruling (2026-11-02)

The template pin `ba6344a` (2026-10-30) exposes only **13** named hooks and
does not contain `destroy_block`, `server_tick` or `level_tick_post`, so the
bundle cannot be planned there. This port pins
**`c9d474d` (`nightly-source/2026-11-01-c9d474d`)**, the newest *tagged*
nightly: 108 hooks, all three of ours with the same signatures, plus
`native_server_block`/`native_set_block`/`native_server_block_in_tag`/
`native_block_in_tag` and the `flags` module. `compatibility.json` records
the revision and the `game.rs` hash. (Checkout HEAD `fbb17c980` is newer —
186 hooks — but untagged; a tag keeps pinned mods buildable.)

Consequence of that revision: `native_state_block` does not exist there; the
glue reads the block name through
`game.pack.assets.registry.state(state)`, which is what the tag check needs.
`NativeTickId` has no accessor at that revision, so the engine keeps its own
running server-tick count (`Core::tick`); the world epoch is compared as an
opaque `NativeWorldEpoch` value (`Option` equality), which needs no accessor.

## Behaviour (upstream source, tag `r/1.21/21.0.0`)

The mod removes members of `#minecraft:leaves` that are "ready to be decayed"
(`distance == 7`, `!persistent`) one **real second** after a `#minecraft:logs`
break. The scan is a single flood fill over the full **26-neighbour** cube
that expands only through already-ready leaves; it has no radius, budget,
retry or cap. Each collected leaf is broken outright: loot with the breaking
player, one block-break level event per tree, `BLOCK_DESTROY`, and the
**fluid's legacy block** — water for a `waterlogged` leaf, air for a dry one.

The port matches the predicate, the one-second (20-tick) delay, the
26-neighbour reach and the water. It deviates deliberately with per-tick read
and removal budgets, retries, a search radius, a merge cap and an age limit
(safety valves for pathological modded trees), and its removal is a plain
`native_set_block`: the pin has no drop-loot, item-entity or cancelable
break-event API (see "Known gaps").

## Scope

- P3 logic tier (`logic` in ATM10 CSV; `ledger.csv` class `content`, tier
  `logic`); P0 in this port campaign. `horizon/docs/modpacks.md`'s logic tier
  is "behaviour callbacks (use, place, break, ticks), server events, config";
  the port is exactly that, with no content carry (the mod has no blocks,
  items or data of its own), so the package has no `assets/` or `data/`
  directory — a code-only `.hmod` is valid.
- No data content needed (mod has no blocks/items of its own); since the SDK
  migration the code half *is* the `.hmod`.
- No config file (original has none).
- No energy/capability/network dependency.

## Hooks used (retired 0.1.0 bundle; the SDK mapping is in the migration section)

| Hook | Target (v1) | Helper | When it runs |
|---|---|---|---|
| `destroy_block` | `native_destroy_block` (API 14) | `destroy.rs` (HEAD) | When a block is broken; records an anchor when the broken block is a `#minecraft:logs` member. Does NOT cancel the break. |
| `server_tick` | `native_server_tick` (API 4) | `tick.rs` (HEAD) | At the start of a running authoritative server tick; reads the engine asks for (read scope granted) and queues ready-leaf removals. |
| `level_tick_post` | `native_level_tick_post` (API 4) | `level_tick.rs` (HEAD) | After each level's pass, with that level in place; executes the queued removals for that dimension with `UPDATE_ALL`. |

## Shared-state design

Per the mixin rules: one private function per helper file; the pure engine in
`runtime.rs` (module `accelerateddecay`); cross-hook state and all game access
in a second support module `support.rs` (module `accelerateddecay_state`), a
`Mutex<Option<Core>>` static. Support modules carry no `//!` or `#![...]`
items — the planner rejects them (`E_MODULE`), so file headers are `//`.

Why two hooks for one tick: reads need the server-tick hook's read scope and
dispatch by dimension; writes are only accepted for the level currently
swapped in, which is exactly `level_tick_post`. The engine therefore runs at
`ServerTickStart` (queueing `Removal`s) and the following level passes execute
them.

Skills: superpowers/using-superpowers,verification-before-completion; BeautifulRust/rust-best-practices

## Review fixes (2026-11-18)

The reviewer's source review of PR #1194 (`var/review-all/1194-accelerateddecay.md`) left one
finding; it is fixed in **0.2.1** (`31764 B`, sha256 `bc8e6e471617efa07ae4936155ac97edc42b583bbfbac6e6170471516952fbaf`).

- **`src/lib.rs:147` — decay selected leaves at `ServerTickStart` and blindly wrote air or water
  after the level tick, so a block that replaced the selected leaf in between was overwritten.** A
  removal now carries the block the decision was taken on (`Removal::block`), and the write
  re-reads the live cell and proceeds only while it still holds that same leaf, still at
  `distance == 7` and still not persistent; the water flag comes from the live cell, not the stale
  decision (`runtime::confirm_removal`). Test:
  `runtime::tests::a_removal_writes_only_while_the_same_ready_leaf_is_still_there` (a replaced
  block, another leaf species, a leaf that became persistent, a reset distance and an unreadable
  cell are all left alone).

**In-game leg:** `ports/tools/launcher-game.sh run accelerateddecay` → `PASS` + `E2E EXIT:0`,
control `FAIL: a leaf or a log is left in the box around the felled column` + `EXIT:1`, recorded in
`ports/_shared/evidence/accelerateddecay-e2e/`.

## Verification — campaign-pin migration `1d63e0a5` (2026-11-10)

`compatibility.json` and the mixin plan now name Horizon
`1d63e0a5a37a7a708eb0b32b49bf0dfeb28ed8a9` (`game.rs` SHA-256 `64813cf4…cef80f`)
/ horizon-mixins `5a64af938ec86b00d53d16a408aabc0038fb3e57`; `tools/horizon.py`
is the campaign template's wrapper (`--lib game::accelerateddecay::`). The
ladder ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`:

| Check | Result |
|---|---|
| `cargo fmt --check` + `rustfmt --edition 2024 --check mixins/accelerateddecay/*.rs` | clean |
| `cargo clippy --all-targets --locked --offline -- -D warnings` | exit 0, **0 warnings** |
| `cargo test --locked --offline` | **15 passed**, 0 failed |
| `tools/horizon.py stage/check/test/build --horizon …/pins/horizon-1d63e0a` | `cargo_exit: 0`, **0 warnings**, 15 embedded tests, fast build |
| `tools/e2e.sh` (default; shared 1d63e0a5 `horizon-ctl`) | **PASS**, `EXIT:0` — `ports/_shared/evidence/accelerateddecay/e2e.log` |
| `SELFTEST=1 tools/e2e.sh` | **exit 1** at the flipped assertion — `e2e-selftest.log` |
| `tools/package.py` | `.hnmod` **13,016 B**, SHA-256 `f45203056a580572d1cabddb0e17d91d4027d80d361f5143f2fa768a0fb8d4f0`, 7 entries |

The waterlogged-leaf phase moved to an elevated stone arena at y=149/150: a
red-sand ledge above the old Overworld site fell into the water cell at
`1d63e0a` and replaced it, so the scene is now independent of generated
terrain. The leaf still becomes `minecraft:water`; the untouched waterlogged
control stays a leaf.

## Verification results (2026-11-02)

Upstream-fidelity pass (delay 20, 26 neighbours, waterlogged removal) run
test-first: the new delay/26-neighbour tests failed on the old engine
(`left: 6, right: 20`; `removed []` for the diagonal leaf) and the
waterlogged test failed to compile until `Snapshot`/`Removal` carried the
flag, before the implementation.

- `cargo fmt` — clean.
- `cargo clippy --all-targets --locked --offline -- -D warnings` — clean
  (exit 0).
- `cargo test --locked --offline` — **15/15 pass** (first removal exactly 20
  ticks after the break, 26-corner reach, wider gap not crossed, waterlogged vs
  dry removal, canopy removal, non-ready/persistent/stone survival, search
  branching, budgets, cap, expiry, dimension carry, anchor dedupe).
- Bundle planning against the pin — passes (`stage` applied the bundle:
  3 injections, 2 modules).
- Staged compile `tools/horizon.py check` — **`cargo_exit: 0`**: the modified
  `horizon-client` binary builds with both injected modules and all three
  helpers.
- Staged `tools/horizon.py test` — **`cargo_exit: 0`, `15 passed; 0 failed;
  531 filtered out`**, run inside the modified `horizon-client` binary
  (`game::accelerateddecay::tests`); no warnings name the injected module.

Implemented scope is verified end-to-end at the pinned revision. The port stays
`ported-partial` because of the loot/drop gap and the player-break-only trigger
(both documented above), not because of build or test failures.

## Known gaps

- **Removal is not a full break.** Upstream fires a cancelable
  `BlockEvent.BREAK` per leaf (`:61-64`), drops the block's loot with the
  breaking player (`Block.dropResources`, `:124-125`), plays the block-break
  level event `2001` once per tree (`:119-121`), sets the fluid's legacy block
  with flags `3` (`:128`) and fires `GameEvent.BLOCK_DESTROY` (`:129`). At pin
  `c9d474d` Horizon has **no drop-resources API and no item-entity spawn API**
  (`native_item_entities` is read-only), **no callable cancelable break event**
  (the `destroy_block` hook is a listener, not an event bus), **no level-event
  call** for `2001` and **no `BLOCK_DESTROY` game-event helper**. The port does
  the only part the pin allows: `native_set_block` with `UPDATE_ALL` (flags 3),
  choosing `minecraft:water` through `default_state` for a waterlogged leaf and
  `minecraft:air` otherwise. No saplings/sticks/apples drop and no
  sound/particles play.
- **Fluid state beyond water.** Upstream writes
  `fluidState.createLegacyBlock()` for whatever fluid is in the leaf; the pin
  exposes no fluid-state read and no legacy-block helper, so the port keys off
  the leaf's `waterlogged` property only. Vanilla leaves only carry water and
  leaves are the only block this mod removes, so no observed case is lost.
- **Deliberate safety deviations** (not upstream behaviour): `SEARCH_RADIUS`
  24 blocks, `PASS_READS` 256 and `PASS_REMOVALS` 24 per server tick,
  `RETRY_TICKS` 4 / `MAX_ATTEMPTS` 12, `MAX_MERGES` 32, `MAX_AGE` 400 ticks,
  and coalescing a second break at the same `(dimension, pos)` into the
  existing merge. Upstream scans one due tree in a single unbounded pass and
  drops the entry, so a very large canopy may take several of our ticks.
- Only player-caused log removal is seen (`destroy_block`). Logs removed by
  explosions, fire, machines or other mods do not open a merge.
- The search box (±24 blocks from the anchor) bounds every merge; giant modded
  trees beyond it keep their outer leaves until a random tick decays them.
- Tag membership comes from the merged server tags, so datapack/modded trees
  work without a data carry.
- No config (the original has none) and no energy/capability use.

## Licence policy

Ported locally per ARCHITECTURE.md §8. Publishing requires: (a) licence allows
derivatives (GPL-3.0 or LGPL-3.0-only confirmed), and (b) explicit maintainer
approval. Until both are confirmed, this stays in `ports/` only.

## In-game check

`tools/e2e.sh` launches the staged fast build with the prepared 26.3
resources, turns random ticks off, fells a log column, plants ready-to-decay
leaves plus a control leaf, and prints the block box afterwards (any removal
is the port).

## Verification results (in-game)

Run 2026-11-02, pin `c9d474dd9116e84c243f8992d75c11314df56f06`, fast staged
build (`target/horizon-cargo/fast/horizon-client`, 15 `accelerateddecay`
symbols in the binary), prepared 26.3 resources, headless, scratch home.

Caveat: this in-game run predates the upstream-fidelity pass (delay 20 ticks,
26-neighbour scan, water for a waterlogged leaf). The scenario's `wait 60`
still exceeds the 20-tick delay, but a re-run on the rebuilt fast binary is
pending (the dispatcher batches fast builds).

`cd ports/accelerateddecay && timeout 400 tools/e2e.sh` — **exit code 0**.

Gamerule line (verbatim):

```
{"chat":["Game rule random_tick_speed is now set to 0"],"ok":true}
```

Six column leaves planted (verbatim), all six inside the reported box:

```
{"chat":["Changed the block at 0, 64, 1"],"ok":true}
{"chat":["Changed the block at 0, 65, 1"],"ok":true}
{"chat":["Changed the block at 0, 66, 1"],"ok":true}
{"chat":["Changed the block at 1, 65, 0"],"ok":true}
{"chat":["Changed the block at -1, 65, 0"],"ok":true}
{"chat":["Changed the block at 0, 67, 0"],"ok":true}
```

Three player breaks of the log column (`destroy_block` path):

```
{"block":"minecraft:air","block_before":"minecraft:oak_log[axis=y]","drops":{},"items_left_on_ground":0,"ok":true,"on_ground":[],"picked_up":{},"pos":[0,64,0],"ticks":1}
{"block":"minecraft:air","block_before":"minecraft:oak_log[axis=y]","drops":{},"items_left_on_ground":0,"ok":true,"on_ground":[],"picked_up":{},"pos":[0,65,0],"ticks":1}
{"block":"minecraft:air","block_before":"minecraft:oak_log[axis=y]","drops":{},"items_left_on_ground":0,"ok":true,"on_ground":[],"picked_up":{},"pos":[0,66,0],"ticks":1}
```

Final `blocks -2 62 -2 2 70 2` reply, verbatim (after `wait 60` ticks ≈ 3 s):

```json
{"blocks":[[-2,62,-2,"minecraft:red_terracotta"],[-1,62,-2,"minecraft:red_terracotta"],[0,62,-2,"minecraft:red_terracotta"],[1,62,-2,"minecraft:red_terracotta"],[2,62,-2,"minecraft:red_terracotta"],[-2,62,-1,"minecraft:red_terracotta"],[-1,62,-1,"minecraft:red_terracotta"],[0,62,-1,"minecraft:red_terracotta"],[1,62,-1,"minecraft:red_terracotta"],[2,62,-1,"minecraft:red_terracotta"],[-2,62,0,"minecraft:red_terracotta"],[-1,62,0,"minecraft:red_terracotta"],[0,62,0,"minecraft:red_terracotta"],[1,62,0,"minecraft:red_terracotta"],[2,62,0,"minecraft:red_terracotta"],[-1,62,1,"minecraft:red_terracotta"],[0,62,1,"minecraft:red_terracotta"],[1,62,1,"minecraft:red_terracotta"],[2,62,1,"minecraft:red_terracotta"],[-2,62,2,"minecraft:red_sand"],[-1,62,2,"minecraft:red_terracotta"],[0,62,2,"minecraft:red_terracotta"],[1,62,2,"minecraft:red_terracotta"],[2,62,2,"minecraft:red_terracotta"],[-2,63,-2,"minecraft:orange_terracotta"],[-1,63,-2,"minecraft:stone"],[0,63,-2,"minecraft:stone"],[1,63,-2,"minecraft:stone"],[2,63,-2,"minecraft:orange_terracotta"],[-2,63,-1,"minecraft:orange_terracotta"],[-1,63,-1,"minecraft:orange_terracotta"],[0,63,-1,"minecraft:orange_terracotta"],[1,63,-1,"minecraft:orange_terracotta"],[2,63,-1,"minecraft:orange_terracotta"],[-2,63,0,"minecraft:orange_terracotta"],[-1,63,0,"minecraft:orange_terracotta"],[0,63,0,"minecraft:orange_terracotta"],[1,63,0,"minecraft:orange_terracotta"],[2,63,0,"minecraft:orange_terracotta"],[-1,63,1,"minecraft:orange_terracotta"],[0,63,1,"minecraft:orange_terracotta"],[1,63,1,"minecraft:orange_terracotta"],[2,63,1,"minecraft:orange_terracotta"],[-1,63,2,"minecraft:red_sand"],[0,63,2,"minecraft:red_sand"],[1,63,2,"minecraft:orange_terracotta"],[2,63,2,"minecraft:orange_terracotta"],[-2,64,-2,"minecraft:orange_terracotta"],[2,64,-2,"minecraft:orange_terracotta"],[-2,64,-1,"minecraft:orange_terracotta"],[-1,64,-1,"minecraft:orange_terracotta"],[1,64,-1,"minecraft:orange_terracotta"],[2,64,-1,"minecraft:orange_terracotta"],[-2,64,0,"minecraft:orange_terracotta"],[-1,64,0,"minecraft:orange_terracotta"],[1,64,0,"minecraft:orange_terracotta"],[2,64,0,"minecraft:orange_terracotta"],[-1,64,1,"minecraft:red_sand"],[1,64,1,"minecraft:orange_terracotta"],[2,64,1,"minecraft:orange_terracotta"],[1,64,2,"minecraft:orange_terracotta"],[2,64,2,"minecraft:orange_terracotta"],[-2,65,-2,"minecraft:orange_terracotta"],[2,65,-2,"minecraft:orange_terracotta"],[-2,65,-1,"minecraft:orange_terracotta"],[-1,65,-1,"minecraft:orange_terracotta"],[1,65,-1,"minecraft:orange_terracotta"],[2,65,-1,"minecraft:orange_terracotta"],[-2,65,0,"minecraft:orange_terracotta"],[2,65,0,"minecraft:orange_terracotta"],[1,65,1,"minecraft:orange_terracotta"],[2,65,1,"minecraft:orange_terracotta"],[1,65,2,"minecraft:red_sand"],[2,65,2,"minecraft:orange_terracotta"],[-2,66,-2,"minecraft:orange_terracotta"],[2,66,-2,"minecraft:orange_terracotta"],[-2,66,-1,"minecraft:orange_terracotta"],[-1,66,-1,"minecraft:orange_terracotta"],[1,66,-1,"minecraft:orange_terracotta"],[2,66,-1,"minecraft:orange_terracotta"],[-2,66,0,"minecraft:orange_terracotta"],[-1,66,0,"minecraft:orange_terracotta"],[1,66,0,"minecraft:orange_terracotta"],[2,66,0,"minecraft:orange_terracotta"],[1,66,1,"minecraft:orange_terracotta"],[2,66,1,"minecraft:orange_terracotta"],[2,66,2,"minecraft:orange_terracotta"],[-2,67,-2,"minecraft:orange_terracotta"],[-1,67,-2,"minecraft:orange_terracotta"],[0,67,-2,"minecraft:orange_terracotta"],[1,67,-2,"minecraft:orange_terracotta"],[2,67,-2,"minecraft:orange_terracotta"],[-2,67,-1,"minecraft:orange_terracotta"],[-1,67,-1,"minecraft:orange_terracotta"],[0,67,-1,"minecraft:orange_terracotta"],[1,67,-1,"minecraft:orange_terracotta"],[2,67,-1,"minecraft:orange_terracotta"],[-2,67,0,"minecraft:orange_terracotta"],[-1,67,0,"minecraft:orange_terracotta"],[1,67,0,"minecraft:orange_terracotta"],[2,67,0,"minecraft:orange_terracotta"],[1,67,1,"minecraft:orange_terracotta"],[2,67,1,"minecraft:orange_terracotta"],[2,67,2,"minecraft:red_sand"],[-2,68,-2,"minecraft:red_sand"],[-1,68,-2,"minecraft:red_sand"],[0,68,-2,"minecraft:red_sand"],[1,68,-2,"minecraft:red_sand"],[2,68,-2,"minecraft:red_sand"],[-2,68,-1,"minecraft:red_sand"],[-1,68,-1,"minecraft:red_sand"],[0,68,-1,"minecraft:red_sand"],[1,68,-1,"minecraft:orange_terracotta"],[2,68,-1,"minecraft:orange_terracotta"],[-2,68,0,"minecraft:red_sand"],[-1,68,0,"minecraft:orange_terracotta"],[0,68,0,"minecraft:orange_terracotta"],[1,68,0,"minecraft:orange_terracotta"],[2,68,0,"minecraft:orange_terracotta"],[-2,68,1,"minecraft:orange_terracotta"],[1,68,1,"minecraft:red_sand"],[2,68,1,"minecraft:orange_terracotta"],[1,69,-1,"minecraft:red_sand"],[2,69,-1,"minecraft:red_sand"],[-1,69,0,"minecraft:red_sand"],[0,69,0,"minecraft:red_sand"],[1,69,0,"minecraft:red_sand"],[2,69,0,"minecraft:red_sand"],[-2,69,1,"minecraft:red_sand"],[-1,69,1,"minecraft:red_sandstone"],[2,69,1,"minecraft:red_sand"],[-2,69,2,"minecraft:red_sandstone"]],"counts":{"minecraft:orange_terracotta":80,"minecraft:red_sand":24,"minecraft:red_sandstone":2,"minecraft:red_terracotta":23,"minecraft:stone":3},"from":[-2,62,-2],"to":[2,70,2]}
```

Final `block 10 64 0` reply, verbatim:

```json
{"block":"minecraft:oak_leaves","loaded":true,"pos":[10,64,0],"state":"minecraft:oak_leaves[distance=7,persistent=false,waterlogged=false]"}
```

Result: **0 of the six column leaves are still present** and no log is left in
the box (`counts` = orange_terracotta 80, red_sand 24, red_sandstone 2,
red_terracotta 23, stone 3 — no `minecraft:oak_leaves`, no
`minecraft:oak_log`); **the control leaf is still `minecraft:oak_leaves`**
(`distance=7,persistent=false`). The script now ends with
`PASS: no leaf and no log left in the box; the control leaf is still oak_leaves`.

Attribution: `random_tick_speed 0` stops vanilla leaf decay. In
`horizon-world/src/level/tick.rs` leaves are removed only in the random-tick
`Class::Leaves` arm (line ~342); the neighbour-update arm (line ~174) only
recomputes `distance`. Nothing else in the ticker removes leaves, so with
random ticks off the six removals are the port's queued `level_tick_post`
writes.

### Script fixes needed to get a clean run

`tools/e2e.sh` only; no mod source, helper or manifest was touched.

- The game writes worlds to `./saves` in its working directory, so every run
  used to reopen the previous run's `AccDecayE2E` (gamerule already 0, old
  leaves/stone at the control cells → "Could not set the block"). The script
  now `cd`s into its scratch home and passes `--seed 20261102`, so each run is
  a fresh, identical world.
- The bare `tp 0 64 2` dropped the player into whatever was below and the top
  log was then out of sight, so `break 0 66 0` failed with `no face of block
  [0, 66, 0] is visible from here`. The player now stands on a stone step at
  y=63 on the **-z** side, clears the two cells in front of the column, and
  `ctl wait 10` lets him settle before the breaks.
- Standing on the +z side was wrong anyway: the three leaves at z=1 cover the
  column's faces and `break` then reports `no face of block [0, 64, 0] is
  visible from here`; the leaves stay where the brief puts them, the player
  moved.
- The control cells are cleared with `fill ... air` first, so a generated tree
  cannot turn the control `setblock` into a no-op.
- The check is unchanged and is now enforced: the run fails (exit 1) if any
  `minecraft:oak_leaves` or `minecraft:oak_log` is left in the box, or if the
  control is not `minecraft:oak_leaves`.

Caveat: an earlier run of the old script left an untracked
`saves/AccDecayE2E/` in this port directory (`saves/` is not in `.gitignore`);
it is not used by the fixed script (which runs from the scratch home) and was
left in place rather than deleted.

## Upstream source

Analysed 2026-11-02. Repository `https://github.com/ErrorMikey/AcceleratedDecay`,
tag `r/1.21/21.0.0` (mod 21.0.0, the ATM10 build), commit
`0af99f6e600466c7bc81aaf37261e78caf5f5d57`. Areas read: the single
`AcceleratedDecay.java` (event registration, scheduler, scanner, removal), the
three empty mixin configs, the empty access widener, the NeoForge entry point,
`README.md`, `CHANGELOG.md`, the licence and the gradle metadata. The mod has no
config, data, recipe or lang content.

This source adds the following exact constants and behaviour to the
description above (all three are now implemented; the port's constants and
behaviour match them):

- The delay is **1 real second** after a `#minecraft:logs` break
  (`AcceleratedDecay.java:80`; due test at `:46`), not 6 ticks.
  `MERGE_DELAY` is now **20 ticks** (≈1 s at 20 TPS): the pin exposes no wall
  clock in the hook scope, so the delay is the tick-based approximation.
- The scan is a **single, unlimited 26-neighbour flood fill** through leaves
  that already read `distance == 7 && !persistent` (`:84-88`, `:97-105`).
  There are no read/removal budgets, no retries, no radius, no merge cap and
  no age. The port now scans the **full 26-neighbour cube** but deliberately
  keeps its budgets, retries, radius, merge cap and age as safety valves
  (documented under "Known gaps"), so a huge canopy may span several ticks.
- Removal is a full break: the mod fires `BlockEvent.BREAK` per leaf (another
  listener may cancel), drops the block's loot with the breaking player
  (`:61-66`, `:124-125`), sets the **fluid's legacy block** (water for a
  waterlogged leaf) with flags 3 (`:128`), plays the block-break level event
  once per tree (`:119-121`) and fires `BLOCK_DESTROY` (`:129`). The port now
  preserves **water for a waterlogged leaf** (the `waterlogged` property is
  read and carried to the glue, which sets `minecraft:water` instead of air)
  and uses the same flags value (`UPDATE_ALL` = 3). The loot drop, the
  cancelable per-leaf break event, the particles/sound and `BLOCK_DESTROY`
  stay **API gaps at the pin** (recorded under "Known gaps" and in the
  findings).

Full evidence, per-row comparison and risks:
[`../_shared/upstream/accelerateddecay/FINDINGS.md`](../_shared/upstream/accelerateddecay/FINDINGS.md).

## Verification results (in-game, corrected)

Run 2026-11-02, pin `c9d474dd9116e84c243f8992d75c11314df56f06`, on a fast
build rebuilt after the upstream-fidelity corrections (20-tick delay,
26-neighbour scan, water for a waterlogged leaf). Scratch home, headless,
`random_tick_speed 0`. Only `tools/e2e.sh` (extended, no assertion weakened)
and this section changed.

Commands and exit codes:

1. `python3 tools/horizon.py build --horizon <campaign>/horizon` — **exit 0**
   (`cargo_exit: 0`, 112 s), stage `target/mixins/modded`, binary
   `target/horizon-cargo/fast/horizon-client` (2026-11-02 21:45).
   `strings target/horizon-cargo/fast/horizon-client | grep -c accelerateddecay`
   = **15** (the same count as the earlier note; `nm` shows 14 matching
   symbols, the difference is symbol folding).
2. `cargo build --profile fast --locked --offline -p horizon-client --bin
   horizon-ctl --no-default-features --target-dir <port>/target/horizon-cargo`
   in `target/mixins/modded` — **exit 0**,
   `target/horizon-cargo/fast/horizon-ctl` (it needs no rebuild: the staged
   sources are unchanged since 19:05; `stage_changed: false`).
3. `timeout 500 tools/e2e.sh` — **exit code 0**, log
   `/tmp/opencode/accdecay-e2e.log` (the same run is also
   `/tmp/opencode/accdecay-e2e-run2.log`; a second identical run,
   `-run1.log`, also exited 0).

Evidence, verbatim:

```
{"chat":["Game rule random_tick_speed is now set to 0"],"ok":true}
...six leaves planted at 0,64,1 0,65,1 0,66,1 1,65,0 -1,65,0 0,67,0,
   then three player breaks of 0,64,0 0,65,0 0,66,0 (destroy_block path)...
```

Final `blocks -2 62 -2 2 70 2` reply — **0 `minecraft:oak_leaves` and 0
`minecraft:oak_log` entries** (grep of the reply counts none); its `counts`:

```
{"counts":{"minecraft:orange_terracotta":80,"minecraft:red_sand":24,"minecraft:red_sandstone":2,"minecraft:red_terracotta":23,"minecraft:stone":3}}
```

So all six leaves are gone, including the diagonal 26-neighbour one at
`0,67,0`. Control leaf, verbatim:

```
{"block":"minecraft:oak_leaves","loaded":true,"pos":[10,64,0],"state":"minecraft:oak_leaves[distance=7,persistent=false,waterlogged=false]"}
```

Waterlogged leaf (second, separate column at x=40, z=6; the leaf is at
`41,65,6`), verbatim before and after the scan:

```
waterlogged leaf before the break: {"block":"minecraft:oak_leaves","loaded":true,"pos":[41,65,6],"state":"minecraft:oak_leaves[distance=7,persistent=false,waterlogged=true]"}
waterlogged leaf position after the scan: {"block":"minecraft:water","loaded":true,"pos":[41,65,6],"state":"minecraft:water[level=0]"}
```

In-run counterfactual (same leaf, no felled column within reach, same wait):

```
waterlogged control after the scan (must still be oak_leaves): {"block":"minecraft:oak_leaves","loaded":true,"pos":[40,70,40],"state":"minecraft:oak_leaves[distance=7,persistent=false,waterlogged=true]"}
```

Final line:

```
PASS: no leaf and no log left in the box; the control leaf is still oak_leaves; the waterlogged leaf became water; the unfelled waterlogged control stayed a leaf
```

The box check and the dry control check are unchanged; the run adds (and must
pass) an early-leaf check, both planted-state checks, the water check and the
water control. The water assertion can fail (air fails it) and the control
proves the water comes from the break, not from waterlogging decaying on its
own.

### What the run does and does not time

- `ctl wait N` is exact (a `wait 20` advanced the tick counter by 21), but a
  `ctl block` issued after a `ctl command` returns the **pre-command chunk
  copy**: an immediate read of a freshly setblocked leaf shows `air`, and a
  dry leaf does the same (probed in isolation). A short `ctl wait` before the
  read fixes it; the scenario does that for both planted-state checks.
- The first attempt at a delay assertion (`wait 10` after all three breaks)
  **failed the game run (exit 1)**: a ctl read lands ~15-20 ticks after the
  break (round-trip plus chunk-update lag), so the leaf had already been
  removed. The assertion was replaced, not weakened, by a 13-tick check after
  the **first** break only. In that read the leaf is still present but with
  `distance=2` (Horizon's distance chain re-read it against the two standing
  logs), so the engine retries it; once the other two logs fall the chain
  reaches 7 and the retries remove it. That early check therefore proves "no
  early removal of a not-ready leaf", **not** the 6-vs-20 tick boundary: with
  this harness a read cannot be placed safely between 6 and 20 ticks. The
  exact 20-tick delay is pinned by the unit test (`first removal exactly 20
  ticks after the break`, part of 15/15).
- The first waterlogged attempt (second column at x=6) aborted with "the
  waterlogged test leaf was not planted" — the stale read above, not a state
  syntax problem (`oak_leaves[persistent=false,distance=7,waterlogged=true]`
  parses and sticks). The column was moved to x=40, outside the first
  tree's ±24 block search radius, and the settle wait was added; the water
  then reads `minecraft:water[level=0]` and stays in place (a source block).

Caveat retained from the earlier run: the control cells at `10,64,0` are read
before the second column is built, so its water cannot influence that check;
the second column's water flows away from both the box and the control.

## Review repairs (PR #577)

1. Staging is the orchestrator's (horizon-mods#686).
2. *"Repair the contradictory, truncated description … replace
   `[accelerateddecay](ErrorMikey/AcceleratedDecay)` with an absolute
   original-project link"* — the entry links
   `https://github.com/nanite/AcceleratedDecay` (the repository the jar is built
   from, original author ErrorMikey) and the description now states one scope:
   what the leaf decay does and the removal/loot gap, without the contradictory
   pair of sections.
3. *"Entry/body say GPL-3.0-only; the LICENSE at the release tag is MIT … Provide
   the applicable license and preserved upstream notices"* — the **jar's**
   `META-INF/neoforge.mods.toml` declares `license = "GPL3"`, so the artefact is
   GPL-3.0-only (the jar wins over the repository and the source map). The
   repository `LICENSE` was the stale MIT text; it is now the full **GNU GPL v3**
   with ErrorMikey's notice, matching the entry, and `LICENSE-NOTICE.md` records
   the evidence. The bundle ships `mixins/accelerateddecay/LICENSE` and
   `NOTICE.md`.

### Verification after the repairs

- Artifact: `accelerateddecay.hnmod`, 26,276 B, SHA-256 `8737b84d17c566440568c73eb42177036d8c57b391f8c4119f37063ac121c588` (rebuilt twice, identical bytes; `tools/package.py`; the embedded content equals `content/accelerateddecay.hmod`).
- `upstream_ready.py accelerateddecay --copyleft` exits 0 (READY, GPL-3). `check-skills.py --notes ports/accelerateddecay` exits 0.

## Migration to the SDK format (2026-11-18, SDK `0b14f8a`)

Horizon's mod-API merge (#16941, launcher ≥ 0.2.70) retired the `.hnmod` container, and the
registry closed this port's submission (**PR #789**) with the same reason it gave every other
`.hnmod`: *"republish this as a native `.hmod` with the SDK from the next Nightly"*. The port is now
one flat package, **version 0.2.0**, on SDK nightly **`0b14f8acfd97fa2c750e42795249dcc981178ca4`**
(mod API `0.2`, mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.78).

**Class + tier are unchanged:** class `content`, tier `logic` — three behavioural hooks over the
same pure engine, no machine/deep feature, no content carry.

**`runtime.rs` is byte-identical.** `src/runtime.rs` (763 lines, 15 tests) is
SHA-256 `6f78cfec40a2ab6bee8a76067bf6582208c4b771ae7af3b6db08050538729644`, `cmp`-clean against
the retired `mixins/accelerateddecay/runtime.rs`, **including the copy inside the built package**.
Its 15 tests ran green *before* any glue existed (`runtime-tests-pre-glue.log`).

### Files created

| Path | What it holds |
|---|---|
| `horizon-mod.toml` | the only manifest and identity: `id`, `version = "0.2.0"`, `api = "0.2"`, `side = "both"`, `capabilities = ["registries"]`, `license = "GPL-3.0-only"`, `homepage`/`issues`, and `[native]` with the exact `game`/`horizon`/`mixins` |
| `Cargo.toml` | one crate; the only dependency is `horizon-mod-api` from `.horizon/sdk/` |
| `src/lib.rs` | the one `#[mod_api::horizon_mod] impl Hooks` (three hooks), the `ServerReader`, the state-text → `Snapshot` conversion, and its 3 glue tests |
| `src/runtime.rs` | the old engine, `cp` + `cmp` (byte-identical, sha256 above) |
| `accelerateddecay.hmod` | the delivered package, 30,730 B, port root |
| `.gitignore` | `/target`, `/.horizon`, `/Cargo.lock`, in-game artifacts |

`LICENSE`, `LICENSE-NOTICE.md`, `README.md` and `tools/e2e.sh` stay; `README.md` and `AGENTS.md`
were rewritten for the flat layout (the old text described the retired template).

### Files deleted (and where the evidence went)

All of them into `ports/_shared/evidence/accelerateddecay/retired-hnmod-0.1.0/` **before** the
first build, because a leftover old path refuses the package (trap 1 below):

| Deleted | Why |
|---|---|
| `mixins/accelerateddecay/` (`horizon-mixin.toml`, `runtime.rs`, `support.rs`, `destroy.rs`, `tick.rs`, `level_tick.rs`) | the container is retired; `runtime.rs` → `src/`, the three helpers → one `impl Hooks` |
| `accelerateddecay.hnmod` (26,276 B, sha256 `8737b84d…c588`) | unloadable on launcher ≥ 0.2.70 |
| `compatibility.json` | `[native]` in the manifest is the pin now |
| `rust-toolchain.toml` (1.95.0) | not part of any new package; the pin/launcher decide |
| `Cargo.lock` | no registry dependency of its own, and a lock changes the artefact (trap 5); `/Cargo.lock` is gitignored |
| `tools/horizon.py`, `package.py`, `package.sh`, `test_stage.py`, `test_template.py`, `audit/` | staging, mixin planning and `.hnmod` packaging are gone |
| `.github/workflows/ci.yml` | the template's fixture workflow (clones horizon-mixins, reads `compatibility.json`, runs `test_template.py`); none of that exists any more |
| `AGENTS.md` (old text) | copied to the evidence folder as `AGENTS-old-format.md`, replaced by a flat-layout version |

### Helper → hook mapping

| Retired (0.1.0) | SDK 0.2 | Notes |
|---|---|---|
| `[[injection]] hook = "destroy_block"` HEAD, helper `destroy.rs`, bindings `game`, `pos`, `state` | **`Hooks::player_destroyed_block(&self, host: &mut dyn ServerHost, event: &mut PlayerDestroyedBlockEvent)`** | the acting player's break; `event.pos` + `event.state` replace the bindings. The moment moved from *before* the removal (HEAD of `native_destroy_block`) to *after* it (`Block.destroy`) — the engine reads the anchor's **neighbours**, so the removed log itself is never read |
| `[[injection]] hook = "server_tick"` HEAD, helper `tick.rs`, bindings `game`, `context`, `phase` | **`Hooks::server_tick`** | `event.phase` is `ServerTickPhase`; `event.context.epoch` is a `WorldEpoch` (compare with `==`, no `Cell`), `event.context.tick` a `TickId` |
| `[[injection]] hook = "level_tick_post"` HEAD, helper `level_tick.rs`, binding `dimension` | **`Hooks::level_tick_post(&self, host: HostSide<'_>, event: &mut LevelTickPostEvent)`** | the dimension comes from `event.level.dimension().id(host)`; the write is `event.level.set_block(host, pos, state, flags)` on `HostSide::Server`. The glue drains this level's removals out of the `Mutex` first and writes with no lock held, because a world write asks other mods' hooks |
| `[[module]] runtime` | `src/runtime.rs` (`pub mod runtime;`) | a private `mod` would warn `dead_code` on every `pub` item (trap 8) |
| `[[module]] state` (`support.rs`) + `static CORE: Mutex<Option<Core>>` | `Mod { core: Mutex<Core> }` | the macro boxes one `Default` instance per session and `Hooks: Any + Send + Sync`, so session state is a `Mutex` field, not a static |
| `game.native_acting_player()` | `host.players().acting_player()` | then `player.dimension(&*host)` (an `Identifier`, `Display`ed to `minecraft:overworld`) |
| `game.native_server_block_in_tag(block, "minecraft:logs")` | `host.block_in_tag(state.block(), "minecraft:logs")` (same for `#minecraft:leaves`) | the merged server tag; `Some(true)` is required — unknown/unavailable reads as "not a log" |
| `game.native_server_block(context, dimension, pos)` | `host.level(dimension)` → `LevelRef::block_state(host, pos)`; the name/properties come from `host.block_state_string(state)` | one world read + one metadata call; `None` (unloaded, out of bounds) is the engine's "forget this position" |
| `game.pack.assets.registry.state(state)` + `.properties` | `block_state_string` parsed by `snapshot()` | `distance`, `persistent`, `waterlogged`, absent reads as the engine's 0/false |
| `game.pack.assets.registry.default_state("minecraft:air" / "minecraft:water")` | `host.block_state_id("minecraft:air" / "minecraft:water")` | water is still used only for a waterlogged leaf, air otherwise |
| `game.native_set_block(dimension, pos, state, flags::UPDATE_ALL)` | `event.level.set_block(host, pos, state, BlockUpdateFlags::NEIGHBORS \| CLIENTS)` | `NEIGHBORS \| CLIENTS` **is** `UPDATE_ALL` (3) |

### Build and check (verbatim, this machine)

`build-slot.sh` still speaks the retired tool, so each step is a **bash -c in the port** under a
lease (`BUILD_LOCAL=1`, `CARGO_INCREMENTAL=0`, no `--target-dir`, no staging):

```sh
ports/tools/build-slot.sh run --job sdk-ad --port ports/accelerateddecay --step test \
    -- bash -c 'cd ports/accelerateddecay && CARGO_INCREMENTAL=0 cargo test --offline'
# → test result: ok. 18 passed; 0 failed   (15 runtime + 3 glue)

ports/tools/build-slot.sh run --job sdk-ad --port ports/accelerateddecay --step lint \
    -- bash -c 'cd ports/accelerateddecay && cargo fmt --check &&
        CARGO_INCREMENTAL=0 cargo clippy --all-targets --offline -- -D warnings'
# → FMT_EXIT:0 · CLIPPY_EXIT:0 (Finished `dev` profile, no warning)

ports/tools/build-slot.sh run --job sdk-ad --port ports/accelerateddecay --step build \
    -- bash -c 'cd ports/accelerateddecay && rm -f Cargo.lock && cargo horizon-mod build'
# → SDK 0b14f8a (build 0b14f8ac…) in ./.horizon/sdk · Built ./target/horizon-mod/accelerateddecay.hmod

ports/tools/build-slot.sh run --job sdk-ad --port ports/accelerateddecay --step check \
    -- bash -c 'cd ports/accelerateddecay && cargo horizon-mod check accelerateddecay.hmod &&
        cargo horizon-mod fits accelerateddecay.hmod --build nightly'
# → accelerateddecay 0.2.0 (native-mod, format native-1/0b14f8ac…/e59da909…, for 26.3)
#   30730 bytes, SHA-256 b3f2d724…16d3, unsigned    CHECK_EXIT:0
# → Accelerated Decay: / 0b14f8a  made for            FITS_EXIT:0
```

### Traps this migration cost

1. **A leftover old path refuses the package.** `mixins/` must go *before* the first build (the
   project root may hold only package paths). Moved to the evidence folder, not deleted outright.
2. **`build-slot.sh` does not `cd` into the port and speaks the retired tool.** `--port` is a label
   (and the cache-link target); wrap every command as `bash -c 'cd ports/<id> && …'`, and pass
   `BUILD_LOCAL=1` (the automatic forward looks for a synced copy that does not exist for a port
   created here).
3. **The SDK is fetched by the first `cargo horizon-mod` command, and `cargo test` needs it.** The
   path dependency `.horizon/sdk/api/crates/horizon-mod-api` does not exist before that, so run
   `cargo horizon-mod build` once *before* the first `cargo test` (it packs, but it also fetches).
4. **`Cargo.lock` is packed and changes the artefact.** `cargo test`/`clippy` write one; pack with
   `rm -f Cargo.lock` first, and keep `/Cargo.lock` in `.gitignore`. (A rebuild produced identical
   bytes once the lock was absent: sha256 `b3f2d724…` twice.)
5. **`cargo fmt --all --check` would report the fetched SDK** (`.horizon/sdk` is a path dependency).
   Use `cargo fmt --check`; never "fix" the SDK — and re-`cmp` `src/runtime.rs` after any `cargo fmt`,
   because the carried file must stay byte-identical.
6. **`side` is the installation side.** `side = "server"` would keep the mod off every client
   installation, i.e. off single player and a LAN host, where the behaviour is most used. `"both"`.
7. **`capabilities = ["registries"]` is not optional** even though this mod registers nothing: the
   manifest schema requires the shared value, and `check` reports `capabilities` as the package's,
   not a claim about content.
8. **`runtime.rs` as a module.** `pub mod runtime;` — a private module turns every `pub` item into a
   `dead_code` warning, and adding `#[allow(dead_code)]` to the file would break the byte-identical
   rule.
9. **`Hooks: Any + Send + Sync`.** Session state lives in the mod struct behind a `Mutex`
   (`expect("… lock poisoned")`); the macro boxes exactly one `Default` instance for the session.
10. **`ServerTickPhase` is `#[non_exhaustive]` and has two phases.** Match
    `ServerTickStart { world_running: true }`; the end phase and a frozen step must do nothing.
11. **The lifecycle context changed shape.** `LifecycleContext { authority, epoch: WorldEpoch,
    tick: TickId }` with public `get()`s; there is no `NativeLifecycleContext`, and the old
    `Cell<u64>` epoch comparison is now a plain `==` on `WorldEpoch`.
12. **Host *writes* are handle methods.** `set_block` is `LevelRef::set_block(host, …)` returning
    `Result<bool, LevelWriteError>` (not a `bool`); host-wide reads (`block_state_id`,
    `block_state_string`, `block_in_tag`, `block_key`) are supertrait methods on `&dyn Host` /
    `&dyn ServerHost`, so passing `&*host` works — `mod_api::prelude::*` is not needed and would fail
    the lint gate as an unused import.
13. **`block_state` alone does not name the block.** `BlockState` is `(BlockKey, ordinal)`; the name
    and its properties come from `host.block_state_string(state)` (canonical `/setblock` text), or
    per property from `LevelRef::block_property` (one world read each). One text read is cheaper and
    is what the glue parses.
14. **`player_destroyed_block` fires *after* the removal**, where the retired `destroy_block` HEAD
    injection fired before it. Harmless here (the engine reads neighbours), but it matters if a
    later slice wants the state still in place — that is `break_block` (cancellable) instead.
15. **No `horizon-launcher` and no `0b14f8a` game build on this machine**, so the in-game e2e could
    not be re-run: `tools/e2e.sh` is kept unchanged and needs
    `GAME=<launcher-built horizon-client>` (the launcher installs the `.hmod` into its instance; the
    script no longer passes `--dev-mod` because the SDK layout has no content half). The 0.1.0
    transcript stands as the behaviour evidence; the compile, the rules and the packaged mapping are
    the evidence of this slice.
16. **`uses.json` is a source-text scan**, so it also names SDK items the *carried* runtime mentions
    in passing (`hook:blocks`, `Block::new`, `RandomTicks` …). It is not a behaviour claim; the
    hooks it must name are `hook:player_destroyed_block`, `hook:server_tick`, `hook:level_tick_post`
    and `method:Hooks::…` for all three — and it does.

## Migration verification (SDK `0b14f8a`)

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-port

| Check | Command | Result |
|---|---|---|
| Runtime carried | `cmp src/runtime.rs <retired>/mixins/accelerateddecay/runtime.rs` | clean; sha256 `6f78cfec40a2ab6bee8a76067bf6582208c4b771ae7af3b6db08050538729644` (`evidence/accelerateddecay/sdk-0b14f8a/runtime-carry.log`) |
| Pure tests before glue | `cargo test --offline` (no `impl Hooks` yet) | **15 passed**, 0 failed (`…/sdk-0b14f8a/runtime-tests-pre-glue.log`) |
| Tests with glue | `cargo test --offline` | **18 passed** (15 runtime + 3 glue), 0 failed (`…/sdk-0b14f8a/unit.log`) |
| Lints | `cargo clippy --all-targets -- -D warnings` | exit 0, 0 warnings (`…/sdk-0b14f8a/lint.log`) |
| Formatting | `cargo fmt --check` | clean (`…/sdk-0b14f8a/lint.log`) |
| Package | `cargo horizon-mod build` | `accelerateddecay.hmod`, **30,730 B**, sha256 `b3f2d724bfe9a7373e28f3902fa6c74830369a174cc49c75cb61bfca061516d3`, 8 entries (`…/sdk-0b14f8a/build.log`, `package-entries.log`, `sha256.txt`) |
| Rebuild | `rm -f Cargo.lock && cargo horizon-mod build` | identical bytes (`REBUILD_IDENTICAL`) |
| Packed runtime | `unzip -p accelerateddecay.hmod src/runtime.rs \| sha256sum` | `6f78cfec…9644` = the retired file (`runtime-carry.log`) |
| Registry check | `cargo horizon-mod check accelerateddecay.hmod` | `accelerateddecay 0.2.0 (native-mod, format native-1/0b14f8ac…/e59da909…, for 26.3)`, **EXIT 0** (`…/sdk-0b14f8a/check.log`, `check-json.log`) |
| Fits the pinned build | `cargo horizon-mod fits accelerateddecay.hmod --build nightly` | `0b14f8a  made for`, **EXIT 0** (`…/sdk-0b14f8a/check.log`) |
| What it uses | `cargo horizon-mod check accelerateddecay.hmod --uses` | the three hook entries + `method:Hooks::…` (`…/sdk-0b14f8a/uses.log`), EXIT 0 |
| Final gate (one lease) | `cargo fmt --check` · `cargo test` · `cargo clippy --all-targets -- -D warnings` · `check` · `fits --build nightly` | `FMT_EXIT:0`, **18 passed**, `CLIPPY_EXIT:0`, `CHECK_EXIT:0`, `FITS_EXIT:0` (`…/sdk-0b14f8a/final-gate.log`) |
| Symbols line | `python3 ports/tools/check-skills.py --notes ports/accelerateddecay` | `Skills line present`, SKILLS GATE: PASS |

### Not re-run in this migration

- **The in-game e2e** (felled column, ready leaves removed, control leaf intact, waterlogged leaf
  becomes water, `SELFTEST=1` negative run) — no launcher and no `0b14f8a` game build here (trap 15).
  The 0.1.0 transcript above stands as the behaviour evidence: what changed is the *transport* of the
  same decisions (typed hooks instead of injections, `LevelRef` calls instead of `Game` natives), and
  the rules are byte-identical and tested.
- **The staged ladder** (`tools/horizon.py stage/check/test/build`) — those tools are deleted with
  the retired format.

## Gaps after the migration

1. **No in-game run at `0b14f8a`** (no launcher, no game build). This slice's honest gap: the
   behaviour claims here are the mapping, the type-checked glue and the carried rules. Next slice:
   `horizon-launcher native-build . --instance <i> --trust-native-code`, then `GAME=<built>
   tools/e2e.sh` and record the transcript, including the `SELFTEST=1` negative run.
2. **The loot drop is still missing — but the API now exists.** `LevelRef::destroy_block(host, pos,
   drop, tool, collect)` (and `block_drops`) are published at `0b14f8a`: a leaf could be removed with
   `Level.destroyBlock` semantics (loot, block-break level event, `BLOCK_DESTROY`) instead of
   `set_block`. That is a **behaviour change**, so it is a re-slice with its own e2e (saplings/sticks
   on the ground, one level event per tree), not part of this transport migration. It would also
   retire most of "Known gaps" above.
3. **Player-break-only trigger.** `player_destroyed_block` hears a player's break; logs removed by
   explosions, fire or machines do not open a scan (unchanged from 0.1.0).
4. **`acting_player()` assumption.** The dimension of a break comes from
   `host.players().acting_player()`. Its contract names the player-action hooks (`break_block`,
   `right_click_block`, `run_mod_command`) and the break path is the same call chain, but this is the
   first port to use `player_destroyed_block`: the first in-game run must prove the dimension is
   found (a break that does nothing is the symptom). If it turns out unset there, the fallback is
   `break_block` (cancellable, pre-removal) with the same tag test.
5. **The safety valves stay.** `SEARCH_RADIUS` 24, `PASS_READS` 256, `PASS_REMOVALS` 24,
   `RETRY_TICKS` 4 / `MAX_ATTEMPTS` 12, `MAX_MERGES` 32, `MAX_AGE` 400 ticks are deliberate
   deviations from upstream's single unbounded pass (documented above).

## Changelog for the resubmission

> **Supersedes #789**, closed because Horizon retired `.hnmod` in the mod-API merge (#17992).
> Changes: one flat SDK package with `api = "0.2"` and `[native]` pinned to
> `0b14f8acfd97fa2c750e42795249dcc981178ca4` / mixins `e59da909…`; the three injected helpers are
> now `impl mod_api::Hooks` methods against typed hosts and events (`player_destroyed_block` opens
> the felled-tree scan, `server_tick` steps the engine, `level_tick_post` writes the removals);
> reads go through `LevelRef::block_state`/`block_state_string` and the merged block tags, writes
> through `LevelRef::set_block` with `UPDATE_ALL`; the licence travels inside the package. The
> decay rules (`src/runtime.rs`) and all 15 of their tests are **unchanged, byte for byte**.
> Version **0.2.0**.

Evidence: [`ports/_shared/evidence/accelerateddecay/`](../../_shared/evidence/accelerateddecay/)
(`sdk-0b14f8a/`: `runtime-tests-pre-glue.log`, `unit.log`, `lint.log`, `build.log`, `check.log`,
`check-json.log`, `uses.log`, `package-entries.log`, `sha256.txt`, `runtime-carry.log`;
`retired-hnmod-0.1.0/`: the whole 0.1.0 tree, the `.hnmod` and the old-format `AGENTS.md`).

## Slice 2026-12-15 — recut to `7ec3f5b` (0.2.2) + leaf loot drops (GH-first)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "1. **No in-game run at `0b14f8a`** (no launcher, no game
  build). This slice's honest gap: the behaviour claims here are the mapping, the type-checked glue
  and the carried rules. Next slice: `horizon-launcher native-build . --instance <i>
  --trust-native-code`, then `GAME=<built> tools/e2e.sh` and record the transcript, including the
  `SELFTEST=1` negative run. 2. **The loot drop is still missing — but the API now exists.**
  `LevelRef::destroy_block(host, pos, drop, tool, collect)` (and `block_drops`) are published at
  `0b14f8a`: a leaf could be removed with `Level.destroyBlock` semantics (loot, block-break level
  event, `BLOCK_DESTROY`) instead of `set_block`." Re-gated at `7ec3f5b`: `LevelRef::destroy_block`
  is present (`sdk/7ec3f5b/.../mod_api_generated_host.rs:2523`, `drop`/`tool`/`collect`;
  `horizon-mod-vocab/src/host/levels.rs:1176-1188`; semantics `horizon-world/src/level/update.rs:526`
  — particles 2001, `drop_resources`, fluid legacy block, `minecraft:block_destroy`). Expressible.
- **Licence:** `licence-gate.py` → `accelerateddecay: GPL-3.0-only status=ported -> dispatchable`,
  `LICENCE_EXIT:0` (rank 1 copyleft; jar declares GPL3).
- **Dispatch:** `dispatch-gate.py` → `accelerateddecay: registry -> OURS on main (status=ported):
  publish an Update, never an Add`, `DISPATCH_EXIT:0`. `precheck-mod.py` exit 3 =
  already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's
  port is merged; work only continuation slices").
- **Manifest before:** `version = "0.2.1"`, `horizon = "0b14f8acfd97fa2c750e42795249dcc981178ca4"`
  (retired pin), delivered `accelerateddecay.hmod` **31,764 B**, sha256
  `bc8e6e471617efa07ae4936155ac97edc42b583bbfbac6e6170471516952fbaf` → **recut required**.
- **Merge state:** upstream `main` entry `mods/accelerateddecay.toml` head = `0.2.1` /
  `bc8e6e47…` (matches delivered bytes), `owners = ["AdLf0208"]`, `kind = "native-mod"`;
  `gh pr list --search accelerateddecay` shows no open version PR (only merged #1994 names audit,
  #1809 icons). Next patch `0.2.2` verified unused against main.
- **Author repo:** `AdLf0208/accelerated_decay` exists (`gh repo view` ok, default branch `main`) →
  Tier G hosted applies; nothing created.
- **Resume-check:** evidence held only the retired-pin runs (`sdk-0b14f8a/`, `accelerateddecay-e2e/`);
  no hosted run at `7ec3f5b` existed. Nothing to adopt; baseline re-measured in the red run below:
  **19 passed** (15 original runtime + the 0.2.1 `confirm_removal` test + 3 glue).
- **Route:** `ROUTE_DECISION backend=github kind=full` (`GH_CORE_PCT=87`→85,
  `ROUTE_RATIONALE=full: GH primary …`).

### Recut

`ports/tools/repin-port.sh accelerateddecay --bump patch --apply` → exit 0:
`version 0.2.1 → 0.2.2`, `horizon 0b14f8ac… → 7ec3f5b46c2cd06bff377e8080bffef3e7edff19`, mixins
unchanged `e59da909…`, SDK store re-staged. `Cargo.toml` version synced to `0.2.2` (not identity,
kept consistent). No pin-breakage: the recut bytes compiled unchanged at the new pin (unit 19/19,
ladder green in the red run).

### Per-part verdicts

| Gap row | Verdict |
|---|---|
| 1. No in-game run at the pinned SDK | **Done** — hosted run `49666024043` (below) is a full in-game run of the `7ec3f5b` package: felled column + 6 ready leaves removed, control leaf kept, waterlogged leaf → `minecraft:water`, waterlogged control kept, all in the same run as the new loot leg. |
| 2. Loot drop via `destroy_block` | **Done** — glue only (`src/lib.rs`, `level_tick_post`): `set_block(air/water)` replaced by `LevelRef::destroy_block(host, pos, true, None, false)` after the unchanged `runtime::confirm_removal` re-check. `src/runtime.rs` untouched. Empty tool matches upstream `Block.dropResources(state, level, pos, blockEntity, null, player, empty)` (`FINDINGS.md:55`). |
| 3. Player-break-only trigger | `blocked(there is no log-removal-by-other-causes trigger wired)` — unchanged this slice (see Next slice: `block_changed_by` is the candidate surface). |
| 4. `acting_player()` dimension assumption | **Proven by the green run** — every phase's scan opened from a player break in the Overworld and removed leaves in that dimension; a silent no-op would have failed the box assertions. |
| 5. Safety valves | Unchanged, still deliberate deviations (radius/read/removal budgets, retries, caps, age). |

**New deviations recorded for the loot route:** `destroy_block` plays the `2001` block-break event
**per leaf** (upstream plays it once per tree); `BLOCK_DESTROY` fires sourceless (the level path has
no breaker entity — upstream passes the player); the loot roll gets no `THIS_ENTITY` (the level
`destroy_block` takes a tool, not an entity — vanilla leaf tables do not read `this_entity`, and the
empty tool matches upstream). The `block_drops` hook still fires inside `destroy_block`, so other
mods' drop edits apply.

### TDD (hosted red → green)

- **Red:** run `49664333197` = recut bytes + the new e2e loot phase, old `set_block` glue.
  Ladder green (`test result: ok. 19 passed`, fmt/clippy `EXIT:0`), headline + waterlogged legs
  green in-game (`waterlogged leaf position after the scan: {"block":"minecraft:water",…}`), then
  exactly the new assertion failed: `loot item entities (oak_sapling/stick/apple) near the slab: 0`
  → `FAIL: no leaf loot dropped from the felled slab (observed 0 oak_sapling/stick/apple item
  entities; the removal drops nothing)`, `EXIT:1`.
- **Green:** run `49666024043` (conclusion `success`; jobs `ladder (fmt/test/clippy) success`,
  `e2e (install/prepare/native-build + tools/e2e.sh) success`):
  `PASS: no leaf and no log left in the box; the control leaf is still oak_leaves; the waterlogged
  leaf became water; the unfelled waterlogged control stayed a leaf; the felled slab dropped 7 loot
  item entities` + `EXIT:0`. Inverted leg: `FAIL: SELFTEST run: the flipped assertion (removed leaf
  still present) failed the run, as required` + `EXIT:1` (its slab dropped 6).

### Coverage

| Jar family | State |
|---|---|
| Ready-leaf flood removal after a felled log (26-neighbour, 20-tick delay in the pure engine) | tested — e2e phase 1 box + unit tests (19/19) |
| Waterlogged leaf → fluid legacy block | tested — e2e phase 2 (`minecraft:water[level=0]`, control stays leaf) |
| Leaf loot on removal (upstream `dropResources`, empty tool) | tested — e2e phase 3: 112-leaf slab felled, 7 `oak_sapling/stick/apple` item entities observed (red run observed 0) |
| Control leaves away from any felled tree | tested — dry + waterlogged controls in phases 1–2 |
| Blocks/items/recipes/multi-blocks/machines/config | none in the jar (upstream ships no content) — nothing to carry |
| Non-player log removal opening a scan | `blocked(no log-removal hook wired for other causes)` — candidate `block_changed_by` (see Next slice) |
| Cancelable per-leaf break event; dead-breaker cancel | not ported — `destroy_block` is the level path (no `BreakBlockEvent`); breaker liveness not carried |

### Package (duty ×2, bumped)

`cargo horizon-mod build` twice (bare, `rm -f Cargo.lock` before each) → byte-identical
(`REBUILD_IDENTICAL`), deployed to the port root: **0.2.2, 31,765 B, sha256
`00afb473e9835a5567851a2d11b90eb7c0c785b6e814a052d30028daaae7ffce`**, version-inside verified
(`unzip -p … horizon-mod.toml` → `version = "0.2.2"`, `[native] horizon = 7ec3f5b…`).
`cargo horizon-mod check` → `accelerateddecay 0.2.2 (native-mod, format
native-1/7ec3f5b…/e59da909…, for 26.3)` `CHECK_EXIT:0`. (`fits --build nightly` locally answers
`nightly-2026-12-13-7ec3f5b has no SDK in Horizon's releases list`, exit 2 — environment fact, the
hosted native-build is the fits proof at this pin.)

### Screenshots

None, honestly: the harness launches `--headless` and takes no `ctl screenshot` call, so no frames
were exported and no visual claim is made. The evidence is the parsed `ctl` transcript above.

### Cleanup (this slice's artefacts)

Deleted: `ports/accelerateddecay/target` (32K, package-build scratch), `/tmp/opencode/accd-build1.hmod`
(32K, first-build copy). Created none: no `~/.cache/horizon-e2e/*/accelerateddecay` (hosted-only
runs), no scratch worlds in the port tree, no `Cargo.lock` left. Delivered
`accelerateddecay.hmod`, evidence logs and other ports' caches untouched.

## Slice 2026-12-16 — non-player log removal opens the scan (0.2.3, GH-first)

Skills: superpowers/using-superpowers,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** non-player log removal opening a scan
  (Gap 3 above) via the `block_changed_by` hook … **Exact gap line:** notes "Only player-caused log
  removal is seen (`destroy_block`). Logs removed by explosions, fire or machines do not open a
  merge.""
- **Pin surface (re-measured at `7ec3f5b`):** `block_changed_by` is a stamped server listen hook
  (`sdk/7ec3f5b/crates/horizon-mod-vocab/src/hooks/block_changed_by.rs`; generated
  `fn block_changed_by(&self, level: &dyn LevelHost, event: &mut BlockChangedByEvent<'_>)` at
  `mod_api_generated.rs:5452`, the event at `:15960` with `dimension/pos/old/new/cause/old_block_entity`);
  `LevelHost::block_in_tag` at `world/types.rs:1626`; `BlockChangeCause` =
  `Player{uuid}|Entity|Explosion|Fire|Fluid|Piston|Natural|Command|Mod{id}|Unknown`;
  `event.dimension.key().id()` names the level. **Expressible** — no blocked symbol.
- **Licence:** `licence-gate.py` → `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`,
  `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py` → `accelerateddecay: licence -> GPL-3.0-only: ok` /
  `registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`;
  `precheck-mod.py` exit **3** = already-ported continuation (verbatim: "already in the
  horizon-mods registry - this campaign's port is merged; work only continuation slices").
- **Manifest before:** `version = "0.2.2"`, `[native] horizon = 7ec3f5b…` — already at the pin,
  **no recut**; delivered `accelerateddecay.hmod` 31,765 B, sha256 `00afb473…ffce`.
- **Merge state:** upstream main `mods/accelerateddecay.toml` head = `0.2.2` (ours,
  `owners = ["AdLf0208"]`), no open PR; next patch `0.2.3` verified unused.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) → Tier G hosted applies;
  the test branch carries `.circleci/config.yml` (prepare auto writes it from
  `template-circle.yml`), `CONTENT.md` and `RECEIPT.md` (main receives them through the publish
  route).
- **Resume-check:** no in-flight work; last port activity 2026-12-16 00:55 (the recorded `0.2.2`
  runs only). Nothing to adopt.
- **Route:** `gh-slice.sh route accelerateddecay --kind full --dry-run` →
  `ROUTE_BACKEND=circle`, `ROUTE_RATIONALE=full: spend-Circle-first remaining 22051 > 25% of 30000
  (GH core 81%)`; the dispatch printed `ROUTE_DECISION backend=circle kind=full` and Circle
  workflow `c6ac3bbf-6446-47c7-ae59-935ac8eacd7b` (pipeline 4) ran the full pipeline.

### TDD (hosted red → green)

- **Red (GH, run `49830258136`, branch `353fc95` = the `0.2.2` code + the new e2e phase):** ladder
  green (`running 19 tests` / `19 passed`), every earlier e2e phase green, then exactly the new
  assertion failed: the console-felled column's five leaves stayed
  (`{"blocks":[[111,150,0,"minecraft:oak_leaves…"] …],"counts":{"minecraft:oak_leaves":5}}`) →
  `FAIL: a leaf is left around the console-felled column (a non-player log removal did not open a
  scan)`, `EXIT:1`.
- **Green (Circle, workflow `c6ac3bbf-6446-47c7-ae59-935ac8eacd7b`, branch `1d29233`,
  conclusion `success`, jobs ladder 121 s / e2e 230 s; GH twin push-run `49832381802` also
  `success` on the same sha):** `running 23 tests` / `test result: ok. 23 passed; 0 failed`
  (19 baseline + 3 runtime + 1 glue), clippy `EXIT:0`, fmt `EXIT:0`, native-build
  `native-7ec3f5b-b4997ed833ae built and selected for its instance.` `EXIT:0`,
  `PASS: no leaf and no log left in the box; the control leaf is still oak_leaves; the waterlogged
  leaf became water; the unfelled waterlogged control stayed a leaf; the felled slab dropped 8
  loot item entities; the console-felled column also decayed` + `EXIT:0`, and the inverted leg
  `FAIL: SELFTEST run: the flipped assertion (console-felled leaf still present) failed the run,
  as required` + `EXIT:1`.

### How it works here

- **`src/runtime.rs`** — `Breaker` (`Player` / `Other`) and
  `opens_scan(old_is_log, new_is_log, breaker)`: a log became a non-log for a non-player cause.
  Three unit tests (a non-player removal opens; a player break opens no second scan; a log→log or
  non-log change opens nothing).
- **`src/lib.rs`** — `breaker(&BlockChangeCause)` maps `Player{..}` to `Breaker::Player` and every
  other cause (entity, explosion, fire, fluid, piston, natural, command, mod, unknown) to `Other`
  (unit-tested); `Hooks::block_changed_by` reads both states' `#minecraft:logs` membership through
  `LevelHost::block_in_tag` and on a hit calls the same
  `Engine::on_log_removed(dimension, pos, tick)` the player hook calls (dimension
  `event.dimension.key().id()`, position `[pos.x, pos.y, pos.z]`, the tracked server tick).
- **`tools/e2e.sh`** — a fourth phase on a stone arena at y=149: a console-felled log column with
  five connected ready leaves and one control leaf; the leaves are asserted planted, the column is
  removed with three `setblock … air` (cause Command), and after 60 ticks the box must hold no
  leaf while the control stays `oak_leaves`. The SELFTEST block flips this phase's assertion
  first.

### Deviations, stated

- The trigger is any non-player cause that removed a log (explosion, fire, fluid, piston, a mod's
  machine, command, natural), not only the command the in-game leg uses: the cause mapping is
  unit-tested, the command leg proves the hook end to end.
- A player's own break is skipped on purpose: `player_destroyed_block` already opens that merge,
  and a second anchor would reset its one-second delay.
- No screenshots: the harness launches headless and calls no `ctl screenshot`; the evidence is the
  parsed `ctl` transcript.

### Coverage

| Jar family | State |
|---|---|
| Ready-leaf flood removal after a felled log (player break) | tested — e2e phase 1 + unit tests |
| Waterlogged leaf → fluid legacy block | tested — e2e phase 2 |
| Leaf loot on removal | tested — e2e phase 3 |
| Log removal by a non-player cause opening the scan | tested — e2e phase 4 (console `setblock`, cause Command) + `opens_scan`/`breaker` unit tests |
| Control leaves away from any felled tree | tested — phases 1–4 |
| Blocks/items/recipes/multiblocks/machines/config | none in the jar — nothing to carry |
| Cancelable per-leaf break event; dead-breaker cancel | not ported — `destroy_block` is the level path (no `BreakBlockEvent`); breaker liveness not carried |

### Package (duty ×2, bumped)

`cargo horizon-mod build` twice (bare tool on PATH, `rm -f Cargo.lock` before each) →
`REBUILD_IDENTICAL`, deployed to the port root: **0.2.3, 33,678 B, sha256
`c58a9a2cab68d23492049a94718e399e2478042c9657c2507e6412c24e2ba68b`**, 8 entries, version-inside
verified (`version = "0.2.3"`, `[native] horizon = 7ec3f5b…`). `cargo horizon-mod check` →
`accelerateddecay 0.2.3 (native-mod, format native-1/7ec3f5b46c…/e59da909…, for 26.3)`,
`CHECK_EXIT:0`; `cargo horizon-mod fits accelerateddecay.hmod --build 7ec3f5b46c…` →
`7ec3f5b  made for`, `FITS_EXIT:0`.

### Cleanup (this slice's artefacts)

Deleted: `/tmp/opencode/accdecay-build1.hmod` (33,678 B, the first-build copy) and
`ports/accelerateddecay/target` (36 K after the package duty; no hosted run uses it). No
`Cargo.lock` left, no `~/.cache/horizon-e2e/<pin>/accelerateddecay` export cache created (hosted
runs), no scratch world in the port tree. Delivered `accelerateddecay.hmod`, evidence logs and
other ports' caches untouched.


## Slice 2026-12-16 (second) — the Explosion cause of the non-player trigger (0.2.3, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** the explosion cause of the non-player trigger (the row above proves Command in game; `BlockChangeCause::Explosion` is the other common way a tree falls). **Exact gap line:** the coverage row "Log removal by a non-player cause opening the scan | tested — e2e phase 4 (console `setblock`, cause Command)" names one cause only. **Tier fit:** `logic` — the same listen hook, no new surface. **In-game assertion:** on a stone arena, place a log column with five connected ready leaves and a control leaf outside the blast radius, prime a TNT beside it (`summon tnt` with a short fuse, or a flint-and-steel use), then `ctl blocks` after `ctl wait 100`: all five leaves gone, the control still `minecraft:oak_leaves[distance=7,…]`, and a `SELFTEST=1` inversion flipping the box assertion to `EXIT:1`."
- **Pin surface (re-measured at `7ec3f5b`):** `BlockChangeCause::Explosion` is a variant of the stamped cause enum (`sdk/7ec3f5b/crates/horizon-mod-vocab/src/world/block_change_cause.rs`); the pin's own `native_block_changed_by_tests.rs` proves an explosion reports `Explosion`; the port's `breaker()` maps every non-player cause to `Breaker::Other` (unit test `a_player_cause_is_the_player_breaker_and_everything_else_is_other`). **Expressible** — no blocked symbol; the rule shipped in 0.2.3, so this slice is **evidence-only** (no product change).
- **Licence:** `licence-gate.py` → `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py` → `accelerateddecay: licence -> GPL-3.0-only: ok` / `registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices").
- **Manifest before:** `version = "0.2.3"`, `[native] horizon = 7ec3f5b…` — already at the pin, **no recut**; delivered `accelerateddecay.hmod` 33,678 B, sha256 `c58a9a2c…a68b`.
- **Merge state:** upstream main `mods/accelerateddecay.toml` head = `0.2.3` (ours, `owners = ["AdLf0208"]`), **no open PR** (merged #2615 and older); next patch `0.2.4` unused — an evidence-only slice keeps 0.2.3.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) → Tier G hosted applies.
- **Resume-check:** no in-flight work; last port activity 2026-12-16 17:38 (the recorded 0.2.3 runs). Baseline 23 tests (19 runtime + 4 glue).
- **Route:** `gh-slice.sh route accelerateddecay --kind full --dry-run` → `ROUTE_BACKEND=github`,
  `ROUTE_RATIONALE=github primary (pipeline order: 1 GitHub Actions, 2 Cloudflare Builds, 3 CircleCI; GH core 91%)`;
  the dispatch printed `ROUTE_DECISION backend=github kind=full`.

### Blast geometry measured before the harness

The pin's own ray cast (`horizon-client/src/game/entities/explosion.rs:879-945`: 1,352 rays from the
16³ shell, 0.3 steps, per-step `(resistance + 0.3) * 0.3`, TNT power 4) was simulated in Python over
the planned arena for 1,500 random trials: the 3-log column two blocks from the TNT is destroyed
**100 %**, and **0/5** sealed-chamber leaves are. The chamber is stone-sealed — the scan only needs
26-neighbour adjacency, so it can be closed in, and every blast ray then spends stone (resistance 6)
before it could reach a leaf. A sixth ready leaf sealed in the chamber but connected to nothing is
the in-box control.

### TDD (hosted red → green)

- **Red (run `49890888989`, branch `e3e5be1` = the new phase + a temporary mutation in `src/lib.rs`
  returning early on `BlockChangeCause::Explosion`):** ladder green (`running 23 tests`,
  `test result: ok. 23 passed; 0 failed`, fmt/clippy `EXIT:0`), the TNT primed
  (`the TNT block after the redstone prime (must be gone): {"block":"minecraft:air",…}`), the log
  column destroyed (`log column centre after the blast: {"block":"minecraft:air",…}`), both controls
  intact — and exactly the new assertion failed:
  `FAIL: 5 leaf/leaves are left around the explosion-felled column (an explosion did not open a scan)`,
  `EXIT:1`. The mutation was reverted; `src/lib.rs` sha256
  `7b3eaabbcdae97fa4ef9bda53a2af073da62edded92ea6b9905226db75d165e3` equals the copy inside the
  delivered package and the mutation line no longer greps.
- **Green (run `49899678276`, branch `d897d21`, conclusion `success`):** ladder `running 23 tests` /
  `test result: ok. 23 passed; 0 failed`, fmt `EXIT:0`, clippy `EXIT:0`; native-build
  `native-7ec3f5b-b4997ed833ae built and selected for its instance.` `EXIT:0`; e2e
  `PASS: no leaf and no log left in the box; the control leaf is still oak_leaves; the waterlogged
  leaf became water; the unfelled waterlogged control stayed a leaf; the felled slab dropped 6 loot
  item entities; the console-felled column also decayed; the TNT-felled column also decayed` +
  `EXIT:0`; all five chain leaves read `minecraft:air` after the blast while
  `in-box control leaf (sealed, unconnected) after the scan` stays `minecraft:oak_leaves[distance=7,…]`;
  inverted leg `FAIL: SELFTEST run: the flipped assertion (explosion-felled leaf still present)
  failed the run, as required` + `EXIT:1`.

### How it works here

`tools/e2e.sh` phase 5 only (no `src/` change): a y=149 stone arena at x=140..165; the stone box
`fill 152 150 -1 156 154 3`; the 3-log column `152 150..152 0`; five connected ready leaves
`153 152 0`, `154 152 0`, `154 153 0`, `153 153 0`, `154 153 1`; the in-box control `155 150 2`;
the outside control `144 150 -6`; TNT planted at `150 150 0` and primed by
`setblock 149 150 0 minecraft:redstone_block` (the level's own TNT prime path, no player); planted
state read back first; after `wait 160` every chain leaf must read not-oak_leaves, the log centre
must be gone, both controls must stay leaves. The SELFTEST block flips the explosion assertion
**first** (it asserts the removed `153,152,0` leaf is still `oak_leaves`), so the run must exit 1.

### Deviations, stated

- TNT is primed by an adjacent redstone block rather than flint and steel: deterministic,
  player-free, the same `PrimedTnt` power-4 explosion.
- The leaves are sealed in stone: legitimate because the scan is a pure 26-neighbour read, and it is
  what makes the removal attributable (the simulation above + the in-box control differential in
  game).
- **Evidence-only:** no product code changed, no version bump, nothing published.

### Coverage

| Jar family | State |
|---|---|
| Log removal by a non-player cause opening the scan — Explosion | tested — e2e phase 5 (TNT prime, sealed chamber, in-box control) + the `breaker` unit test |
| (all earlier rows) | unchanged, see the table above |

### Package (unchanged version)

The delivered package is unchanged: **0.2.3, 33,678 B, sha256
`c58a9a2cab68d23492049a94718e399e2478042c9657c2507e6412c24e2ba68b`** (the registry's record);
`cargo horizon-mod check` → `accelerateddecay 0.2.3 (native-mod, format
native-1/7ec3f5b46c…/e59da909…, for 26.3)`, `CHECK_EXIT:0`; `fits --build 7ec3f5b…` →
`7ec3f5b  made for`, `FITS_EXIT:0`. Package duty ×2 (bare `cargo horizon-mod build`,
`rm -f Cargo.lock` before each): both builds identical to each other
(`6aff388450fc323e7c22ffec1279fcabf46f2f47ffd564ae697cdd95c218f595`, 33,787 B) but **109 B larger
than the delivered archive** — the sole differing entry is `README.md` (tree 3,440 B, written two
minutes after the 0.2.3 build by the previous slice's docs pass; packed 3,229 B). The published
0.2.3 bytes are immutable and left in place; a README-only version is not publishable, so the next
behaviour version rebuilds from the final tree.

### Gates on the final state

- `check-slice.py accelerateddecay --strict` → `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` → `logs=9 ok=9 missing-exit=0 bad-exit=0`, exit 0
  (new logs: `e2e-0.2.3-explosion-gh.log`, `e2e-selftest-0.2.3-explosion-gh.log`,
  `e2e-red-0.2.3-explosion-gh.log`).
- `check-skills.py --notes ports/accelerateddecay --strict` → `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision <report-or-notes>` → ok; `check-skills.py --ci <report-or-notes>` → ok.
- `verify-sdk-package.py accelerateddecay` → **12 of 13 checks ok**; the one FAIL is
  `package matches the tree  differs: README.md` (the drift above). Everything else is green,
  including runtime byte-identity, 23 tests, 0 clippy warnings, `check`, `fits` and the skills gate.

Visual: headless (tools/e2e.sh launches --headless and calls no ctl screenshot), no frames, no visual claim

CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Deleted: `ports/accelerateddecay/target` (package-duty scratch) and `/tmp/opencode/accd-build1.hmod`,
`/tmp/opencode/accd-build2.hmod`. No `~/.cache/horizon-e2e` export cache was created (hosted runs), no
scratch world in the port tree, no `Cargo.lock` left. Delivered `.hmod`, evidence logs and other
ports' caches untouched.

## Next slice

**Family:** the Piston cause of the non-player trigger (a piston moving a log is the next way a log vanishes without a player and is deterministic in game), or, once a new pin lands, the two pin-gated rows. **Exact gap line:** the coverage table now proves Command, Explosion and Fire; `BlockChangeCause::{Fluid, Piston, Entity, Mod, Natural, Unknown}` map to `Breaker::Other` by the same unit-tested function but have no in-game leg. **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** on the stone arena, a log beside a piston with a ready waterlogged leaf chain in a sealed chamber: power the piston so the log is moved, then after the wait all chain leaves are gone while the in-box and outside controls stay `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`.

The two pin-gated deviations are re-checked at the next pin, not dispatched: "Cancelable per-leaf break event; dead-breaker cancel | not ported" and the per-leaf `2001` level event (upstream plays it once per tree) need a stamped break-event/level-event helper that `7ec3f5b` does not expose.

## Slice 2026-12-17 - the Fire cause of the non-player trigger (0.2.3, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (previous notes tail, verbatim, Fire half):** "**Family:** the Fire cause of the
  non-player trigger (a burning tree is the other way a log vanishes without a player) … **Exact gap
  line:** the coverage table now proves Command and Explosion; `BlockChangeCause::{Fire, Fluid,
  Piston, Entity, Mod, Natural, Unknown}` map to `Breaker::Other` by the same unit-tested function but
  have no in-game leg. **Tier fit:** `logic` - the same listen hook, no new surface. **In-game
  assertion:** on the stone arena, a log column with five connected ready leaves in a sealed chamber,
  set the column alight with a flint-and-steel `interact` (cause Fire), `ctl block` the column to
  confirm it burned, then after `ctl wait 160` all five leaves are gone while the in-box and outside
  controls stay `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to
  `EXIT:1`."
- **Pin surface (re-measured at `7ec3f5b`):** `BlockChangeCause::Fire` is a stamped variant
  (`sdk/7ec3f5b/crates/horizon-mod-vocab/src/world/block_change_cause.rs:31-32`, "Fire burning a block
  or spreading, and lava setting fire"); the scheduled fire tick runs inside a `ChangeCause::Fire`
  scope (`horizon-world/src/level/tick.rs:310-342`: `tick_cause` maps `Class::BaseFire` to
  `ChangeCause::Fire`), and fire burns its neighbours from that **scheduled** tick
  (`fire_check_burn_out`, `tick.rs:873-902`), not from a random tick - `random_tick_speed 0` does not
  stop it (measured in both red runs: the log burned). **Expressible** - no blocked symbol; the port
  already maps every non-player cause to `Breaker::Other` (unit test
  `a_player_cause_is_the_player_breaker_and_everything_else_is_other`), so this slice is
  **evidence-only** (no product change).
- **Licence:** `licence-gate.py` → `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`,
  `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py` → `accelerateddecay: licence -> GPL-3.0-only: ok` /
  `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`,
  `DISPATCH_EXIT:0`; `precheck-mod.py` exit **3** = already-ported continuation (verbatim:
  "already in the horizon-mods registry - this campaign's port is merged; work only continuation
  slices of ports/accelerateddecay").
- **Manifest before:** `version = "0.2.3"`, `[native] horizon = 7ec3f5b…` - already at the pin,
  **no recut**; delivered `accelerateddecay.hmod` 33,678 B, sha256 `c58a9a2c…a68b`.
- **Merge state:** upstream main `mods/accelerateddecay.toml` head = `0.2.3` (ours,
  `owners = ["AdLf0208"]`, `kind = "native-mod"`), **no open PR** (`gh pr list --search
  accelerateddecay --state all`: merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809); next patch
  `0.2.4` unused - an evidence-only slice keeps 0.2.3.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) → Tier G hosted applies;
  `prepare` cut `test/github-actions-accelerateddecay`, and README/RECEIPT/CONTENT/notes were pushed
  to that branch only (main untouched).
- **Resume-check:** no in-flight work; baseline **23 tests** (19 runtime + 4 glue) and 5 e2e phases
  green at 0.2.3.
- **Route:** `gh-slice.sh route accelerateddecay --kind full --dry-run` → `ROUTE_BACKEND=github`,
  `ROUTE_RATIONALE=github primary (pipeline order: 1 GitHub Actions, 2 Cloudflare Builds, 3
  CircleCI; GH core 84%)`; every dispatch printed `ROUTE_DECISION backend=github kind=full`.

### Design (measured, not guessed)

- **One ignited log, not a column.** Vanilla recomputes a leaf's `distance` from the nearest standing
  log; around a 3-log column the chamber leaves read `distance=1..3` (the first red run's transcript)
  and are not "ready" until every log of the column is gone - observed at ~1000 ticks per log. One
  log burns once and leaves no log within six steps, so all five leaves reach `distance=7` in the
  same update. This is the one stated deviation from the scoped-goal wording ("log column"): the
  artefact (the distance chain) wins.
- **Waterlogged chain leaves.** `fire_odds` returns `(0, 0)` for a waterlogged state
  (`horizon-world/src/level/survive.rs:521-523`), so fire can never remove them: any removal is the
  port's scan, and a run without the Fire cause keeps all five (proven in the red run). After the
  scan they read `minecraft:water[level=0]` - the waterlogged legacy block.
- **Geometry:** arena `170..200` at y=149; chamber `fill 181 150 -2 183 153 2 stone`; log at
  `180 150 0`; five chain leaves all direct 26-neighbours of it, carved into the chamber:
  `181 150 0`, `181 151 0`, `181 150 1`, `181 151 1`, `181 150 -1`; in-box control `183 152 -1`
  (sealed, unconnected); outside control `174 150 -6`; the player at `178 150 0` ignites the log's
  west face with `ctl give/select flint_and_steel` + `ctl interact 180 150 0 west` (fire lands at
  `179 150 0`), `weather clear` first so rain cannot put the fire out.

### TDD (hosted red → green)

- **Red #1 (run `49952547444`, the column scenario):** `FAIL: 5 leaf/leaves are left around the
  fire-felled column (fire did not open a scan)` + `EXIT:1`, but the transcript showed the leaves at
  `distance=1..3` - the failure was not attributable to the mutation alone. Scenario redesigned
  (above); this run is kept as the measurement that forced it.
- **Red #2 (run `49962050965`, one log, temporary mutation `if matches!(event.cause,
  BlockChangeCause::Fire) { return; }` in `block_changed_by`):** ladder green (`running 23 tests`,
  `test result: ok. 23 passed; 0 failed`), the log burned (`{"block":"minecraft:air",…}`), all five
  leaves read `minecraft:oak_leaves[distance=7,…]` (ready) and stayed →
  `FAIL: 5 leaf/leaves are left around the fire-burned log (fire did not open a scan)`, `EXIT:1`.
  Mutation reverted: `src/lib.rs` sha256
  `7b3eaabbcdae97fa4ef9bda53a2af073da62edded92ea6b9905226db75d165e3` equals the copy inside the
  delivered package and the line no longer greps.
- **Green (run `49986111094`, conclusion `success`):** ladder `running 23 tests` /
  `test result: ok. 23 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0`; native-build
  `native-7ec3f5b-4906490c687c built and selected for its instance.` `EXIT:0`; e2e `PASS: no leaf
  and no log left in the box; the control leaf is still oak_leaves; the waterlogged leaf became
  water; the unfelled waterlogged control stayed a leaf; the felled slab dropped 6 loot item
  entities; the console-felled column also decayed; the TNT-felled column also decayed; the
  fire-burned log also decayed` + `EXIT:0` - all five chain leaves read
  `{"block":"minecraft:water",…,"state":"minecraft:water[level=0]"}` while both controls read
  `minecraft:oak_leaves[distance=7,…]`; inverted leg `FAIL: SELFTEST run: the flipped assertion
  (fire-burned leaf still present) failed the run, as required (selftest, must fail)` + `EXIT:1`.
- **Harness-contract repairs found on the way (tools/e2e.sh only, no src change):** the current
  template requires the inverted-leg FAIL line to carry its marker `(selftest, must fail)`
  (`template-pipeline.yml:537-561`) - three runs (`49969533650`, `49977663035` and the retries inside
  them) ran the inversion correctly but the step rejected it for the missing marker
  (`49977663035` proved the colon form `(selftest: must fail)` is the wrong one for
  `SELFTEST_NAME=1`); and the final `rm -rf "$SCRATCH"` raced the still-writing game
  (`49979509277`: "Directory not empty" after the PASS line, under `set -e`, no EXIT line) - now a
  bounded retry that never turns a passed run red.

### Coverage

| Jar family | State |
|---|---|
| Log removal by a non-player cause opening the scan - Fire | tested - e2e phase 6 (flint-and-steel interact, sealed chamber, in-box + outside controls) + the `breaker` unit test |
| (all earlier rows) | unchanged, see the table above |

### Package (unchanged version)

The delivered package is unchanged: **0.2.3, 33,678 B, sha256
`c58a9a2cab68d23492049a94718e399e2478042c9657c2507e6412c24e2ba68b`** (the registry's record);
`cargo horizon-mod check` → `accelerateddecay 0.2.3 (native-mod, format
native-1/7ec3f5b46c…/e59da909…, for 26.3)`, `CHECK_EXIT:0`; `fits --build 7ec3f5b…` →
`7ec3f5b  made for`, `FITS_EXIT:0`. Package duty ×2 (bare `cargo horizon-mod build`,
`rm -f Cargo.lock` before each): both builds identical to each other
(`6aff388450fc323e7c22ffec1279fcabf46f2f47ffd564ae697cdd95c218f595`, 33,787 B) but **109 B larger
than the delivered archive** - the sole differing entry is `README.md` (3,229 B packed in the
delivered file, 3,440 B in the tree; the delivered 0.2.3 was built before the README edit). The
published bytes are immutable and left in place; a README-only version is not publishable.

### Gates on the final state

- `check-slice.py accelerateddecay --strict` → `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` → `logs=12 ok=12 missing-exit=0 bad-exit=0`, exit 0
  (new logs: `e2e-0.2.3-fire-gh.log`, `e2e-selftest-0.2.3-fire-gh.log`, `e2e-red-0.2.3-fire-gh.log`).
- `check-skills.py --notes ports/accelerateddecay --strict` → `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision <report-or-notes>` → ok; `check-skills.py --ci <report-or-notes>` → ok.
- `verify-sdk-package.py accelerateddecay` → 12 of 13 checks ok; the one FAIL is
  `package matches the tree  differs: README.md` (the drift above). Everything else green, including
  runtime byte-identity, 23 tests, 0 clippy warnings, `check`, `fits` and the skills gate.

Visual: headless (tools/e2e.sh launches --headless and calls no ctl screenshot), no frames, no visual claim

CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Deleted: `ports/accelerateddecay/target` (package-duty scratch), `/tmp/opencode/accd-fire-build1.hmod`
and `/tmp/opencode/accd-fire-build2.hmod` (33,787 B each). No `~/.cache/horizon-e2e` export cache was
created (hosted runs), no scratch world in the port tree, no `Cargo.lock` left. Delivered `.hmod`,
evidence logs and other ports' caches untouched.

## Slice 2026-12-17 (second) - the Piston cause of the non-player trigger (0.2.3, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** the Piston cause of the non-player trigger (a piston moving a log is the next way a log vanishes without a player and is deterministic in game), or, once a new pin lands, the two pin-gated rows. **Exact gap line:** the coverage table now proves Command, Explosion and Fire; `BlockChangeCause::{Fluid, Piston, Entity, Mod, Natural, Unknown}` map to `Breaker::Other` by the same unit-tested function but have no in-game leg. **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** on the stone arena, a log beside a piston with a ready waterlogged leaf chain in a sealed chamber: power the piston so the log is moved, then after the wait all chain leaves are gone while the in-box and outside controls stay `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`."
- **Pin surface (re-measured at `7ec3f5b`):** `BlockChangeCause::Piston` is a stamped variant of the cause enum ("A piston moving blocks.", `sdk/7ec3f5b/crates/horizon-mod-vocab/src/world/block_change_cause.rs:36`); the piston's block event and its moving-piston tick run inside `change_cause::scope(ChangeCause::Piston, …)` (`pins/horizon-7ec3f5b/crates/horizon-world/src/level/pistons.rs:976-979,1023-1024`, with `tick_cause` mapping piston states at `level/tick.rs:338`), and every server block write reaches `block_changed_by` (`horizon-client/src/game/blocks/level_access.rs` `observe_block_changed`). The port's `breaker()` maps every non-player cause to `Breaker::Other` (unit test `a_player_cause_is_the_player_breaker_and_everything_else_is_other`). **Expressible** - no blocked symbol; the rule shipped in 0.2.3, so this slice is **evidence-only** (no product change).
- **Licence:** `licence-gate.py` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest before:** `version = "0.2.3"`, `[native] horizon = 7ec3f5b…` - already at the pin, **no recut**; delivered `accelerateddecay.hmod` 33,678 B, sha256 `c58a9a2c…a68b`.
- **Merge state (checked before any action):** upstream main `mods/accelerateddecay.toml` head = `0.2.3` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`), **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809); next patch `0.2.4` unused - an evidence-only slice keeps 0.2.3.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; `prepare` cut `test/github-actions-accelerateddecay`.
- **Resume-check:** no in-flight work; baseline **23 tests** (19 runtime + 4 glue) and 6 e2e phases green at 0.2.3.
- **Route:** `gh-slice.sh route accelerateddecay --kind full --dry-run` -> `ROUTE_BACKEND=github`, `ROUTE_RATIONALE=github primary (pipeline order: 1 GitHub Actions, 2 Cloudflare Builds, 3 CircleCI; GH core 87%)`; both dispatches printed `ROUTE_DECISION backend=github kind=full`.

### Design (measured, not guessed)

- **The anchor is the log's old position.** A piston at `220,150,0` facing east pushes the log at `221,150,0` into a sealed cell at `222,150,0`; the head takes the log's old cell. `block_changed_by` reports old=log -> new=`piston_head` (Piston) there, so the scan opens on `221,150,0`.
- **No player:** the piston is powered by a `minecraft:redstone_block` placed beside its base (`setblock 219 150 0`), the same player-free pattern the TNT phase used.
- **The chamber is sealed in stone** (mass `219..225 x 149..154 x 1..3`): the scan needs only 26-neighbour adjacency, so the leaves can be closed in, and the piston cannot move them - any removal is the scan's.
- **Five connected waterlogged chain leaves** (`221,150,1`, `220,150,1`, `220,151,1`, `221,151,1`, `221,152,1`): each is a 26-neighbour of the anchor or of another chain leaf (the last only via the chain). Waterlogged leaves leave `minecraft:water` behind (the port's fluid legacy block) - a marker no other cause in the scene produces.
- **The destination cell is sealed too** (`223,150,0`, `222,151,0`, `222,150,-1` stone plus the mass and the floor), so no chain leaf is 6-adjacent to the landed log and vanilla's distance machinery cannot make them non-ready: measured in both runs, they read `distance=7` after the push.
- **In-box control** `224,153,2` (sealed in the same mass, connected to nothing: no 26-neighbour of the anchor or any chain leaf) and **outside control** `214,150,-6` on the open arena.

### TDD (hosted red -> green)

- **Red (run `50002572940`, branch `f51c72e` = the new phase + a temporary mutation `if matches!(event.cause, BlockChangeCause::Piston) { return; }` at the top of `block_changed_by`):** ladder green (`running 23 tests`, `test result: ok. 23 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0`); the piston moved the log (`the log's old position after the push (must not be oak_log): {"block":"minecraft:piston_head",…}` / `the log's new position after the push (must be oak_log): {"block":"minecraft:oak_log",…}`); all five chain leaves read `minecraft:oak_leaves[distance=7,persistent=false,waterlogged=true]` (ready) and stayed -> `FAIL: 5 leaf/leaves are left around the piston-moved log (a piston move did not open a scan)`, `EXIT:1`. Mutation reverted: `src/lib.rs` sha256 `7b3eaabb…65e3` equals the copy inside the delivered package and the line no longer greps.
- **Green (run `50004897069`, branch `e9e3d60`, conclusion `success`):** ladder `running 23 tests` / `test result: ok. 23 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0`; native-build `native-7ec3f5b-b4997ed833ae built and selected for its instance.` `EXIT:0`; all five chain leaves read `{"block":"minecraft:water",…,"state":"minecraft:water[level=0]"}` while both controls read `minecraft:oak_leaves[distance=7,…]`; `PASS: no leaf and no log left in the box; the control leaf is still oak_leaves; the waterlogged leaf became water; the unfelled waterlogged control stayed a leaf; the felled slab dropped 7 loot item entities; the console-felled column also decayed; the TNT-felled column also decayed; the fire-burned log also decayed; the piston-pushed log also decayed` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (piston-pushed leaf still present) failed the run, as required (selftest, must fail)` + `EXIT:1`.
- **Measured, kept as design fact:** before the push the chain reads `distance=1..3` (the standing log's distance chain); the push to air makes it `distance=7` in the same update, so the scan's due time sees ready leaves (the red run's `after the scan` reads prove it).

### Deviations, stated

- The piston pushes one log rather than destroying it: the log is asserted at its new position, so the trigger is a move (cause Piston), not a piston destroy.
- **Evidence-only:** no product code changed, no version bump, nothing published.

### Coverage

| Jar family | State |
|---|---|
| Log removal by a non-player cause opening the scan - Piston | tested - e2e phase 7 (piston push, sealed chamber, in-box + outside controls) + the `breaker` unit test |
| (all earlier rows) | unchanged, see the tables above |

### Package (unchanged version)

The delivered package is unchanged: **0.2.3, 33,678 B, sha256 `c58a9a2cab68d23492049a94718e399e2478042c9657c2507e6412c24e2ba68b`** (the registry's record); `cargo horizon-mod check` -> `accelerateddecay 0.2.3 (native-mod, format native-1/7ec3f5b46c…/e59da909…, for 26.3)`, `CHECK_EXIT:0`. Package duty x2 (bare `cargo horizon-mod build`, `rm -f Cargo.lock` before each): both builds identical to each other (`REBUILD_IDENTICAL`, `6aff388450fc323e7c22ffec1279fcabf46f2f47ffd564ae697cdd95c218f595`, 33,787 B), version inside `0.2.3` / pin `7ec3f5b…` - 109 B larger than the delivered archive, the sole differing entry `README.md` (the known drift: the delivered 0.2.3 predates the README edit). The published bytes are immutable and left in place; a README-only version is not publishable.

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=15 ok=15 missing-exit=0 bad-exit=0`, exit 0 (new logs: `e2e-0.2.3-piston-gh.log`, `e2e-selftest-0.2.3-piston-gh.log`, `e2e-red-0.2.3-piston-gh.log`).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision <report-or-notes>` -> ok; `check-skills.py --ci <report-or-notes>` -> ok.
- `verify-sdk-package.py accelerateddecay` -> 12 of 13 checks ok; the one FAIL is `package matches the tree  differs: README.md` (the drift above).

Visual: headless (tools/e2e.sh launches --headless and calls no ctl screenshot), no frames, no visual claim

CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Deleted: `ports/accelerateddecay/target` (package-duty scratch), `/tmp/opencode/accd-piston-build1.hmod`, `/tmp/opencode/accd-piston-build2.hmod` (33,787 B each) and the mutation backup. No `~/.cache/horizon-e2e` export cache was created (hosted runs), no scratch world in the port tree, no `Cargo.lock` left. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** the Fluid cause of the non-player trigger (a flowing fluid replacing a log is the next player-free way a log vanishes) - or, once a new pin lands, the two pin-gated rows. **Exact gap line:** the coverage table now proves Command, Explosion, Fire and Piston; `BlockChangeCause::{Fluid, Entity, Mod, Natural, Unknown}` map to `Breaker::Other` by the same unit-tested function but have no in-game leg. **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** on the stone arena, a log beside a water source in a stone channel: let the water flow into and replace the log, then after the wait all ready waterlogged chain leaves around its old position are gone while the in-box and outside controls stay `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`.

The two pin-gated deviations are re-checked at the next pin, not dispatched: "Cancelable per-leaf break event; dead-breaker cancel | not ported" and the per-leaf `2001` level event (upstream plays it once per tree) need a stamped break-event/level-event helper that `7ec3f5b` does not expose.

## Slice 2026-12-17 (third) - the Fluid cause of the non-player trigger (0.2.3, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** the Fluid cause of the non-player trigger (a flowing fluid replacing a log is the next player-free way a log vanishes) - or, once a new pin lands, the two pin-gated rows. **Exact gap line:** the coverage table now proves Command, Explosion, Fire and Piston; `BlockChangeCause::{Fluid, Entity, Mod, Natural, Unknown}` map to `Breaker::Other` by the same unit-tested function but have no in-game leg. **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** on the stone arena, a log beside a water source in a stone channel: let the water flow into and replace the log, then after the wait all ready waterlogged chain leaves around its old position are gone while the in-box and outside controls stay `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`."
- **Brief vs dispatch:** `var/migration/brief-slice-accelerateddecay-topup.md` on disk still describes the *Explosion* slice (already done); the dispatch prompt and the notes tail scope **Fluid**, so Fluid was done. The brief's mechanical gates (Step 0 / skills / Vision / CI blocks) applied as written and `check-skills.py --brief` is green.
- **Pin surface (re-measured at `7ec3f5b`):** `BlockChangeCause::Fluid` is a stamped variant (`sdk/7ec3f5b/crates/horizon-mod-vocab/src/world/block_change_cause.rs:34`); the pin scopes it around a due fluid tick only (`horizon-world/src/level/tick.rs:344-353`, `scope(ChangeCause::Fluid, fluid_tick)`). The port's `breaker()` maps every non-player cause to `Breaker::Other` (unit test `a_player_cause_is_the_player_breaker_and_everything_else_is_other`).
- **Licence:** `licence-gate.py` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest before:** `version = "0.2.3"`, `[native] horizon = 7ec3f5b…` - already at the pin, **no recut**; delivered `accelerateddecay.hmod` 33,678 B, sha256 `c58a9a2c…a68b`.
- **Merge state (checked before any action):** upstream main `mods/accelerateddecay.toml` head = `0.2.3` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`), **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809); next patch `0.2.4` unused - an evidence-only slice keeps 0.2.3.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; `prepare` cut `test/github-actions-accelerateddecay` (README/notes on main; RECEIPT/CONTENT/.circleci were already on the branch).
- **Resume-check:** no in-flight work; baseline **23 tests** (19 runtime + 4 glue) and 7 e2e phases green at 0.2.3.
- **Route:** `gh-slice.sh route accelerateddecay --kind full --dry-run` -> `ROUTE_BACKEND=github`, `ROUTE_RATIONALE=github primary (pipeline order: 1 GitHub Actions, 2 Cloudflare Builds, 3 CircleCI; GH core 87%)`; every dispatch printed `ROUTE_DECISION backend=github kind=full`.

### Why a Fluid-caused log removal cannot exist (measured, not guessed)

The briefed assertion ("water flows into and replaces the log") is impossible at `7ec3f5b`, so the slice proves the nearest true facts instead. Three independent measurements:

1. A fluid only spreads into a cell whose block passes `can_hold_any_fluid` (`horizon-world/src/level/fluids.rs:466-468`): a **liquid container** (`is_liquid_container`, `fluids.rs:148-151` = `LiquidBlockContainer` or `SimpleWaterlogged`) or a member of `#minecraft:washed_away_by_fluids`.
2. Even then, `can_pass_through_wall` (`fluids.rs:258-272`) returns false for any **full-block target** - and a log is a full cube.
3. `minecraft:oak_log` implements only `ItemLike, FeatureElement` (26.3 `block-behaviours.json`), the `washed_away_by_fluids` tag (134 entries, prepared 26.3 resources) holds no log, and no log is waterloggable.

So no fluid - not even with a datapack adding logs to the washed tag - can turn a log into a non-log, and the Fluid cause can never reach this port's trigger. In game, water beside a log washes a torch and leaves the log and a sealed ready chain untouched (below).

### Design of the in-game leg

- Arena `250..280` at y=149 (off every other phase's site). A water source at `262,150,0` is placed beside a **torch** (`262,150,1`, a `washed_away_by_fluids` block) and a **log** (`263,150,0`).
- The water visibly flows: the torch cell must stop being a torch (the positive control - without it the scene proves nothing).
- A **sealed 2-leaf ready chain** (`261,150,1`, `261,151,1`, inside `fill 259 150 0 261 152 2 stone`) sits one step from the washed cell: stone seals its distance updates, so it stays `distance=7`, and only a scan that wrongly opened on the fluid change could reach it.
- The log must survive; four ready leaves around it and an outside control leaf (`256,150,-6`) stay.
- The SELFTEST block flips the **torch** assertion first (`washed torch still present`), so the inverted leg must fail.

### TDD (hosted red -> green)

- **RED #1 (run `50019706032`, branch `210a9b8`, unscoped mutation `old_is_log ||= cause == Fluid`):** ladder green, but phase 1 failed first - `FAIL: a leaf or a log is left in the box around the felled column` (`EXIT:1`): the world's own water flows open merges everywhere, so the engine's merge cap/budgets (`MAX_MERGES` 32) starve the player's real merge. The mutation is neutralised by the port's safety valves - kept as the measurement that forced the scoped mutation.
- **RED #2 (run `50023823342`, branch `7e78c93`, mutation scoped to the washed torch: `|| (cause == Fluid && state_block(old) == "minecraft:torch")`):** ladder green (`running 23 tests`, `23 passed`, fmt/clippy `EXIT:0`); the torch was washed (`torch cell after the flow ... "state":"minecraft:water[level=1]"`), the log survived (`log beside the water: {"block":"minecraft:oak_log",...}`), and exactly the new assertion failed: `FAIL: 2 sealed ready leaf/leaves decayed although no log was removed (a fluid change opened a spurious scan)` + `EXIT:1`. Mutation reverted: `src/lib.rs` sha256 `7b3eaabb…65e3` equals the copy inside the delivered package and the mutation line no longer greps.
- **GREEN (run `50026780155`, branch `b1798e9`, conclusion `success`, 10:01->10:30Z):** ladder `running 23 tests` / `test result: ok. 23 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0`; native-build `native-7ec3f5b-b4997ed833ae built and selected for its instance.` `EXIT:0`; e2e `PASS: …; the water washed only the torch and left the log and the sealed chain` + `EXIT:0`; the report reads the sealed chain back at `minecraft:oak_leaves[distance=7,persistent=false,waterlogged=false]` twice, the log at `minecraft:oak_log[axis=y]`, the torch cell at `minecraft:water[level=1]`; inverted leg `FAIL: SELFTEST run: the flipped assertion (washed torch still present) failed the run, as required (selftest, must fail)` + `EXIT:1`.

### Deviations, stated

- The briefed scenario (water replaces a log) cannot happen; the phase proves the closest true facts instead and the coverage row records the measurement.
- The RED mutation is scoped to the washed torch (the unscoped form is neutralised by the engine's caps, RED #1).
- **Evidence-only:** no product code changed, no version bump, nothing published.

### Coverage

| Jar family | State |
|---|---|
| Log removal by a non-player cause opening the scan - Fluid | not reachable in vanilla 26.3: a fluid can never change a log (measured above). The `breaker` mapping stays unit-tested; e2e phase 8 proves water washes only a torch while the log and a sealed ready chain stay (red under the scoped mutation) |
| (all earlier rows) | unchanged, see the tables above |

### Package (unchanged version)

The delivered package is unchanged: **0.2.3, 33,678 B, sha256 `c58a9a2cab68d23492049a94718e399e2478042c9657c2507e6412c24e2ba68b`** (the registry's record); `cargo horizon-mod check` -> `accelerateddecay 0.2.3 (native-mod, format native-1/7ec3f5b46c…/e59da909…, for 26.3)`, `CHECK_EXIT:0`. Package duty x2 (bare `cargo horizon-mod build`, `rm -f Cargo.lock` before each, reading `target/horizon-mod/accelerateddecay.hmod`): both builds identical to each other (`REBUILD_IDENTICAL`, `6aff388450fc323e7c22ffec1279fcabf46f2f47ffd564ae697cdd95c218f595`, 33,787 B) but **109 B larger than the delivered archive** - the sole differing entry is `README.md` (tree 3,440 B, packed 3,229 B; the delivered 0.2.3 predates the README edit, `diff -rq` of the two unpacked trees names only it). The published bytes are immutable and left in place; a README-only version is not publishable. Version inside both builds `0.2.3` / pin `7ec3f5b…`.

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=18 ok=18 missing-exit=0 bad-exit=0`, exit 0 (new logs: `e2e-0.2.3-fluid-gh.log`, `e2e-selftest-0.2.3-fluid-gh.log`, `e2e-red-0.2.3-fluid-gh.log`).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision <report-or-notes>` -> ok; `check-skills.py --ci <report-or-notes>` -> ok.
- `verify-sdk-package.py accelerateddecay` -> **12 of 13 checks ok**; the one FAIL is `package matches the tree  differs: README.md` (the drift above). Everything else green, including runtime byte-identity, 23 tests, 0 clippy warnings, `check`, `fits` and the skills gate.

Visual: headless (tools/e2e.sh launches --headless and calls no ctl screenshot), no frames, no visual claim

CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Deleted: `ports/accelerateddecay/target` (package-duty scratch), `Cargo.lock`, `/tmp/opencode/accd-fluid-build1.hmod`, `/tmp/opencode/accd-fluid-build2.hmod`, `/tmp/opencode/accd-fluid-delivered.hmod`, `/tmp/opencode/accd-check` (compile-check copy), `/tmp/opencode/lib_mut.rs`, `/tmp/opencode/runtime.rs`, `/tmp/opencode/lic.log`, `/tmp/opencode/dis.log`, `/tmp/opencode/pre.log`. No `~/.cache/horizon-e2e` export cache was created (hosted runs), no scratch world in the port tree. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** the Entity cause of the non-player trigger (an entity removing a log is the last player-free family with a plausible in-game source), or the Mod cause via the port's own writes, or, once a new pin lands, the two pin-gated rows. **Exact gap line:** the coverage table now proves Command, Explosion, Fire and Piston and records Fluid as unreachable; `BlockChangeCause::{Entity, Mod, Natural, Unknown}` map to `Breaker::Other` by the same unit-tested function but have no in-game leg. **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** first *measure* which entity can remove a log in game at this pin (a wither's block breaking, an enderman pickup, a ravager) and only then build the sealed-chain pattern: after the entity removes the log, all ready sealed chain leaves around it are gone while the in-box and outside controls stay `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if no entity can, record it like Fluid with the measurement.

The two pin-gated deviations are re-checked at the next pin, not dispatched: "Cancelable per-leaf break event; dead-breaker cancel | not ported" and the per-leaf `2001` level event (upstream plays it once per tree) need a stamped break-event/level-event helper that `7ec3f5b` does not expose.

## Slice 2026-12-17 (fourth) - the Entity cause of the non-player trigger (0.2.3, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** the Entity cause of the non-player trigger (an entity removing a log is the last player-free family with a plausible in-game source), or the Mod cause via the port's own writes, or, once a new pin lands, the two pin-gated rows. **Exact gap line:** the coverage table now proves Command, Explosion, Fire and Piston and records Fluid as unreachable; `BlockChangeCause::{Entity, Mod, Natural, Unknown}` map to `Breaker::Other` by the same unit-tested function but have no in-game leg. **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** first *measure* which entity can remove a log in game at this pin (a wither's block breaking, an enderman pickup, a ravager) and only then build the sealed-chain pattern: after the entity removes the log, all ready sealed chain leaves around it are gone while the in-box and outside controls stay `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if no entity can, record it like Fluid with the measurement."
- **Brief vs dispatch:** `var/migration/brief-slice-accelerateddecay-topup.md` on disk still describes the *Explosion* slice (already done); the dispatch prompt and the notes tail scope **Entity**, so Entity was done. The brief's mechanical gates (Step 0 / skills / Vision / CI blocks) applied as written and `check-skills.py --brief` is green.
- **Pin surface (re-measured at `7ec3f5b`):** `BlockChangeCause::Entity { kind, uuid }` is a stamped variant (`sdk/7ec3f5b/crates/horizon-mod-vocab/src/world/block_change_cause.rs:17-24`); the pin enters `ChangeCause::Entity` around mob events (`horizon-client/src/game/mobs/creatures/mod.rs:2400-2407`, `mob_change_cause` in `game/blocks/block_change_cause.rs:112-122`) and around a falling block's landing (`game/entities/falling_damage.rs:344`). The port's `breaker()` maps every non-player cause to `Breaker::Other` (unit test `a_player_cause_is_the_player_breaker_and_everything_else_is_other`).
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation ("already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest before:** `version = "0.2.3"`, `[native] horizon = 7ec3f5b…` - already at the pin, **no recut**; delivered `accelerateddecay.hmod` 33,678 B, sha256 `c58a9a2c…a68b`.
- **Merge state (checked before any action):** upstream main `mods/accelerateddecay.toml` head = `0.2.3` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`), **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809); next patch `0.2.4` unused - an evidence-only slice keeps 0.2.3.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; `prepare` cut `test/github-actions-accelerateddecay` (main + exact slice bytes + adapted workflow + `.circleci/config.yml`).
- **Resume-check:** no in-flight work; baseline **23 tests** (19 runtime + 4 glue) and 8 e2e phases green at 0.2.3.
- **Route:** `gh-slice.sh route accelerateddecay --kind full --dry-run` -> `ROUTE_BACKEND=github`; the final dispatch recorded `ROUTE_RATIONALE=GH queued: active 60 >= limit 20; Cloudflare ineligible (platform boundary: cannot run cargo ladder/Minecraft e2e), unavailable (CLOUDFLARE_API_TOKEN unset); CircleCI token invalid/suspended` - GitHub stayed the backend (`ROUTE_DECISION backend=github kind=full`).

### Measurement: which entity can remove a log at this pin (source, then game)

From the pin (not guessed), the entities that remove blocks through `MobEvent` (each wrapped in the Entity cause):

| entity | what it removes | source |
|---|---|---|
| ravager | `LeavesBlock` in its bounds, crops | `mobs/ravager.rs:115,158` |
| silverfish | `infested_*` blocks | `mobs/hostile.rs:156` |
| zombie | wooden doors (`BreakDoor`) | `mobs/doors.rs:226` |
| enderman | takes only `#minecraft:enderman_holdable` | `mobs/enderman.rs:503` |
| falling block | places its block (air -> block) | `entities/falling_damage.rs:344` |
| **wither** | **every block in its box that is not in `#minecraft:wither_immune`, 20 ticks after being hurt** | **`mobs/wither.rs:454-500`** |

The 26.3 `#minecraft:enderman_holdable` tag (prepared resources) has 23 entries - small flowers, dirt, mud, moss, grass, sand, gravel, mushrooms, tnt, cactus, clay, pumpkin, melon, nylium, roots - and **no log**. `#minecraft:wither_immune` is 15 blocks (barrier, bedrock, portals, command blocks, structure blocks, moving piston, light, reinforced deepslate, test blocks) - **no log**. So the wither is the one entity at this pin that can remove a log, and the in-game leg uses it.

### Design of the in-game leg (phase 9)

- Arena `290..320` at y=149 (off every other phase's site). The wither (0.9 x 3.5 per the prepared `entity-types.json`) is summoned into a **one-wide, five-high bedrock shaft** (`298..302 x 149..155 x -2..2` shell, `300 x 150..154 x 0` interior): its AABB is pinned, so its break box (`width/2+1 -> 1`, `height.floor() -> 3`: x±1, z±1, feet..feet+3) is fixed - its feet stay in floor 150 or 151, so y=152 is always in the box while x=302 never is.
- The **log** at `301,152,0` stands in the box; the **sealed 2-leaf ready chain** at `302,152,0` / `302,151,0` lies one step outside it, embedded in a stone pocket (`302..304 x 149..155 x -1..1`); the **in-box control** is a sealed unconnected ready leaf at `304,153,0`; the **outside control** is at `290,150,-6`.
- `difficulty easy` keeps the wither's side heads from idle volleys (they are Normal/Hard only) and the shaft is sealed, so the only thing that can reach the scene is the wither's own block break.
- The wither is hurt by a **command** (`damage @e[type=minecraft:wither,limit=1] 1`), not a player hit; two probe hurts on the still-empty shaft spend the break clock before the scene is planted.

### TDD (hosted red -> green)

- **Measurement run (push-triggered, run `50039949103`, branch `b07af15`, conclusion `success`):** the first geometry (3-high shaft, log at 151). e2e `PASS: …; the wither broke only the log and the sealed chain decayed` + `EXIT:0`; the sealed chain was read twice as `minecraft:oak_leaves[distance=7,…]` before the break and the log as `minecraft:oak_log[axis=y]`. The SELFTEST leg failed at the new flip: `FAIL: SELFTEST run: the flipped assertion (wither-felled chain leaf still present) failed the run, as required (selftest, must fail)` + `EXIT:1`. After it, the shaft was corrected to five high for the measured 3.5-tall wither and the log moved to y=152.
- **RED (run `50044450163`, branch `a5d3ea4`, mutation `BlockChangeCause::Entity { .. } => Breaker::Player` in `breaker()`):** ladder green (`running 23 tests`, `test result: ok. 23 passed`, fmt/clippy `EXIT:0`); the wither removed the log (`log in the wither's box after the break: {"block":"minecraft:air",…}`) and exactly the new assertion failed: `FAIL: 2 sealed ready leaf/leaves are left after an entity removed the log (the Entity cause did not open a scan)` + `EXIT:1`. Mutation reverted: `src/lib.rs` sha256 `7b3eaabb…65e3` equals the copy inside the delivered package and the mutation line no longer greps.
- **GREEN (run `50046307491`, branch `4d88b6e`, conclusion `success`, 11:57->12:41Z):** ladder `running 23 tests` / `test result: ok. 23 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0`; native-build `native-7ec3f5b-b4997ed833ae built and selected for its instance.` `EXIT:0`; e2e `PASS: …; the wither broke only the log and the sealed chain decayed` + `EXIT:0`, with the log read `{"block":"minecraft:oak_log","pos":[301,152,0]}` before and `{"block":"minecraft:air","pos":[301,152,0]}` after the break, both chain leaves `{"block":"minecraft:air",…}` (before the break they were `distance=1` and `distance=2` - the standing log's chain - and the engine's retry removed them once they read 7), the in-box control `minecraft:oak_leaves[distance=7,…]` and the outside control `minecraft:oak_leaves[distance=7,…]`; inverted leg `FAIL: SELFTEST run: the flipped assertion (wither-felled chain leaf still present) failed the run, as required (selftest, must fail)` + `EXIT:1`.

### Deviations, stated

- The wither is hurt by a `/damage` command rather than a player hit (the block break is still the wither's own, cause Entity - the command only starts its break clock; a player hit would be the same clock and more reach-dependent).
- The first measurement run used a 3-high shaft for a 3.5-tall wither; the final geometry is five high (the run's PASS is quoted only for the measurement, the RED/GREEN runs carry the final geometry).
- **Evidence-only:** no product code changed, no version bump, nothing published.

### Coverage

| Jar family | State |
|---|---|
| Log removal by a non-player cause opening the scan - Entity | tested - e2e phase 9 (wither's own block break in a pinned shaft, sealed chain, in-box + outside controls) + the `breaker` unit test; red under the Entity-ignoring mutation |
| (all earlier rows) | unchanged, see the tables above |

### Package (unchanged version)

The delivered package is unchanged: **0.2.3, 33,678 B, sha256 `c58a9a2cab68d23492049a94718e399e2478042c9657c2507e6412c24e2ba68b`** (the registry's record). This slice changed no `src/` file (`src/lib.rs` `7b3eaabb…65e3`, `src/runtime.rs` untouched) and ran no local cargo (hosted-only ladder ruling): the branch's hosted workflow predates the package-artifact step, so no hosted package was built and the delivered archive is left in place. The previous recorded duty (x2 `REBUILD_IDENTICAL`, `6aff3884…`, 33,787 B, the sole README drift) stands; `cargo horizon-mod check` of the delivered file was recorded green in the previous slice.

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=21 ok=21 missing-exit=0 bad-exit=0`, exit 0 (new logs: `e2e-0.2.3-entity-gh.log`, `e2e-selftest-0.2.3-entity-gh.log`, `e2e-red-0.2.3-entity-gh.log`).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision <report-or-notes>` -> ok; `check-skills.py --ci <report-or-notes>` -> ok.
- `verify-sdk-package.py accelerateddecay` -> **12 of 13 checks ok**; the one FAIL is `package matches the tree  differs: README.md` (the known drift: the delivered 0.2.3 predates the README edit). Everything else green, including runtime byte-identity, 23 tests, 0 clippy warnings and the skills gate.

Visual: headless (tools/e2e.sh launches --headless and calls no ctl screenshot), no frames, no visual claim

CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Deleted: `/tmp/opencode/accd-delivered-backup.hmod` (the delivered-package safety copy, restored unused). No `ports/accelerateddecay/target` was created (no local cargo), no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache (hosted runs), no scratch world in the port tree. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** the Mod cause via the port's own writes (a self-trigger check: the port's own `destroy_block` removals must not re-open a scan), or, once a new pin lands, the two pin-gated rows. **Exact gap line:** the coverage table now proves Command, Explosion, Fire, Piston and Entity and records Fluid as unreachable; `BlockChangeCause::{Mod, Natural, Unknown}` map to `Breaker::Other` by the same unit-tested function but have no in-game leg. **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** plant a ready chain beside a felled column and read it back after the port removed the first leaves: the port's own Mod-caused leaf writes must leave the sealed chain at `minecraft:oak_leaves[distance=7,…]` (no self-amplification), with `SELFTEST=1` inverting the assertion to `EXIT:1`; the Natural cause needs random ticks on and a decaying leaf (not a log), so it is measured like Fluid if it cannot reach the trigger.

The two pin-gated deviations are re-checked at the next pin, not dispatched: "Cancelable per-leaf break event; dead-breaker cancel | not ported" and the per-leaf `2001` level event (upstream plays it once per tree) need a stamped break-event/level-event helper that `7ec3f5b` does not expose.

## Slice 2026-12-17 (fifth) - the Mod cause / self-trigger check (0.2.3, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** the Mod cause via the port's own writes (a self-trigger check: the port's own `destroy_block` removals must not re-open a scan), or, once a new pin lands, the two pin-gated rows. **Exact gap line:** the coverage table now proves Command, Explosion, Fire, Piston and Entity and records Fluid as unreachable; `BlockChangeCause::{Mod, Natural, Unknown}` map to `Breaker::Other` by the same unit-tested function but have no in-game leg. **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** plant a ready chain beside a felled column and read it back after the port removed the first leaves: the port's own Mod-caused leaf writes must leave the sealed chain at `minecraft:oak_leaves[distance=7,…]` (no self-amplification), with `SELFTEST=1` inverting the assertion to `EXIT:1`; the Natural cause needs random ticks on and a decaying leaf (not a log), so it is measured like Fluid if it cannot reach the trigger."
- **Brief vs dispatch:** `var/migration/brief-slice-accelerateddecay-topup.md` on disk still describes the *Explosion* slice (already done); the dispatch prompt and the notes tail scope the **Mod cause / self-trigger check**, so that was done. The brief's mechanical gates (Step 0 / skills / Vision / CI / hosted-only blocks) applied as written; two of its lines still carried pre-hosted-only wording and were rewritten to the hosted pipeline form, after which `check-skills.py --brief` is green.
- **Pin surface (re-measured at `7ec3f5b`):** `BlockChangeCause::Mod { id }` is a stamped variant; the client's `api_cause` maps `ChangeCause::Mod(id)` to it (`crates/horizon-client/src/game/blocks/block_change_cause.rs:48`) and `mod_cause()` names the calling native mod (`:59-66`). `block_changed_by` is dispatched for every server block write while a mod listens (`game/blocks/level_access.rs:65-72`). `mod_cause` wraps only some host writes: `native_set_block` (`game/native_hooks/shared.rs:2217`), `level_remove_block` (`game/modding/native_entity_refs.rs:565`) and `edit_blocks` (`game/modding/native_world_edit.rs:31`). This port's own write is `LevelRef::destroy_block` -> `level_destroy_block` (`native_entity_refs.rs:665-689`), which enters **no** cause scope, so its self-report arrives as `BlockChangeCause::Unknown` - and it does arrive: the RED run's mutation fired on it (and the morered lesson says a port must suppress its own `block_changed` reports itself). **Expressible** - no blocked symbol; the rule shipped in 0.2.3, so this slice is **evidence-only** (no product change).
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest before:** `version = "0.2.3"`, `[native] horizon = 7ec3f5b46c2cd06bff377e8080bffef3e7edff19` - already at the pin, **no recut**; delivered `accelerateddecay.hmod` 33,678 B, sha256 `c58a9a2c…a68b`.
- **Merge state (checked before any action):** upstream main `mods/accelerateddecay.toml` head = `0.2.3` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha `c58a9a2c…a68b`), **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809); next patch `0.2.4` unused - an evidence-only slice keeps 0.2.3.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; `prepare` cut `test/github-actions-accelerateddecay`.
- **Resume-check:** no in-flight work; baseline **23 tests** (19 runtime + 4 glue) and nine e2e phases green at 0.2.3.
- **Route:** the queue moved across backends under live load, each dispatch quoting its own decision: `ROUTE_DECISION backend=github kind=full` first; later `backend=buildpulse kind=full runner_label=bp-ubuntu-24-x64-4x` (cancelled: that 4x label is not configured), then `backend=buildpulse kind=full runner_label=bp-ubuntu-latest-x64-2x` (the RED run), then `backend=github kind=full` and `backend=sengi kind=full runner_label=sengi-basic-4-ubuntu-2404`, and finally `backend=groundbox kind=full runner_label=groundbox-4vcpu-ubuntu-2404` (the GREEN run).

### Design (measured, not guessed)

- **The self-trigger is real and the guard has to be proven, not assumed.** A removal is itself a block change written by the port; if the port anchored a merge on one of its own writes the decay would amplify itself past the anchor's reach.
- **`SEARCH_RADIUS` (24) is the amplifier.** A merge anchored at a removed arm leaf has its box 24 further than the parent's, so the scene is: a 24-leaf ready arm from the felled column to the parent box's edge, and a sealed ready chain one step beyond it. The parent removes the whole arm (its own writes really happen) but may not enqueue the chain; a merge anchored on any removed arm leaf would remove it.
- **Geometry:** arena `325..362` at y=149; log column `330 150..152 0`; arm `fill 331 150 0 354 150 0` (24 ready leaves); stone pocket `355..357 x 149..152 x -1..1` with the chain carved at `355,150,0` / `355,151,0`; in-box sealed unconnected control `340,155,0`; outside control `340,150,-6`. The column is felled by three console `setblock … air` (cause Command).
- **Failure-capability:** the RED mutation counts a leaf removal as a log removal (`old_is_log || (old is #minecraft:leaves && new is not)`) - exactly the self-anchoring bug the guard is for.

### TDD (hosted red -> green, in run order)

- **Run `50064727014` (github, phase at the end of the script):** the broad mutation disturbed the first phase (`FAIL: a leaf or a log is left in the box around the felled column`, `EXIT:1`) before reaching the new assertion - a measurement, not an attribution. The self-trigger phase was moved to the top of the script so its assertion is reached first.
- **Runs `50069560759`, `50071411477` (github, then buildpulse):** the arena at x≈355 was outside loaded chunks (`That position is not loaded`; the chain read `"loaded":false`) - the phase now teleports the player to the arena and waits 20 ticks before building.
- **RED (run `50072448562`, `ROUTE_DECISION backend=buildpulse kind=full runner_label=bp-ubuntu-latest-x64-2x`, branch `ed07f96`+mutation):** the arm was planted 24/24 and fully removed (`arm after the scan: 0 ready leaf/leaves left`), both chain leaves read `minecraft:air`, both controls stayed leaves, and exactly the new assertion failed: `FAIL: 2 sealed ready leaf/leaves decayed after the port's own removals (a self-caused write opened a scan: the decay amplified itself)` + `EXIT:1`. The mutation was reverted: `src/lib.rs` sha256 `7b3eaabb…65e3` equals the copy inside the delivered package and the mutation line no longer greps.
- **GREEN attempt 1 (run `50073395556`, github):** phase 1 then failed (`no face of block [0, 64, 0] is visible from here`) because the new first phase had moved the player 345 blocks away and the spawn chunks unloaded before phase 1's fills - the phase now teleports back to spawn at its end.
- **GREEN attempt 2 (run `50075416168`, sengi):** the fire phase did not ignite its log within 2500 ticks (a probabilistic flake: the fire burned out) - that waiting loop now re-places fire beside the log while it stands.
- **GREEN (run `50077789151`, `ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-4vcpu-ubuntu-2404`, branch `ef1d30e`+tp-back+fire fix, conclusion `success`):** ladder `running 23 tests` / `test result: ok. 23 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0`; native-build `native-7ec3f5b-b4997ed833ae built and selected for its instance.` `EXIT:0`; the self-trigger phase read the arm 24 planted -> 0 left and both chain leaves `minecraft:oak_leaves[distance=7,persistent=false,waterlogged=false]` after the port's own removals, both controls intact; `PASS: …; the sealed chain beyond the felled column's reach stayed (no self-trigger)` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (sealed chain leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`.

### Deviations, stated

- The literal `Mod` variant has no in-game source from this port: its own `destroy_block` writes are heard as `Unknown` (measured above; `Mod` requires the `set_block`/`remove_block`/`edit_blocks` host paths, which this port does not call). The self-trigger check therefore covers the writes the port actually makes, and the `Mod` mapping stays unit-tested (`breaker`).
- The chain sits one step beyond `SEARCH_RADIUS` on purpose: it is what makes the sealed chain unreachable for the parent and reachable for a self-anchored merge.
- **Evidence-only:** no product code changed, no version bump, nothing published.

### Coverage

| Jar family | State |
|---|---|
| Self-trigger: the port's own leaf removals opening no scan | tested - e2e phase 0 (24-leaf arm to the box edge, sealed chain beyond, in-box + outside controls) + the `breaker`/`opens_scan` unit tests; red under the self-anchoring mutation |
| Log removal by a non-player cause opening the scan - Mod | no in-game source from this port: its own `destroy_block` writes carry no cause scope (`Unknown`); the `Mod` mapping is covered by the `breaker` unit test |
| (all earlier rows) | unchanged, see the tables above |

### Package (unchanged version, hosted)

The hosted workflow built the package twice: `BUILD1_SHA256=BUILD2_SHA256=e83a53297d80704a38f5a3e49b56b4d77eb836fe1bfe334a7fb2f12ba6b613cd`, `BUILD_CMP=identical`, 33,893 B; `cargo horizon-mod check` -> `33893 bytes, SHA-256 e83a5329…13cd` `CHECK_EXIT:0`, `FITS_EXIT:0` (SDK pin `7ec3f5b…`). `gh-slice.sh mirror` deployed that artifact to the port root, and the delivered 0.2.3 archive was then restored from the `accelerateddecay-0.2.3` release asset: **33,678 B, sha256 `c58a9a2cab68d23492049a94718e399e2478042c9657c2507e6412c24e2ba68b`** (the registry's record). The hosted build differs from the published archive in exactly one entry, `README.md` (the published bytes predate later README edits); a README-only version is not publishable, so the published bytes stay.

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> ok (pin, ladder, both verdicts, notes), exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=24 ok=24 missing-exit=0 bad-exit=0`, exit 0 (new logs: `e2e-red-0.2.3-selftrigger-gh.log`, `e2e-0.2.3-selftrigger-gh.log`, `e2e-selftest-0.2.3-selftrigger-gh.log`).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision <report-or-notes>` -> ok; `check-skills.py --ci <report-or-notes>` -> ok.
- `verify-sdk-package.py accelerateddecay` -> 12 of 13 checks ok; the one FAIL is `package matches the tree  differs: README.md` (the drift above). Everything else green, including runtime byte-identity, 23 tests, 0 clippy warnings, `check`, `fits` and the skills gate.

Visual: headless (tools/e2e.sh launches --headless and calls no ctl screenshot), no frames, no visual claim

CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-4vcpu-ubuntu-2404); first tried github -> failed: the fire phase did not burn the log (run 50073395556, not this slice's assertion); sengi -> failed: the fire phase flaked again (run 50075416168); fallback groundbox

### Cleanup (this slice's artefacts)

Deleted: `/tmp/opencode/accd-lib-clean.rs` (mutation backup), `/tmp/opencode/accd-restore/`, `/tmp/opencode/accd-green-pkg/`, `/tmp/opencode/pkg-pub`, `/tmp/opencode/pkg-green`, `/tmp/opencode/sim_accd.py`. No `ports/accelerateddecay/target` was created (no local cargo), no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache (hosted runs), no scratch world in the port tree. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** the Natural cause of the non-player trigger (the last cause with a plausible in-game source) - or, once a new pin lands, the two pin-gated rows. **Exact gap line:** the coverage table now proves Command, Explosion, Fire, Piston and Entity, records Fluid as unreachable and Mod as having no in-game source from this port; `BlockChangeCause::{Natural, Unknown}` map to `Breaker::Other` by the same unit-tested function but have no in-game leg. **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** first *measure* whether anything in vanilla 26.3 changes a log to a non-log with the Natural cause (random ticks must be on for it; a leaf left to decay by a random tick is a Natural change of a leaf, not a log removal, so a sealed ready chain beside it must stay); if nothing can, record it like Fluid with the measurement, otherwise build the sealed-chain pattern around the natural log removal with `SELFTEST=1` inverting the assertion to `EXIT:1`.

The two pin-gated deviations are re-checked at the next pin, not dispatched: "Cancelable per-leaf break event; dead-breaker cancel | not ported" and the per-leaf `2001` level event (upstream plays it once per tree) need a stamped break-event/level-event helper that `7ec3f5b` does not expose.

## Slice 2026-12-17 (sixth) - the Natural cause of the non-player trigger (0.2.3, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** the Natural cause of the non-player trigger (the last cause with a plausible in-game source) - or, once a new pin lands, the two pin-gated rows. **Exact gap line:** the coverage table now proves Command, Explosion, Fire, Piston and Entity, records Fluid as unreachable and Mod as having no in-game source from this port; `BlockChangeCause::{Natural, Unknown}` map to `Breaker::Other` by the same unit-tested function but have no in-game leg. **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** first *measure* whether anything in vanilla 26.3 changes a log to a non-log with the Natural cause (random ticks must be on for it; a leaf left to decay by a random tick is a Natural change of a leaf, not a log removal, so a sealed ready chain beside it must stay); if nothing can, record it like Fluid with the measurement, otherwise build the sealed-chain pattern around the natural log removal with `SELFTEST=1` inverting the assertion to `EXIT:1`."
- **Brief vs dispatch:** `var/migration/brief-slice-accelerateddecay-topup.md` on disk still describes the *Explosion* slice (already done); the dispatch prompt and the notes tail scope **Natural**, so Natural was done. The brief's mechanical gates (Step 0 / skills / Vision / CI / hosted-only blocks) applied as written and `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` is green (`SKILLS GATE: PASS`, exit 0).
- **Pin surface (re-measured at `7ec3f5b`):** `BlockChangeCause::Natural` is a stamped variant (`sdk/7ec3f5b/crates/horizon-mod-vocab/src/world/block_change_cause.rs:39`, "the world itself: leaves decaying, crops and trees growing, ice and snow melting, grass and vines spreading"). The only Natural scopes are block ticks that are neither fire nor a piston (`horizon-world/src/level/tick.rs:330-341` `tick_cause`; `random_tick_at` `:360-369`; lava's fluid random tick is Fire, `:364-366`). No log is random-ticked: there is no log class in the random-tick dispatch (the only `is_log` in the pin is a datafix helper, `datafix/chunk_leaves.rs:309`) and logs have no scheduled tick behaviour. The port's `breaker()` maps every non-player cause to `Breaker::Other` (unit test `a_player_cause_is_the_player_breaker_and_everything_else_is_other`). **Expressible** - no blocked symbol; the rule shipped in 0.2.3, so this slice is **evidence-only** (no product change).
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest before:** `version = "0.2.3"`, `[native] horizon = 7ec3f5b46c2cd06bff377e8080bffef3e7edff19` - already at the pin, **no recut**; delivered `accelerateddecay.hmod` 33,678 B, sha256 `c58a9a2c…a68b`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = `0.2.3` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`), **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809); main's versions are 0.2.3, 0.2.2, 0.2.1, so `0.2.4` is unused - an evidence-only slice keeps 0.2.3.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; `prepare` cut `test/github-actions-accelerateddecay`.
- **Resume-check:** no in-flight work; baseline **23 tests** (19 runtime + 4 glue) and the earlier e2e phases green at 0.2.3 (last recorded hosted run `50077789151`).
- **Route (live queue; every dispatch quotes its own decision):** the first `gh-slice.sh route accelerateddecay --kind full --dry-run` answered `ROUTE_BACKEND=sengi` (active 21 >= limit 20; Sengi 7/8); the dispatches then printed `ROUTE_DECISION backend=github kind=full` (RED measurement #1: queued fallback - active 33 >= 20, Cloudflare ineligible, Sengi 15/8, Groundbox 6/4, BuildPulse unavailable HTTP 401, CircleCI token invalid), `backend=groundbox kind=full runner_label=groundbox-4vcpu-ubuntu-2404` (RED measurement #2: Sengi 8/8 -> Groundbox 3/4), `backend=github kind=full` (RED and GREEN).

### Measurement: nothing in vanilla 26.3 removes a log with the Natural cause

- **Source:** random ticks are the only Natural-caused block changes, and the only destructive random tick is a ready leaf's decay (`Class::Leaves`, `tick.rs:493-501`: `!persistent && distance == 7` -> `drop_resources` + `remove_block`; there is no probability roll - a ready leaf decays on its first random tick). No log is random-ticked and no log has a scheduled tick, so a log can only become a non-log by another cause (Fire when it burns, Piston when it moves, Entity/Explosion/Command/Mod/Fluid writes) - never Natural.
- **In game (the GREEN run's scene):** under `random_tick_speed 100` the exposed ready leaf decayed (a Natural change of a leaf) while the log under the same random ticks stayed `minecraft:oak_log[axis=y]`. A leaf's decay is a leaf change, not a log removal - and it opened no scan (below).

### Design of the in-game leg (phase 10, first)

- A ready chain cannot be judged while random ticks are on: any ready leaf decays on its first random tick at this pin. So the phase runs the natural event first (one exposed ready leaf + the log), polls until the leaf decays, turns random ticks **off at once**, and only then plants a 12-leaf sealed chain with ONE `fill` inside the merge's one-second delay (`MERGE_DELAY` 20 ticks) of the decay: a scan wrongly anchored by the decay still finds it ready and removes it, while after the window nothing else can.
- Geometry: arena `370..400` at y=149; anchor `382,150,0`; log `390,150,0`; stone mass `383..388 x 149..153 x 0..3` with the chain box `383..384 x 150..152 x 1..2` carved (12 cells, one fill; the first is a 26-neighbour of the anchor) and the in-box control cell `388,151,1` carved separately (sealed, connected to nothing); outside control `376,150,-6`. The decayed leaf is read gone, the chain 12/12 at `distance=7`, both controls leaves and the log a log.

### TDD (hosted red -> green, in run order)

- **RED measurement #1 (run `50090804386`, `backend=github`, temporary mutation `Natural && old is leaf` in `block_changed_by`):** the natural phase's chain stayed 12/12 - the mutation's merges were evicted/starved by `MAX_MERGES` 32 and `PASS_READS` 256 per tick - and the later self-trigger phase failed (`FAIL: the arm beside the felled column did not fully decay (the scan did not run, so the self-trigger check proves nothing)`, `EXIT:1`). The mutation was neutralised by the port's safety valves: a measurement, not an attribution (the same lesson as the Fluid slice's RED #1). The mutation was then scoped to the anchor position.
- **RED measurement #2 (run `50094549483`, `backend=groundbox`):** the scoped mutation removed the whole chain (`sealed chain after the wait: {"blocks":[],"counts":{}}`), but the script aborted inside `NAT_LEFT=$(grep … | wc -l)` under `set -euo pipefail` before printing the FAIL (a harness defect: `|| true` added on both counts).
- **RED (run `50095663087`, `backend=github`, branch `e5ca8ae` = the scoped mutation + the fixed harness):** ladder green (`running 23 tests`, `test result: ok. 23 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0`), the exposed leaf decayed, and exactly the new assertion failed: `FAIL: 12 sealed ready leaf/leaves decayed after a natural leaf decay (a Natural change of a leaf opened a scan)` + `EXIT:1`; the in-box control, the outside control and the log were intact. Mutation reverted: `src/lib.rs` sha256 `7b3eaabb…65e3` equals the copy inside the delivered package and the position line no longer greps.
- **GREEN (run `50097930268`, `backend=github`, conclusion `success`):** ladder `running 23 tests` / `test result: ok. 23 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0`; native-build `native-7ec3f5b-b4997ed833ae built and selected for its instance.` `EXIT:0`; the natural report read the chain 12/12 `distance=7`, both controls `distance=7` and the log `minecraft:oak_log[axis=y]`; `PASS: …; the natural leaf decay opened no scan and the log survived` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (natural-decay chain leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`.

### Deviations, stated

- No in-game event removes a log with the Natural cause (measured above), so the phase proves the nearest true facts - the natural leaf change happens, opens no scan, and the log survives - instead of a natural log removal.
- The chain is planted after the random-tick window, inside the merge delay (a ready leaf cannot survive random ticks).
- The RED mutation is scoped to the anchor position: the unscoped Natural+leaf form was neutralised by the engine's merge cap and per-tick budgets (RED measurement #1).
- **Evidence-only:** no product code changed, no version bump, nothing published.

### Coverage

| Jar family | State |
|---|---|
| Log removal by a non-player cause opening the scan - Natural | not reachable in vanilla 26.3 (measured: random ticks are the only Natural changes and none removes a log). e2e phase 10 proves a natural leaf decay opens no scan (sealed chain intact, and red under the scoped mutation) while the log survives |
| (all earlier rows) | unchanged, see the tables above |

### Package (unchanged version, hosted)

The hosted workflow built the package twice (`package-build.log` / `package-2.log`, `EXIT:0` each, byte-identical per the workflow's `cmp`): 33,893 B, sha256 `e83a53297d80704a38f5a3e49b56b4d77eb836fe1bfe334a7fb2f12ba6b613cd`; `cargo horizon-mod check` `CHECK_EXIT:0`, `fits` `FITS_EXIT:0` (logs in the run evidence). `gh-slice.sh mirror` deployed it to the port root, and the delivered 0.2.3 archive was then restored from the pre-run backup: **33,678 B, sha256 `c58a9a2cab68d23492049a94718e399e2478042c9657c2507e6412c24e2ba68b`** (the registry's record). The hosted build differs from the published archive only by `README.md` (the known drift: the delivered 0.2.3 predates the README edit); a README-only version is not publishable, so the published bytes stay.

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=27 ok=27 missing-exit=0 bad-exit=0`, exit 0 (new logs: `e2e-0.2.3-natural-gh.log`, `e2e-selftest-0.2.3-natural-gh.log`, `e2e-red-0.2.3-natural-gh.log`).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision <report-or-notes>` -> ok; `check-skills.py --ci <report-or-notes>` -> ok.
- `verify-sdk-package.py accelerateddecay` -> 12 of 13 checks ok; the one FAIL is `package matches the tree  differs: README.md` (the drift above).

Visual: headless (tools/e2e.sh launches --headless and calls no ctl screenshot), no frames, no visual claim

CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried for an acceptance leg (one red measurement leg ran on the queue's groundbox overflow, run 50094549483, not a fallback)

### Cleanup (this slice's artefacts)

Deleted: `/tmp/opencode/accd-nat-delivered.hmod` (36 K, the delivered-package safety copy, restored unused) and `/tmp/opencode/accd-nat-lib-clean.rs` (16 K, the mutation backup, restored unused). No `ports/accelerateddecay/target` was created (hosted-only runs), no `Cargo.lock`, no `~/.cache/horizon-e2e/7ec3f5b/accelerateddecay` export cache, no screenshot PNGs, no scratch world in the port tree. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** the Unknown cause (the last unmapped cause), or, once a new pin lands, the two pin-gated rows. **Exact gap line:** the coverage table now proves Command, Explosion, Fire, Piston, Entity and Natural, records Fluid as unreachable and Mod as having no in-game source; `BlockChangeCause::Unknown` maps to `Breaker::Other` by the same unit-tested function but has no in-game leg - and `Unknown` is the cause this port's own `destroy_block` writes carry, so the self-trigger phase already exercises it in game (a measurement to record, not a new scene). **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** cite the self-trigger phase (the port's own writes are heard as `Unknown`): the sealed chain one step beyond the search radius stays intact after the port removed a 24-leaf arm, and the inverted SELFTEST fails as required; if a separate scene is wanted, a console-free mod-write source must be measured first.

The two pin-gated deviations are re-checked at the next pin, not dispatched: "Cancelable per-leaf break event; dead-breaker cancel | not ported" and the per-leaf `2001` level event (upstream plays it once per tree) need a stamped break-event/level-event helper that `7ec3f5b` does not expose.

## Slice 2026-12-17 (seventh) - the Unknown cause of the non-player trigger (0.2.3, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** the Unknown cause (the last unmapped cause), or, once a new pin lands, the two pin-gated rows. **Exact gap line:** the coverage table now proves Command, Explosion, Fire, Piston, Entity and Natural, records Fluid as unreachable and Mod as having no in-game source; `BlockChangeCause::Unknown` maps to `Breaker::Other` by the same unit-tested function but has no in-game leg - and `Unknown` is the cause this port's own `destroy_block` writes carry, so the self-trigger phase already exercises it in game (a measurement to record, not a new scene). **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** cite the self-trigger phase (the port's own writes are heard as `Unknown`): the sealed chain one step beyond the search radius stays intact after the port removed a 24-leaf arm, and the inverted SELFTEST fails as required; if a separate scene is wanted, a console-free mod-write source must be measured first."
- **Brief vs dispatch:** `var/migration/brief-slice-accelerateddecay-topup.md` on disk still describes the *Explosion* slice (already done); the dispatch prompt and the notes tail scope **Unknown**, so Unknown was done. The brief's mechanical gates (Step 0 / skills / Vision / CI / hosted-only blocks) applied as written and `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` is green (`SKILLS GATE: PASS`, exit 0).
- **Pin surface (re-measured at `7ec3f5b`):** `BlockChangeCause::Unknown` is the cause enum's last variant, documented "None of the above could be told." (`sdk/7ec3f5b/crates/horizon-mod-vocab/src/world/block_change_cause.rs:48-49`). This port's own write is `LevelRef::destroy_block` -> `level_destroy_block`, which enters no cause scope, so its `block_changed_by` self-report arrives as `Unknown` (measured in the Mod slice: the RED mutation fired on it). The port's `breaker()` maps every non-player cause to `Breaker::Other` (unit test `a_player_cause_is_the_player_breaker_and_everything_else_is_other`). **Expressible** - no blocked symbol; evidence-only (no product change).
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest before:** `version = "0.2.3"`, `[native] horizon = 7ec3f5b46c2cd06bff377e8080bffef3e7edff19` - already at the pin, **no recut**; delivered `accelerateddecay.hmod` 33,678 B, sha256 `c58a9a2c…a68b`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = `0.2.3` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `c58a9a2c…a68b`), **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809); main's versions are 0.2.3 / 0.2.2 / 0.2.1, so `0.2.4` is unused - an evidence-only slice keeps 0.2.3.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; `prepare` cut `test/github-actions-accelerateddecay` (exact slice bytes + adapted workflow + `.circleci/config.yml` from the template; README/notes are present on the branch, `RECEIPT.md`/`CONTENT.md` are not carried by `gh-slice.sh prepare` - recorded as a tooling gap, not pushed by any other route).
- **Resume-check:** no in-flight work; baseline **23 tests** (19 runtime + 4 glue) and the eleven e2e phases green at 0.2.3.
- **Route:** the RED dispatch printed `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` (run `50108452629`); the GREEN dispatch printed `ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-4vcpu-ubuntu-2404` (run `50117050563`) - GitHub hosted was saturated (`GH_HOSTED_ACTIVE_RUNS=40`), so the queue's Groundbox overflow took the acceptance leg.

### Measurement: Unknown is the cause of this port's own writes

- `block_changed_by` is dispatched for every server block write while a mod listens, and `level_destroy_block` enters no cause scope - so the port's own leaf removals are heard back as `BlockChangeCause::Unknown` ("None of the above could be told.").
- The self-trigger phase is the in-game leg: a 24-leaf ready arm runs from a console-felled column to the parent box's edge, a sealed ready 2-leaf chain sits one step beyond `SEARCH_RADIUS` 24, an in-box sealed unconnected control and an outside control complete the scene. The port removes the arm (24 planted -> 0 left, so its own writes really happen); the sealed chain must stay `minecraft:oak_leaves[distance=7,…]`. A merge anchored on any removed arm leaf would have a box 24 further and would remove the chain.
- No separate scene was built: `Unknown` is not a cause a scene can summon, and the port's own writes are the only measured console-free mod-write source.

### TDD (hosted red -> green)

- **RED (run `50108452629`, `ROUTE_DECISION backend=github kind=full`, branch `34c25ae` = the tree + a temporary mutation counting the port's Unknown-caused leaf removals as log removals):** ladder green (`test result: ok. 23 passed; 0 failed`, fmt/clippy `EXIT:0`), the arm fully removed (`arm after the scan: 0 ready leaf/leaves left`), both sealed chain leaves read `{"block":"minecraft:air","loaded":true,"pos":[355,150,0],"state":"minecraft:air"}` / `{"block":"minecraft:air","loaded":true,"pos":[355,151,0],"state":"minecraft:air"}`, and exactly the family assertion failed:
  `FAIL: 2 sealed ready leaf/leaves decayed after the port's own removals (a self-caused write opened a scan: the decay amplified itself)` + `EXIT:1`.
  The mutation was reverted: `src/lib.rs` sha256 `7b3eaabbcdae97fa4ef9bda53a2af073da62edded92ea6b9905226db75d165e3` equals the copy inside the delivered package, and the mutation line no longer greps.
- **GREEN (run `50117050563`, `ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-4vcpu-ubuntu-2404`, branch `5129637`, conclusion `success`):** ladder `running 23 tests` / `test result: ok. 23 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0`; native-build `native-7ec3f5b-b4997ed833ae built and selected for its instance.` `EXIT:0`; the self-trigger phase read the arm 24 planted -> 0 left and both sealed chain leaves `{"block":"minecraft:oak_leaves",…,"state":"minecraft:oak_leaves[distance=7,persistent=false,waterlogged=false]"}` after the port's own removals, both controls intact; `PASS: …; the sealed chain beyond the felled column's reach stayed (no self-trigger); …` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (natural-decay chain leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The SELFTEST block exits at the FIRST flip (the Natural phase's), so the self-trigger assertion's failure-capability is proven by the RED run above, not by the inverted leg.

### Coverage

| Jar family | State |
|---|---|
| Log removal by a non-player cause opening the scan - Unknown | tested - exercised in game by the self-trigger phase (the port's own `destroy_block` writes carry `Unknown`): the 24-leaf arm was removed and the sealed chain one step beyond `SEARCH_RADIUS` stayed `minecraft:oak_leaves[distance=7,…]`, red under the Unknown-scoped self-anchoring mutation (run `50108452629`); no scene of its own (a console-free mod-write source other than the port's own writes is unmeasured) |
| (all earlier rows) | unchanged, see the tables above |

### Package (unchanged version, hosted)

The hosted workflow (GREEN run) built the package twice: `BUILD1_SHA256=BUILD2_SHA256=e83a53297d80704a38f5a3e49b56b4d77eb836fe1bfe334a7fb2f12ba6b613cd`, `BUILD_CMP=identical`, 33,893 B; `cargo horizon-mod check` -> `accelerateddecay 0.2.3 (native-mod, format native-1/7ec3f5b46c2cd06bff377e8080bffef3e7edff19/e59da9094f0c2fdda6c627fe9eff22dec6a906f0, for 26.3)` `CHECK_EXIT:0`, `Nightly compatibility: portable`, `fits` `7ec3f5b  made for` `FITS_EXIT:0`. `gh-slice.sh mirror` deployed it to the port root, and the delivered 0.2.3 archive was then restored from the `accelerateddecay-0.2.3` release asset (sha256-verified on download): **33,678 B, sha256 `c58a9a2cab68d23492049a94718e399e2478042c9657c2507e6412c24e2ba68b`** (the registry's record). The hosted build differs from the published archive only by `README.md` (the known drift); a README-only version is not publishable, so the published bytes stay.

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=30 ok=30 missing-exit=0 bad-exit=0`, exit 0 (new logs: `e2e-0.2.3-unknown-gh.log`, `e2e-selftest-0.2.3-unknown-gh.log`, `e2e-red-0.2.3-unknown-gh.log`).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision <report-or-notes>` -> ok; `check-skills.py --ci <report-or-notes>` -> ok.
- `verify-sdk-package.py accelerateddecay` -> 12 of 13 checks ok; the one FAIL is `package matches the tree  differs: README.md` (the known drift above). Everything else green, including runtime byte-identity, 23 tests, 0 clippy warnings, `check`, `fits` and the skills gate.

Visual: headless (tools/e2e.sh launches --headless and calls no ctl screenshot), no frames, no visual claim

CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-4vcpu-ubuntu-2404 for the GREEN run 50117050563; the RED mutation run 50108452629 printed ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried for the acceptance leg

### Cleanup (this slice's artefacts)

Deleted: `/tmp/opencode/accd-unknown-lib-clean.rs` (mutation backup) and `/tmp/opencode/accd-rel/` (the release-asset download used to restore the delivered bytes). No `ports/accelerateddecay/target` was created (hosted-only runs), no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world in the port tree. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing is dispatchable at `7ec3f5b` - every cause the port can be given is now recorded (Command, Explosion, Fire, Piston, Entity and Unknown proven in game; Fluid and Natural measured unreachable for a log removal; Mod has no in-game source from this port), so the next slice is a **pin-gated re-check at the next pin**: "Cancelable per-leaf break event; dead-breaker cancel" and the per-leaf `2001` level event need a stamped break-event/level-event helper that `7ec3f5b` does not expose, and the Unknown row's separate scene stays gated on a measured console-free mod-write source. **Exact gap line:** the coverage tables' "not ported - `destroy_block` is the level path (no `BreakBlockEvent`); breaker liveness not carried". **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`.

## Slice 2026-12-19 - pin-gated re-check of the break-event / level-event rows (0.2.3, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing is dispatchable at `7ec3f5b` - every cause the port can be given is now recorded (...), so the next slice is a **pin-gated re-check at the next pin**: "Cancelable per-leaf break event; dead-breaker cancel" and the per-leaf `2001` level event need a stamped break-event/level-event helper that `7ec3f5b` does not expose, and the Unknown row's separate scene stays gated on a measured console-free mod-write source. **Exact gap line:** the coverage tables' "not ported - `destroy_block` is the level path (no `BreakBlockEvent`); breaker liveness not carried". **Tier fit:** `logic` - the same listen hook, no new surface. **In-game assertion:** at the next pin, if a stamped break event lands, ..."
- **Brief vs dispatch:** `var/migration/brief-slice-accelerateddecay-topup.md` (rewritten 2026-12-18) scopes this same pin-gated re-check, so brief and notes tail agree.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-19-recheck/pin-surface-recheck.log`):**
  - `LevelRef::level_event(host, id, pos, data) -> bool` **IS stamped** at `7ec3f5b` (`sdk/7ec3f5b/api-source/crates/horizon-mod-vocab/src/host/levels.rs:1640`; generated `mod_api_generated_host.rs:2815`, `global_level_event` at `:2831`). The earlier claim that "`7ec3f5b` does not expose" a level-event helper is **stale and corrected here**.
  - No mod-callable break-event dispatch: `dispatch_break_block` has no non-generated caller in the SDK, and the pin's `native_break_block` is `pub(in crate::game)` (`pins/horizon-7ec3f5b/crates/horizon-client/src/game/native_hooks/base.rs:3559`). The only mod-callable path that fires `break_block` is `PlayerRef::destroy_block` (generated host `:5453`; pin `game/modding/native_player_break.rs:49`), a full player break: held-tool loot, wear, exhaustion, statistics, the player's own checks (spectator / adventure / creative-sword / spawn protection) and a refusal for a dead or absent player.
  - Breaker liveness reads exist: `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `PlayerRef::uuid` (`:4510`), `GameEventContext::source_entity` (`src/game_event_context.rs:7-12`).
  - `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, …)` `:550`), so upstream's once-per-tree cadence cannot be reached while the removal goes through it.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` (sha256 `808cd7c5…00ac`), 20 entries: classes, mixin configs, an empty lang file, no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0`.
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation.
- **Manifest before:** `version = "0.2.3"`, `[native] horizon = 7ec3f5b46c2cd06bff377e8080bffef3e7edff19`; delivered `accelerateddecay.hmod` 33,678 B, sha256 `c58a9a2c…a68b`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = `0.2.3` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`), **no open PR** (merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809); next patch `0.2.4` unused - an evidence-only slice keeps 0.2.3.
- **Pin watch:** `check-pin-updates.py` exit 2 - upstream moved **1,661 commits** ahead (`66f5deab32b8`); a repin audit is the orchestrator's next action, this slice measures at the campaign pin.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; `prepare` cut `test/github-actions-accelerateddecay`.
- **Resume-check:** no in-flight work; baseline **23 tests** (19 runtime + 4 glue) and the eleven e2e phases green at 0.2.3.
- **Route:** `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` (run `50419738845`, queue: GH hosted 19/20); the retry printed `ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404` (run `50422847622`, GH hosted saturated).

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it carries the held tool, wear, exhaustion, statistics and the player's own checks, so upstream's empty-tool `BlockEvent.BREAK` + `dropResources` cannot be reproduced faithfully through it |
| Dead-breaker cancel | **expressible now** (`PlayersHost::player(uuid)`, `LivingRef::alive`, and `PlayerRef::destroy_block`'s own refusal): a product change, not done in this evidence-only slice - proposed as the next slice |
| Per-leaf `2001` level event | the helper **exists** (`LevelRef::level_event`); the exact once-per-tree cadence is **blocked by `destroy_block`'s unconditional per-removal 2001**, not by a missing helper. The current per-leaf play stays a stated deviation |

### TDD (hosted red -> green)

- **Run `50419738845` (backend=github):** ladder green (`running 23 tests` / `test result: ok. 23 passed; 0 failed`, fmt/clippy `EXIT:0`, package x2 identical, `CHECK_EXIT:0`, `FITS_EXIT:0`), then the e2e failed on the **Fire phase's measured flake** (not a family assertion): `FAIL: the ignited log did not burn within 2500 ticks (fire ticks on a schedule even with random ticks off)` + `EXIT:1`. The odds are the pin's (`tick.rs:873-902`: `rand_int(300) < burn_odds(log)=5` per direction once every ~35 ticks -> ~70 attempts in 2500 ticks -> ~30% failure).
- **Harness fix (tools/e2e.sh only, no product code):** the bounded wait is 100 rounds (10,000 ticks, ~0.8% failure) instead of 25; the assertion is not weakened.
- **GREEN (run `50422847622`, `ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, branch `15d9bd3`, conclusion `success`):** ladder `running 23 tests` / `test result: ok. 23 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0`; native-build `native-7ec3f5b-653a9839cbb7 built and selected for its instance.` `EXIT:0`; e2e `PASS: no leaf and no log left in the box; the control leaf is still oak_leaves; the waterlogged leaf became water; the unfelled waterlogged control stayed a leaf; the felled slab dropped 7 loot item entities; the console-felled column also decayed; the TNT-felled column also decayed; the fire-burned log also decayed; the piston-pushed log also decayed; the water washed only the torch and left the log and the sealed chain; the wither broke only the log and the sealed chain decayed; the sealed chain beyond the felled column's reach stayed (no self-trigger); the natural leaf decay opened no scan and the log survived` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (natural-decay chain leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`.
- No family RED of its own: this slice adds no assertion (nothing to invert); the inverted SELFTEST leg is the counterfactual and the pin-surface log is the gate evidence.

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b`; `PlayerRef::destroy_block` is the only firing route and deviates (held tool, wear, exhaustion, statistics, player checks) |
| Dead-breaker cancel | expressible (`player(uuid)`, `alive`, the player-break refusal) - next slice, not carried yet |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); exact once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 |
| (all earlier rows) | unchanged, see the tables above |

### Package (unchanged version, hosted)

The hosted workflow built the package twice (`BUILD1_SHA256=BUILD2_SHA256=fea772439517d20d600f82903d0eda88d66ab24bba29eb461ad1dc25950aed63`, `BUILD_CMP=identical`, 34,259 B: the tree's README and the longer fire wait); `cargo horizon-mod check` -> `accelerateddecay 0.2.3 (native-mod, format native-1/7ec3f5b46c…/e59da909…, for 26.3)` `CHECK_EXIT:0`, `Nightly compatibility: portable`, `fits` `7ec3f5b  made for` `FITS_EXIT:0`. `gh-slice.sh mirror` deployed it to the port root and the delivered 0.2.3 archive was then restored from the pre-run backup: **33,678 B, sha256 `c58a9a2cab68d23492049a94718e399e2478042c9657c2507e6412c24e2ba68b`** (the registry's record). The published bytes are immutable and left in place; a tree-only version is not publishable.

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=32 ok=32 missing-exit=0 bad-exit=0`, exit 0 (new logs: `e2e-0.2.3-recheck-gh.log`, `e2e-selftest-0.2.3-recheck-gh.log`; the failed run's log kept as `run-50419738845-fire-flake.log`, not scanned).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision <report-or-notes>` -> ok; `check-skills.py --ci <report-or-notes>` -> ok.
- `verify-sdk-package.py accelerateddecay` -> 12 of 13 checks ok; the one FAIL is `package matches the tree  differs: README.md` (the known drift: the delivered 0.2.3 predates later README edits; the tree now also carries the fire-wait fix). Everything else green, including runtime byte-identity, 23 tests, 0 clippy warnings and the skills gate.

Visual: headless (tools/e2e.sh launches --headless and calls no ctl screenshot), no frames, no visual claim

CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404 for run 50422847622); first tried github -> failed: the fire phase did not burn its log within 2500 ticks (run 50419738845, a measured harness flake, not a family assertion); fallback groundbox

### Cleanup (this slice's artefacts)

Deleted: `/tmp/opencode/accd-recheck-delivered.hmod` (the delivered-package backup, restored unused) and `/tmp/opencode/accd-recheck-notes-draft.md` (superseded draft). The mirrored hosted build under the run dir is evidence and stays. No `ports/accelerateddecay/target` was created (hosted-only runs), no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world in the port tree. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** the dead-breaker cancel (the one half of the "Cancelable per-leaf break event; dead-breaker cancel" row that the pin now expresses). **Exact gap line:** the coverage table's "breaker liveness not carried" (this slice's row: expressible via `PlayersHost::player(uuid)`, `LivingRef::alive` and the dead/absent refusal inside `PlayerRef::destroy_block`). **Tier fit:** `logic` - the same listen hook plus one stored uuid, no new surface. **In-game assertion:** fell a log column, `kill @p` before the one-second delay elapses, then after the wait every ready leaf around the column still reads `minecraft:oak_leaves[distance=7,…]` while the control leaf is untouched - and with the liveness check disabled (RED mutation) the same scene removes the leaves; `SELFTEST=1` inverts the new assertion to `EXIT:1`.

## Slice 2026-12-19 (second) - the dead-breaker cancel (0.2.4, GH-first)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** the dead-breaker cancel (the one half of the "Cancelable per-leaf break event; dead-breaker cancel" row that the pin now expresses). **Exact gap line:** the coverage table's "breaker liveness not carried" (this slice's row: expressible via `PlayersHost::player(uuid)`, `LivingRef::alive` and the dead/absent refusal inside `PlayerRef::destroy_block`). **Tier fit:** `logic` - the same listen hook plus one stored uuid, no new surface. **In-game assertion:** fell a log column, `kill @p` before the one-second delay elapses, then after the wait every ready leaf around the column still reads `minecraft:oak_leaves[distance=7,…]` while the control leaf is untouched - and with the liveness check disabled (RED mutation) the same scene removes the leaves; `SELFTEST=1` inverts the new assertion to `EXIT:1`."
- **Brief vs dispatch:** `var/migration/brief-slice-accelerateddecay-topup.md` (rewritten 2026-12-18) scopes this same dead-breaker family, so brief and notes tail agree.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-19-deadbreaker/pin-surface.log`):**
  - `PlayersHost::player(uuid: u128) -> Option<PlayerRef>` is stamped (`host/players.rs:18`: "Resolve a real online player by UUID ... During a nested player swap, outer players whose records are displaced return None").
  - `LivingRef::alive(host) -> Option<bool>` is stamped (generated `mod_api_generated_host.rs:3201`; `living_alive` -> `living_health` -> `alive_at(health) = health > 0.0`, `native_living_refs.rs:88-90,539-541`).
  - `PlayerRef::uuid() -> u128` and `PlayerRef::entity() -> EntityRef` are inherent (`entity/types.rs:1094-1101`); `LivingHost::living(entity) -> Option<LivingRef>` is stamped (`host/living.rs:15`).
  - `PlayerRef::destroy_block` (generated `:5453`) refuses a dead or absent player (`native_player_break.rs:49-57`: `!native_authoritative() || !native_player_current(player)` -> false). This port's write stays the level path `LevelRef::destroy_block` (generated `:2523`).
  - `PlayerDestroyedBlockEvent` carries only `pos`/`state`/`block_entity`; the acting player comes from `host.players().acting_player()` (`host/services.rs:385`).
  - Upstream drops the pending scan when the breaker is dead or gone: `AcceleratedDecay.java:47-50` (`location.player == null || !location.player.isAlive()`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` (sha256 `808cd7c5…00ac`), 20 entries: classes, mixin configs, an empty lang file - no blocks/items/recipes/loot/data families.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation.
- **Manifest before:** `version = "0.2.3"`, `[native] horizon = 7ec3f5b46c2cd06bff377e8080bffef3e7edff19` - already at the pin, **no recut**; delivered `accelerateddecay.hmod` 33,678 B, sha256 `c58a9a2c…a68b`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = `0.2.3` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `c58a9a2c…a68b`), **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809); `0.2.4` is unused, so this product change takes it.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; `prepare` cut `test/github-actions-accelerateddecay`.
- **Resume-check:** no in-flight work; baseline **23 tests** (19 runtime + 4 glue) and the twelve e2e phases green at 0.2.3.
- **Route:** the RED dispatch printed `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` (run `50427005295`); the GREEN dispatch printed `ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404` (run `50428713737`) - one GitHub dispatch was refused at admission (`ROUTE_ADMISSION ... allowed=no reason=queue-backlog`) and retried after the queue drained.

### Design (measured, not guessed)

- **The breaker's uuid rides the merge.** `Merge.breaker: Option<u128>` and `Removal.breaker` carry it; `player_destroyed_block` opens with `on_log_removed_by_player(..., player.uuid())` (from `acting_player()`), and `block_changed_by` keeps `on_log_removed` (no breaker - the non-player causes have no player to check).
- **The rule is pure:** `runtime::breaker_may_break(breaker, alive)` - no breaker means true; a breaker means only `Some(true)` (alive). `Some(false)` (dead), `None` (player gone, or handle unreadable) refuse.
- **The glue answers liveness:** `breaker_alive(host, breaker)` = `host.player(uuid)?` -> `host.living(player.entity())?` -> `.alive(host)`.
- **The check sits at the write** (`level_tick_post`, beside `confirm_removal`), not at the scan: the engine decides at `ServerTickStart` and the write happens after the level pass, so the player can die in between; `PlayerRef::destroy_block`'s own dead/absent refusal is the pin's statement of the same rule.

### TDD (hosted red -> green)

- **RED (run `50427005295`, `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`, branch `7ec7ab7` = the slice tree with the liveness gate neutralised at the call site - `breaker_may_break(breaker, Some(true))`, the measured value kept alive in `let _measured`):** ladder green (`running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0`); every earlier phase green; the player killed (`{"chat":["Killed Player89699"],"ok":true}`), then all five ready leaves removed -> `FAIL: 5 of 5 ready leaf/leaves were removed although the breaker died before the delay (a dead player still breaks leaves)` + `EXIT:1`. The mutation was reverted; `src/lib.rs` sha256 `3908c8d01e2c2d92f2e95512acb3961aba0a310324fc044477c79d84670a4d75` is the tree the green run used.
- **GREEN (run `50428713737`, `ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, branch `a30786c`, conclusion `success`):** ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0`; native-build `native-7ec3f5b-34a8f16882e7 built and selected for its instance.` `EXIT:0`; the dead-breaker phase reads all five leaves `minecraft:oak_leaves[distance=7,persistent=false,waterlogged=false]` after the scan -> `PASS: …; the dead breaker left every ready leaf standing` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`.
- **First attempt (run `50426141308`, groundbox, failure):** the phase failed before its assertion - `block [420, 150, 0] is 53.7 blocks away, out of reach (5.0)`: the first `tp` only loaded the chunks and the player fell to the terrain while the arena was built above. Fixed in `tools/e2e.sh` with a second `tp` onto the finished floor; the assertion was not weakened. Kept as a measurement.

### Deviations, stated

- The e2e uses **one log**, not a column: each `ctl` call costs ticks and the `/kill` must land inside the 20-tick delay. The family rule (breaker liveness) is identical for one log or a column.
- The liveness check is **per removal at the write**; upstream drops the whole pending scan at the due tick. The visible result is the same (no leaf removed), but a merge whose breaker died may still spend its retry budget until it drains - not observable in the e2e.
- Both `None` answers (the player is gone, or the living handle cannot be read) refuse the write, matching "dead or absent"; a live player always answered `Some(true)` in the green run (the earlier player-break phases passed).
- The RED run neutralises the gate instead of shipping a pre-implementation branch - the established pattern in this port (the ladder stays green, the new in-game assertion is the red).

### Coverage

| Jar family | State |
|---|---|
| Dead-breaker cancel (a player who dies or leaves before the scan) | tested - e2e phase 11 (one felled log, `kill @p` inside the delay, five ready leaves kept at `distance=7`, control intact; red under the neutralised gate) + `breaker_may_break` and the breaker-carry unit tests |
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - unchanged at this pin |
| (all earlier rows) | unchanged, see the tables above |

### Package (duty x2, bumped)

The hosted workflow built the package twice (`package-build.log` / `package-2.log`, `EXIT:0` each, `BUILD_CMP=identical`): **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`**, 8 entries, version inside `0.2.4`, pin `7ec3f5b…`; `cargo horizon-mod check` -> `accelerateddecay 0.2.4 (native-mod, format native-1/7ec3f5b46c…/e59da909…, for 26.3)` `CHECK_EXIT:0`; `fits` -> `7ec3f5b  made for` `FITS_EXIT:0`. `gh-slice.sh mirror` verified it against `package-manifest.txt` and deployed it to the port root (`package-deployed.txt`).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=35 ok=35 missing-exit=0 bad-exit=0`, exit 0 (new logs: `e2e-0.2.4-deadbreaker-gh.log`, `e2e-selftest-0.2.4-deadbreaker-gh.log`, `e2e-red-0.2.4-deadbreaker-gh.log`; the mirrored run dirs stay as raw evidence).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, PASS; `--ci` -> `CI backend line valid`, PASS.
- `verify-sdk-package.py accelerateddecay` -> **18/18 checks ok** (`1/1 package(s) verified`), including `package matches the tree  every packed file is the tree's bytes`, runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits` and the skills gate.

Visual: headless (tools/e2e.sh launches --headless and calls no ctl screenshot), no frames, no visual claim

CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404 for the GREEN run 50428713737; the RED mutation run 50427005295 printed ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried for the acceptance leg

### Cleanup (this slice's artefacts)

Deleted: `ports/accelerateddecay/target` if created, `/tmp/opencode/accd-deadbreaker/` (the delivered-0.2.3 backup, the clean `lib.rs` backup and the branch clone). No `~/.cache/horizon-e2e` export cache was created (hosted runs), no screenshot PNGs, no `Cargo.lock`, no scratch world in the port tree. The mirrored hosted evidence stays; the delivered `.hmod` is the mirrored 0.2.4.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b` - the breaker liveness half of the break-event row is now carried, and the remaining halves are pin-gated: the cancelable per-leaf break event stays `blocked(no-event-only-break-dispatch)` and the once-per-tree `2001` cadence stays blocked by `destroy_block`'s unconditional per-removal event. The next slice is a **pin-gated re-check at the next pin** (upstream is 1,661 commits ahead per the last pin watch), together with the Unknown row's separate scene if a console-free mod-write source is measured. **Exact gap line:** the coverage tables' "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`.
## Slice 2026-12-19 (third) - pin-gated re-check top-up (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b` - the breaker liveness half of the break-event row is now carried, and the remaining halves are pin-gated: the cancelable per-leaf break event stays `blocked(no-event-only-break-dispatch)` and the once-per-tree `2001` cadence stays blocked by `destroy_block`'s unconditional per-removal event. The next slice is a **pin-gated re-check at the next pin** (upstream is 1,661 commits ahead per the last pin watch), together with the Unknown row's separate scene if a console-free mod-write source is measured. **Exact gap line:** the coverage tables' "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, ..."
- **Brief vs pin:** the brief fixes the campaign pin at `7ec3f5b46c2cd06bff377e8080bffef3e7edff19`; no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest), so the re-check is at `7ec3f5b`. `check-pin-updates.py` exit 2: upstream moved **1,662 commits** ahead (`e1cde1fd25fc`) - a repin audit is the orchestrator's next action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-19-topup/pin-surface-recheck.log`):**
  - `break_block` is a **listener** hook (`contract = "cancel"`, `hooks/break_block.rs:19-23`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**, and the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`, one game caller: the player break path at `game.rs:4502`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks (spectator, adventure tool, spawn protection), refused for a dead or absent player (`native_player_break.rs:49-57`).
  - `LevelRef::level_event` **is stamped** (generated host `:2815`; `global_level_event` `:2831`). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:531` -> `destroy_particles` `:545` -> `level_event(2001, ...)`); `Level.remove_block` (`:517-525`) does not.
  - A manual removal route exists in principle (`block_drops` handle `:2719`, `pop_resource` `:2936`, `award_experience` `:2969`, level `game_event` `:2838`), **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness (no `ctl` command reports level events). Switching would trade upstream's loot-modifier path for an unprovable cadence, so the current per-leaf play stays a stated deviation and no product byte changes.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` (sha256 `808cd7c5…00ac`), 20 entries: classes, mixin configs, an empty lang file - no blocks/items/recipes/loot/data families.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0`.
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation.
- **Manifest before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b46c2cd06bff377e8080bffef3e7edff19`; delivered `accelerateddecay.hmod` 35,657 B, sha256 `50347a32…f917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = `0.2.3` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`); **PR #2955 `Update accelerateddecay 0.2.4` is OPEN** (`submit/accelerateddecay-0.2.4`, opened 2026-12-19T02:14:56Z). `0.2.4` is carried by an open PR: this evidence-only slice keeps it and reuses nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; `prepare` re-cut `test/github-actions-accelerateddecay` at `60390a9`.
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue, counted in `src/`) and the full e2e green at 0.2.4 (last hosted green `50428713737`).
- **Route:** the dispatch printed `ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404` (run `50431266265`) after the GitHub backlog refused admission (`queue-backlog`, running 14/20 queued 23 >= 20) and Groundbox came back under its cap (active 9/10).

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert). The pin-surface log is the gate evidence and the run's inverted `SELFTEST=1` leg is the counterfactual.
- **Hosted run `50431266265`** (`backend=groundbox`, conclusion `success`, branch `60390a9`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `native-7ec3f5b-3e58d5093808 built and selected for its instance.` `EXIT:0`; e2e `PASS: no leaf and no log left in the box; the control leaf is still oak_leaves; the waterlogged leaf became water; the unfelled waterlogged control stayed a leaf; the felled slab dropped 10 loot item entities; the console-felled column also decayed; the TNT-felled column also decayed; the fire-burned log also decayed; the piston-pushed log also decayed; the water washed only the torch and left the log and the sealed chain; the wither broke only the log and the sealed chain decayed; the sealed chain beyond the felled column's reach stayed (no self-trigger); the natural leaf decay opened no scan and the log survived; the dead breaker left every ready leaf standing` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`.

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b`; `PlayerRef::destroy_block` is the only firing route and deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### Package (unchanged version, hosted)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the record open PR #2955 carries). The hosted workflow built the package twice: `BUILD1_SHA256=BUILD2_SHA256=046e052a2077ef9d9a32c52c17bb86b8ffd0a26b343d65d059363335aebd04ed`, `BUILD_CMP=identical`, 35,965 B; `cargo horizon-mod check` -> `accelerateddecay 0.2.4 (native-mod, format native-1/7ec3f5b46c…/e59da909…, for 26.3)` `CHECK_EXIT:0`, `fits` `FITS_EXIT:0`. `gh-slice.sh mirror` verified it against `package-manifest.txt` and deployed it to the port root; the delivered 0.2.4 archive was then restored from a pre-run copy: the hosted build differs from it in exactly one entry, `README.md` (the author repo's 4,342 B README vs the port tree's 3,517 B - the known drift). The published bytes are immutable and left in place; a README-only version is not publishable.

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37 ok=37 missing-exit=0 bad-exit=0`, exit 0 (new logs: `e2e-0.2.4-recheck-gh.log`, `e2e-selftest-0.2.4-recheck-gh.log`).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> ok; `check-skills.py --ci ports/accelerateddecay/notes.md` -> ok.
- `verify-sdk-package.py accelerateddecay` -> **18/18 checks ok** (`1/1 package(s) verified`), exit 0: the restored delivered 0.2.4 `50347a32` is verified against its own deployed provenance (run `50428713737`); this run's README-drifted hosted build `046e052a` is reported and ignored as newer mismatching provenance. Runtime byte-identity, 26 tests, 0 clippy warnings and the skills gate are green too.

Visual: headless (tools/e2e.sh launches --headless and calls no ctl screenshot), no frames, no visual claim

CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404); single backend: no other backend tried for the acceptance leg

### Cleanup (this slice's artefacts)

Deleted: `/tmp/opencode/accd-topup/` (the delivered-package backup after restoring it, plus the unpacked comparison trees). No `ports/accelerateddecay/target` was created (hosted-only), no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world in the port tree. The mirrored run evidence stays; the delivered `.hmod` is the restored 0.2.4.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops.

## Slice 2026-12-19 (fourth) - pin-gated re-check top-up 2 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` is the same pin-gated re-check the third 2026-12-19 slice already executed at this pin and tree. Nothing changed since it (pin unchanged, no product byte, no new assertion), so this dispatch re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da909…` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest). `check-pin-updates.py` exit 2: upstream moved **1,663 commits** ahead (`d9b585a84601`) - a repin audit is the orchestrator's next action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-19-topup2/pin-surface-recheck.log`):**
  - `break_block` is a **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19-23`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**. The pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`, its one game caller the player break path `game.rs:4502`, plus its own unit tests). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a dead or absent player (`native_player_break.rs:49-57`).
  - `LevelRef::level_event` and `global_level_event` **are stamped** (generated host `:2815`/`:2831`). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:531` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`); `Level.remove_block` (`:517-525`) does not. A manual route (`block_drops` handle, `pop_resource`, `set_block`, one `level_event`, level `game_event`) is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness (`tools/e2e.sh` launches `--headless`, no `ctl screenshot`, no level-event report). No `level_event` hook exists (`hooks/` has none).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c5…00ac`, 20 entries: classes, mixin configs, an empty lang file - no blocks/items/recipes/loot/data families.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation.
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = `0.2.4` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`); **no open PR** for this id - PR #2955 `Update accelerateddecay 0.2.4` is now **MERGED** (2026-12-19T02:14:56Z; earlier merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`).
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** the identical tree already has a full green hosted acceptance run at this pin - run `50431266265` (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0`; native-build `native-7ec3f5b-3e58d5093808 built and selected for its instance.` `EXIT:0`; e2e `PASS: …; the dead breaker left every ready leaf standing` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. A fourth dispatch of the same bytes cannot change a verdict and would only consume CI capacity.

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| (all earlier rows) | unchanged, see the tables above |

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies.

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> exit 0 (the recorded logs unchanged).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid`, PASS; `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, PASS.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified`, exit 0.

Visual: headless (tools/e2e.sh launches --headless and calls no ctl screenshot), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the latest full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created: the measurement log under `ports/_shared/evidence/accelerateddecay/slice-2026-12-19-topup2/` (evidence, kept). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound, so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit (upstream is 1,663 commits ahead), or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops.

## Slice 2026-12-19 (fifth) - pin-gated re-check top-up 3 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound, so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit (upstream is 1,663 commits ahead), or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` (rewritten 2026-12-18) scopes this same pin-gated re-check the third and fourth 2026-12-19 slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this dispatch re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da909…` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` exit 2: upstream moved **1,663 commits** ahead (`d9b585a84601`) - a repin audit is the orchestrator's next action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-19-topup3/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`hook:break_block` in `surface.json`; `contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19-23`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a dead or absent player (`native_player_break.rs:49-57`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (the hooks list has no such entry; `hooks/` has none). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:531` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route (`block_drops` handle, `pop_resource`, `set_block`, one `level_event`, level `game_event`) is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`) while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness (`tools/e2e.sh:155` launches `--headless`, no `ctl screenshot`, no level-event report in `horizon-ctl-commands.md`). No product byte changes.
  - Breaker liveness (already carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `PlayerRef::uuid`/`entity` (inherent). Re-measured present.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries: classes, mixin configs, an empty lang file - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation.
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = `0.2.4` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`); **no open PR** - #2955 (`Update accelerateddecay 0.2.4`) is MERGED (2026-12-19T02:14:56Z; earlier merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`).
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `native-7ec3f5b-3e58d5093808 built and selected for its instance.` `EXIT:0`; e2e `PASS: …; the dead breaker left every ready leaf standing` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of `src/lib.rs`, `src/runtime.rs`, `README.md`, `horizon-mod.toml`, `Cargo.toml`, `LICENSE` and `LICENSE-NOTICE.md` all predate that run (only `notes.md`, not a packed input, is newer - recorded in the log). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py` re-reads the deployed provenance and the tree (below).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0 (no new e2e log: no run this slice).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, PASS; `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, PASS (this section's own lines also validate in isolation).
- `verify-sdk-package.py accelerateddecay` -> **18/18 checks ok** (`1/1 package(s) verified`), exit 0: delivered 0.2.4 `50347a32…f917` verified against its deployed provenance (run `50428713737`), runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate; the newer README-drifted hosted build `046e052a…` (run `50431266265`) is reported and ignored as mismatching provenance.

Visual: headless (tools/e2e.sh launches --headless and calls no ctl screenshot), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the latest full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement log under `ports/_shared/evidence/accelerateddecay/slice-2026-12-19-topup3/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound, so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit (upstream is 1,663 commits ahead), or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops.

## Slice 2026-12-21 - pin-gated re-check top-up 4 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound, so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit (upstream is 1,663 commits ahead), or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` (rewritten 2026-12-18) scopes this same pin-gated re-check that the third, fourth and fifth 2026-12-19 slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this dispatch re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da909…` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** the first `check-pin-updates.py` call timed out at 120 s (`PINWATCH_EXIT:124`, network); the retry answered `PINWATCH_EXIT:2`: upstream **1,816 commits ahead** (`2588fa0afe4f`, mixins latest `4b21053b4915`), hook/worldgen files changed - a repin audit is the orchestrator's next action, not this slice's (the brief fixes this slice at `7ec3f5b`).
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-21-topup/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19,21`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a dead or absent player.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook**. `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:531` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`) while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `PlayerRef::uuid`/`entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries: classes, mixin configs, an empty lang file - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = `0.2.4` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`); **no open PR** - #2955 (`Update accelerateddecay 0.2.4`) is MERGED (2026-12-19T02:14:56Z; earlier merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`). No other live session owns this port (HANDOVER/NEXT record only this filler dispatch).
- **Harness inspection (owner's screenshot ruling, before any edit):** `ports/accelerateddecay/tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep empty); it launches `--headless` (lines 154-155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, 7m13s, createdAt 2026-12-19T02:23:10Z, head `60390a9`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `native-7ec3f5b-3e58d5093808 built and selected for its instance.` `EXIT:0`; e2e `PASS: …; the dead breaker left every ready leaf standing` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs`, `src/runtime.rs`, `README.md`, `horizon-mod.toml`, `Cargo.toml`, `LICENSE`, `LICENSE-NOTICE.md`, `tools/e2e.sh`) predate that run (only `notes.md`, not a packed input, is newer) - recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-21-topup/no-packed-input-changed.log`. A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py` re-reads the deployed provenance and the tree (below).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0 (no new e2e log: no run this slice).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> PASS; `check-skills.py --ci ports/accelerateddecay/notes.md` -> PASS.
- `verify-sdk-package.py accelerateddecay` -> 18/18 checks ok (`1/1 package(s) verified`), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-21-topup/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound, so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops.

## Slice 2026-12-22 - pin-gated re-check top-up 5 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` (rewritten 2026-12-18) scopes this same pin-gated re-check that the third, fourth and fifth 2026-12-19 slices and the 2026-12-21 slice already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this dispatch re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` timed out twice on the network (`PINWATCH_EXIT:124` at 110 s and 170 s) - recorded as an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19,21`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a dead or absent player (`native_player_break.rs:49-57`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook**. `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `PlayerRef::uuid` (`entity/types.rs:1098`, generated host `:4510`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries: classes, mixin configs, an empty lang file - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = `0.2.4` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`); **no open PR** - #2955 (`Update accelerateddecay 0.2.4`) is MERGED (2026-12-19T02:14:56Z; earlier merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `ports/accelerateddecay/tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep empty); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `native-7ec3f5b-3e58d5093808 built and selected for its instance.` `EXIT:0`; e2e `PASS: …; the dead breaker left every ready leaf standing` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; recorded in the pin-surface log). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py` re-reads the deployed provenance and the tree (below).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0 (no new e2e log: no run this slice).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0; `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0 (both re-run green on the final file).
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0. `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`: the harness has no screenshot call; `NO-SHOTS`: green in-game logs with no shots-manifest): both are inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement log under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (second) - pin-gated re-check top-up 6 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` (rewritten 2026-12-18) scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth) and the 2026-12-21 and 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this dispatch re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` timed out on the network (`PINWATCH_EXIT:124` at 70 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup6/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19,21`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a dead or absent player (`native_player_break.rs:55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook**. `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `PlayerRef::uuid` (`entity/types.rs:1098`, generated host `:4510`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries: classes, mixin configs, an empty lang file - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = `0.2.4` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`); **no open PR** - #2955 (`Update accelerateddecay 0.2.4`) is MERGED (2026-12-19T02:14:56Z; earlier merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `ports/accelerateddecay/tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep empty); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `native-7ec3f5b-3e58d5093808 built and selected for its instance.` `EXIT:0`; e2e `PASS: …; the dead breaker left every ready leaf standing` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer - recorded in the pin-surface log). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py` re-reads the deployed provenance and the tree (below).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0 (no new e2e log: no run this slice).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0; `check-skills.py --vision var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, `SKILLS GATE: PASS`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0. `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`: the harness has no screenshot call; `NO-SHOTS`: green in-game logs with no shots-manifest): both are inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS` (boot + superpowers + Beautiful Rust + SKILLS header + GH-primary + hosted-only), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement log under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup6/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (third) - pin-gated re-check top-up 7 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` (rewritten 2026-12-18) scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth) and the 2026-12-21 and 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this dispatch re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` timed out on the network (`PINWATCH_EXIT:124` at 180 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup7/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19,21`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a dead or absent player (`native_player_break.rs:55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook**. `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`, generated host `:1275`/`:4510`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (classes, mixin configs, an empty lang file), no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` carries the `[[versions]]` records 0.2.4, 0.2.3, 0.2.2, 0.2.1 (head = 0.2.4, ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`); **no open PR** - #2955 (`Update accelerateddecay 0.2.4`) is MERGED (measured now: mergedAt 2026-12-19T02:19:22Z; earlier merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `ports/accelerateddecay/tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep empty); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer - recorded in the pin-surface log). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py` re-reads the deployed provenance and the tree (below).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0 (no new e2e log: no run this slice).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0; `check-skills.py --vision var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0. `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`: the harness has no screenshot call; `NO-SHOTS`: green in-game logs with no shots-manifest): both are inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS` (boot + superpowers + Beautiful Rust + SKILLS header + GH-primary + hosted-only), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement log under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup7/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (fourth) - pin-gated re-check top-up 8 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` (rewritten 2026-12-18) scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth) and the 2026-12-21/2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this dispatch re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` timed out on the network (`PINWATCH_EXIT:124` at 70 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup8/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19,21`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a dead or absent player (`native_player_break.rs:55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook**. `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`, generated host `:1275`/`:4510`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` carries the `[[versions]]` records 0.2.4, 0.2.3, 0.2.2, 0.2.1 (head = 0.2.4, ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`); **no open PR** - #2955 (`Update accelerateddecay 0.2.4`) is MERGED (measured now: mergedAt 2026-12-19T02:19:22Z; earlier merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `ports/accelerateddecay/tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 8) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer - recorded in the pin-surface log). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py` re-reads the deployed provenance and the tree (below).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0 (no new e2e log: no run this slice).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0. `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`: the harness has no screenshot call; `NO-SHOTS`: green in-game logs with no shots-manifest): both are inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS` (boot + superpowers + Beautiful Rust + SKILLS header + GH-primary + hosted-only), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement log under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup8/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (fifth) - pin-gated re-check top-up 9 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth) and the 2026-12-21/2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 150 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup9/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19,21`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a dead or absent player (`native_player_break.rs:55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (854 hooks in `surface.json`, none for a level event). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`, generated host `:1275`/`:4510`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` carries the `[[versions]]` records 0.2.4, 0.2.3, 0.2.2, 0.2.1 (head = 0.2.4, ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`); **no open PR** - #2955 (`Update accelerateddecay 0.2.4`) is MERGED (2026-12-19T02:14:56Z; earlier merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `ports/accelerateddecay/tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 9) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer - recorded in the pin-surface log). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py` re-reads the deployed provenance and the tree (below).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0 (no new e2e log: no run this slice).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0. `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`: the harness has no screenshot call; `NO-SHOTS`: green in-game logs with no shots-manifest): both are inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS` (boot + superpowers + Beautiful Rust + SKILLS header + GH-primary + hosted-only), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement log under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup9/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (sixth) - pin-gated re-check top-up 10 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth) and the 2026-12-21/2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run; `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` is green (`SKILLS GATE: PASS`, exit 0).
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 150 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup10/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19,21`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a dead or absent player (`native_player_break.rs:55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (854 hooks in `surface.json`, none for a level event). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` carries the `[[versions]]` records 0.2.4, 0.2.3, 0.2.2, 0.2.1 (head = 0.2.4, ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`); **no open PR** - #2955 (`Update accelerateddecay 0.2.4`) is MERGED (2026-12-19T02:14:56Z; earlier merged #2615 (0.2.3), #2417 (0.2.2), #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-checked now: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `ports/accelerateddecay/tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 10) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-checked now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer - recorded in the pin-surface log). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py` re-read the deployed provenance and the tree (below).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0 (no new e2e log: no run this slice).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0. `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`: the harness has no screenshot call; `NO-SHOTS`: green in-game logs with no shots-manifest): both are inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement log under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup10/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (seventh) - pin-gated re-check top-up 11 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run; `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` is green (`SKILLS GATE: PASS`, exit 0).
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 100 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup11/pin-surface-recheck.log`; the generated `mod_api_generated.rs`/`mod_api_generated_host.rs` are OUT_DIR build artifacts of the pin checkout, their exact path in the log):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19,21`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player (`native_player_break.rs:55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`), but there is **no `level_event` hook** (854 hooks in `surface.json`, none for a level event; `hooks/` has no such file). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` carries the `[[versions]]` records 0.2.4, 0.2.3, 0.2.2, 0.2.1 (head = 0.2.4, ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 MERGED, #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `ports/accelerateddecay/tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 11) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-checked now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py` re-read the deployed provenance and the tree (below).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0 (no new e2e log: no run this slice).
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0. `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`: the harness has no screenshot call; `NO-SHOTS`: green in-game logs with no shots-manifest): both are inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS` (boot + superpowers + Beautiful Rust + SKILLS header + GH-primary + hosted-only), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement log under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup11/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (eighth) - pin-gated re-check top-up 12 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 90 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup12/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19,21`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player (`native_player_break.rs:55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640` (`level_level_event`)/`:1657` (`level_global_level_event`)), but there is **no `level_event` hook** (854 hooks in `surface.json`, none for a level event). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` carries the `[[versions]]` records 0.2.4, 0.2.3, 0.2.2, 0.2.1 (head = 0.2.4, ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 MERGED, #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `ports/accelerateddecay/tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 12) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer - recorded in the pin-surface log). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py` re-reads the deployed provenance and the tree.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup12/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Slice 2026-12-22 (ninth) - pin-gated re-check top-up 13 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 45 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup13/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player (`native_player_break.rs`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640` (`level_level_event`)/`:1657` (`level_global_level_event`)), but there is **no `level_event` hook** (854 hooks in `surface.json`, none for a level event). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` carries the `[[versions]]` records 0.2.4, 0.2.3, 0.2.2, 0.2.1 (head = 0.2.4, ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 MERGED, #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z).
- **Harness inspection (owner's screenshot ruling, before any edit):** `ports/accelerateddecay/tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 13) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer - recorded in the pin-surface log). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py` re-reads the deployed provenance and the tree (18/18 checks ok, exit 0).

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup13/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (tenth) - pin-gated re-check top-up 14 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 45 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup14/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs`; surface.json 854 hooks). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player (`native_player_break.rs`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (surface.json: zero entries). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` carries the `[[versions]]` records 0.2.4, 0.2.3, 0.2.2, 0.2.1 (head = 0.2.4, ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 MERGED, #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 14) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate (see the report): all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py` re-reads the deployed provenance and the tree (18/18 checks ok, exit 0).

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup14/` (evidence). Deleted: `/tmp/opencode/accd-topup14/` (the probe script) after the log was written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (eleventh) - pin-gated re-check top-up 15 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices, the 2026-12-21 slice and the 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 45 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup15/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs`; surface.json 854 hooks). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player (`native_player_break.rs`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (surface.json: zero entries). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` carries the `[[versions]]` records 0.2.4, 0.2.3, 0.2.2, 0.2.1 (head = 0.2.4, ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 MERGED 2026-12-19T02:19:22Z, #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 15) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate (see the report): all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py` re-reads the deployed provenance and the tree (18/18 checks ok, exit 0).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement log under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup15/` (evidence). Deleted: `/tmp/opencode/accd-topup15/` (the probe script and the pin-watch log) after the logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (twelfth) - pin-gated re-check top-up 16 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 60 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup16/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`hook:break_block` in `surface.json` (854 hooks, 1 entry), `contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19,21`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player (`native_player_break.rs`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (`surface.json`: 0 entries of 854). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent, `entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` carries the `[[versions]]` records 0.2.4, 0.2.3, 0.2.2, 0.2.1 (head = 0.2.4, ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 MERGED 2026-12-19T02:14:56Z, #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 16) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate (see the report): all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (log `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup16/baseline-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision <report-or-notes>` -> `Visual line valid (mod=accelerateddecay)`, exit 0.
- `check-skills.py --ci <report-or-notes>` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup16/` (evidence). Deleted: `/tmp/opencode/accd-topup16/` (the probe script) after the logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Slice 2026-12-22 (thirteenth) - pin-gated re-check top-up 17 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 60 s) - an environment fact; a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup17/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`hook:break_block` in `surface.json` (854 hooks, 1 entry), `contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19,21`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the SDK api-source: "no non-generated occurrence"); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (`surface.json`: 0 entries of 854). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`) while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 MERGED, measured now mergedAt 2026-12-19T02:19:22Z; #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 17) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (log `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup17/baseline-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup17/` (evidence). Deleted: `/tmp/opencode/accd-topup17/` (the probe script) after the log was written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (fourteenth) - pin-gated re-check top-up 18 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 60 s) - an environment fact; a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup18/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`hook:break_block` in `surface.json` (854 hooks, 1 entry), `contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19,21`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the SDK api-source: "no non-generated occurrence"); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (`surface.json`: 0 entries of 854). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`) while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 MERGED, measured now mergedAt 2026-12-19T02:19:22Z; #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 18) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (log `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup18/baseline-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup18/` (evidence). Deleted: `/tmp/opencode/accd-topup18/` (the probe script) after the logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (fifteenth) - pin-gated re-check top-up 19 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 60 s) - an environment fact; a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup19/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`hook:break_block`, 1 entry of 854 hooks, `contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19-23`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the SDK api-source: no non-generated occurrence); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (`surface.json`: 0 entries of 854). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent, `entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 MERGED, measured now mergedAt 2026-12-19T02:19:22Z; #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z; its mirrored evidence dir re-read: ladder/e2e jobs success). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 19) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view` and its mirrored evidence): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `native-7ec3f5b-3e58d5093808 built and selected for its instance.` `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (log `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup19/baseline-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup19/` (evidence). Deleted: `/tmp/opencode/accd-topup19/` (the probe script) after the logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (sixteenth) - pin-gated re-check top-up 20 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 150 s) - an environment fact; a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup20/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`hook:break_block`, 1 entry of 854 hooks, `contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19-23`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the SDK api-source: no non-generated occurrence); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (`surface.json`: 0 entries of 854). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent, `entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 MERGED, measured now mergedAt 2026-12-19T02:19:22Z; #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z; its mirrored evidence dir re-read). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 20) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view` and its mirrored evidence): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `native-7ec3f5b-3e58d5093808 built and selected for its instance.` `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (logs `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup20/baseline-gates.log` and `final-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup20/` (evidence). Deleted: `/tmp/opencode/accd-topup20/` (the probe script) after the logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (seventeenth) - pin-gated re-check top-up 21 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to sixteenth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 60 s) - an environment fact; a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup21/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:28-34`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the SDK api-source: "(no non-generated occurrence)"); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (`surface.json`: 0 of 854 hooks). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`) while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent, `entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 `Update accelerateddecay 0.2.4` MERGED 2026-12-19T02:14:56Z; #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 21) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `native-7ec3f5b-3e58d5093808 built and selected for its instance.` `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree.

### Gates on the final state (log `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup21/baseline-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0; `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0; `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup21/` (evidence). Deleted: `/tmp/opencode/accd-topup21/` (the probe script) after the logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (eighteenth) - pin-gated re-check top-up 22 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to seventeenth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest; the other checkouts are 11cd443, 1d63e0a, 41f822b, 83ad384f plus the mixins/nightly dirs).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 90 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup22/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player (`native_player_break.rs:55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (`surface.json`: 0 of 854 hooks). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`) while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`, generated host `:4510`) and `PlayerRef::entity` (inherent, `entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED 2026-12-19T02:14:56Z, earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue `#[test]` attributes in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 22) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `native-7ec3f5b-3e58d5093808 built and selected for its instance.` `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree.

### Gates on the final state (log `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup22/baseline-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0; `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0; `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup22/` (evidence). Deleted: `/tmp/opencode/accd-topup22/` (the probe script) after the logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (nineteenth) - pin-gated re-check top-up 23 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to eighteenth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 60 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup23/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:17-23`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player (`native_player_break.rs:55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (`surface.json`: 0 of 854 hooks). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`) while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent, `entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED 2026-12-19T02:14:56Z, earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 23) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `native-7ec3f5b-3e58d5093808 built and selected for its instance.` `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (log `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup23/baseline-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup23/` (evidence). Deleted: `/tmp/opencode/accd-topup23/` (the probe script) after the logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (twentieth) - pin-gated re-check top-up 24 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to twenty-third) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 60 s) - an environment fact; a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup24/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`surface.json`: `hook:break_block` among **854 hooks**, `contract = "cancel"`, `counterparts.neoforge = ["BreakBlockEvent"]`, engine target `horizon_client::game::native_hooks::base::Game::native_break_block`; declaration `hooks/break_block.rs:30`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: none); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`host/levels.rs:1640`/`:1657` as `level_level_event`/`level_global_level_event`; generated host `:2815`/`:2831`), but there is **no `level_event` hook** (`surface.json`: 0 of 854 hooks). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:178-180`) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 `Update accelerateddecay 0.2.4` MERGED 2026-12-19T02:14:56Z; #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 24) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (logs `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup24/baseline-gates.log` and `final-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup24/` (evidence). Deleted: `/tmp/opencode/accd-topup24/` (the probe script) after the logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (twenty-first) - pin-gated re-check top-up 25 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to twenty-fourth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 150 s) - an environment fact; a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup25/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`surface.json`: `hook:break_block` among **854 hooks**, `contract = "cancel"`, `counterparts.neoforge = ["BreakBlockEvent"]`, engine target `horizon_client::game::native_hooks::base::Game::native_break_block`; declaration `hooks/break_block.rs:30`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: none); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`host/levels.rs:1640`/`:1657` as `level_level_event`/`level_global_level_event`; generated host `:2815`/`:2831`), but there is **no `level_event` hook** (`surface.json`: 0 of 854 hooks). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 `Update accelerateddecay 0.2.4` MERGED 2026-12-19T02:14:56Z; #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 25) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (logs `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup25/baseline-gates.log` and `final-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup25/` (evidence). Deleted: `/tmp/opencode/accd-topup25/` (the probe script and its scratch logs) after the logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (twenty-second) - pin-gated re-check top-up 26 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to twenty-fifth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 26) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 60 s) - an environment fact; a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup26/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`surface.json`: `hook:break_block`, 1 entry of **854 hooks**, `contract = "cancel"`, `neoforge = "BreakBlockEvent"`, declaration `hooks/break_block.rs:19-23`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`host/levels.rs:1640`/`:1657` as `level_level_event`/`level_global_level_event`; generated host `:2815`/`:2831`), but there is **no `level_event` hook** (`surface.json`: 0 of 854 hooks). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED 2026-12-19T02:14:56Z, earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view --repo AdLf0208/accelerated_decay`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). No other live session owns this port (HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 26) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (logs `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup26/baseline-gates.log` and `final-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `CI backend line valid`, exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup26/` (evidence). Deleted: `/tmp/opencode/accd-topup26/` (scratch logs) after the evidence logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (twenty-third) - pin-gated re-check top-up 27 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to twenty-sixth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 27) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:0` (pin current, no newer commit reported) - this run answered instead of timing out as the earlier network-bound probes did.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup27/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`surface.json`: `hook:break_block`, 1 entry of **854 hooks**, `contract = "cancel"`, `neoforge = "BreakBlockEvent"`; declaration `hooks/break_block.rs` with `#[hook(side = "server", contract = "cancel", out = "canceled", neoforge = "BreakBlockEvent")]`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0 lines); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`horizon-mod-vocab/src/host/levels.rs:1640`/`:1657` as `level_level_event`/`level_global_level_event`; generated host `:2815`/`:2831`), but there is **no `level_event` hook** (`surface.json`: 0 of 854 hooks). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` (blob sha `c08d2fcc…`) head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED 2026-12-19T02:14:56Z, earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view --repo AdLf0208/accelerated_decay`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). No other live session owns this port (the only accelerateddecay-titled active session is this one, `ses_d63b1499effeEbXi3lMUOTOtmX` = `$OPENCODE_SESSION_ID`; HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 27) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (logs `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup27/baseline-gates.log` and `final-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `CI backend line valid`, exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup27/` (evidence). Deleted: `/tmp/opencode/accd-topup27/` (scratch logs) after the evidence logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (twenty-fourth) - pin-gated re-check top-up 28 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to twenty-seventh) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 28) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` timed out on the network twice (`PINWATCH_EXIT:124` at 110 s and 160 s) - an environment fact. The last pass that answered (top-up 27) reported `PINWATCH_EXIT:0` (pin current); the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup28/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`surface.json`: `hook:break_block`, 1 entry of **854 hooks**, `contract = "cancel"`; declaration `hooks/break_block.rs` with `#[hook(side = "server", contract = "cancel", out = "canceled", neoforge = "BreakBlockEvent")]`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0 lines); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`horizon-mod-vocab/src/host/levels.rs:1640`/`:1657` as `level_level_event`/`level_global_level_event`; generated host `:2815`/`:2831`), but there is **no `level_event` hook** (`surface.json`: 0 of 854 hooks). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523`.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED 2026-12-19T02:14:56Z, earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view --repo AdLf0208/accelerated_decay`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). No other live session owns this port (the only accelerateddecay-titled active session is this one, `ses_d63a8c45effeUgj2WJqZSN5wFm` = `$OPENCODE_SESSION_ID`; HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 28) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup28/baseline-gates.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (logs `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup28/baseline-gates.log` and `final-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1, `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest) - both inherited: all 37 logs predate the 2026-12-19 ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `CI backend line valid`, exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup28/` (evidence). Deleted: `/tmp/opencode/topup28-precheck.log` (gate output, captured in the evidence log) - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.
## Slice 2026-12-22 (twenty-fifth) - pin-gated re-check top-up 29 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to twenty-eighth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 29) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` timed out on the network (`PINWATCH_EXIT:124` at 150 s) - an environment fact. The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup29/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`surface.json`: `hook:break_block`, 1 of **854 hooks**; declaration `hooks/break_block.rs:18-21` with `side = "server"`, `contract = "cancel"`, `out = "canceled"`, `neoforge = "BreakBlockEvent"`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0 lines); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player (`native_player_break.rs:49,55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`horizon-mod-vocab/src/host/levels.rs:1640`/`:1657` as `level_level_event`/`level_global_level_event`; generated host `:2815`/`:2831`), but there is **no `level_event` hook** (`surface.json`: 0 of 854; no hook file matches). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`, generated host `:1275`/`:4510`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`; trait `host/levels.rs:1182`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED 2026-12-19T02:14:56Z, earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). No other live session owns this port (no other accelerateddecay-titled active session; HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 29) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup29/no-packed-input-changed.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (logs `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup29/{baseline,final}-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `CI backend line valid`, exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup29/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.
## Slice 2026-12-22 (twenty-sixth) - pin-gated re-check top-up 30 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to twenty-ninth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 30) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` timed out on the network (`PINWATCH_EXIT:124` at 150 s) - an environment fact. The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup30/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (`surface.json`: `hook:break_block`, 1 of **854 hooks**; declaration `hooks/break_block.rs:18-21` with `side = "server"`, `contract = "cancel"`, `out = "canceled"`, `neoforge = "BreakBlockEvent"`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0 lines); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player (`native_player_break.rs:49,55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`horizon-mod-vocab/src/host/levels.rs:1640`/`:1657` as `level_level_event`/`level_global_level_event`; generated host `:2815`/`:2831`), but there is **no `level_event` hook** (`surface.json`: 0 of 854; no hook file matches). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`, generated host `:1275`/`:4510`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`; trait `host/levels.rs:1182`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED 2026-12-19T02:14:56Z, earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). No other live session owns this port (no other accelerateddecay-titled active session; HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 30) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup30/last-acceptance-run.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (logs `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup30/{baseline,final}-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `CI backend line valid`, exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup30/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (twenty-seventh) - pin-gated re-check top-up 31 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to thirtieth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 31) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` timed out on the network (`PINWATCH_EXIT:124` at 90 s) - an environment fact. The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup31/pin-surface-recheck.log`):**
  - `break_block` is a stamped **listener** hook (854 top-level hook names in `surface.json`, `hook:break_block` one of them; declaration `hooks/break_block.rs:18-21` with `side = "server"`, `contract = "cancel"`, `out = "canceled"`, `neoforge = "BreakBlockEvent"`). `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0 non-generated lines); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs` and a doc-comment mention in `native_server.rs:1858`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player (`native_player_break.rs:49,55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`horizon-mod-vocab/src/host/levels.rs:1640`/`:1657` as `level_level_event`/`level_global_level_event`; generated host `:2815`/`:2831`), but there is **no `level_event` hook** (0 of the 854). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`, generated host `:1275`/`:4510`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`; trait `host/levels.rs:1182`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED 2026-12-19T02:14:56Z, earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). No other live session owns this port (only this session's title names accelerateddecay in `/api/session`; HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 31) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup31/pin-surface-recheck.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (logs `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup31/{baseline,final}-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `CI backend line valid`, exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup31/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (twenty-eighth) - pin-gated re-check top-up 32 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to thirty-first) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 32) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` timed out on the network (`PINWATCH_EXIT:124`, 100 s) - an environment fact. The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup32/pin-surface-recheck.log`):**
  - `surface.json`: 854 hooks, 244 traits, 2,031 handles, 1,934 types, 70 functions; `hook:break_block` present, **no** `level_event` hook (0), and the only destroy-block hook is `hook:living_destroy_block`.
  - `break_block` is a stamped **listener** hook: declaration `hooks/break_block.rs:18-21` with `side = "server"`, `contract = "cancel"`, `out = "canceled"`, `neoforge = "BreakBlockEvent"`. `dispatch_break_block` exists only in generated code (`horizon-mod-vocab/generated/mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0 non-generated lines); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs` and a doc-comment mention in `native_server.rs:1858`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`, trait `host/players.rs:1640`), a **full player break**: it runs `ServerPlayerGameMode.destroyBlock` as the player (drops, tool, wear, statistics) and refuses a non-authoritative server or a non-current player (`native_player_break.rs:55`), and nested breaks past its limit.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`horizon-mod-vocab/src/host/levels.rs:1640`/`:1657`; generated host `:2815`/`:2831`), but there is **no `level_event` hook**. `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460-1461`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`, generated host `:1275`/`:4510`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`; trait `host/levels.rs:1182`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917` (version inside the archive matches).
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED 2026-12-19T02:14:56Z, earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). No other live session owns this port (of the accelerateddecay-titled sessions in `/api/session`, only this one is active: `ses_d637e9cb3ffeJEcLHBpKu3zzML` = `$OPENCODE_SESSION_ID`; HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 32) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup32/resume-check.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state (logs `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup32/{baseline,final}-gates.log`)

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` (and on `var/migration/slice-accelerateddecay-topup.md`) -> `CI backend line valid`, exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup32/` (evidence). Deleted: `/tmp/opencode/accd-topup32/` (session-list scratch) - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (twenty-ninth) - pin-gated re-check top-up 33 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to thirty-second) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 33) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` timed out on the network (`PINWATCH_EXIT:124`, 120 s) - an environment fact. The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup33/pin-surface-recheck.log`):**
  - `surface.json`: 854 hooks, 244 traits, 2,031 handles, 1,934 types, 70 functions; `hook:break_block` present, **no** `level_event` hook (0).
  - `break_block` is a stamped **listener** hook: declaration `hooks/break_block.rs:4-22` with `side = "server"`, `contract = "cancel"`, `out = "canceled"`, `neoforge = "BreakBlockEvent"` (attribute lines 18-21). `dispatch_break_block` exists only in generated code (`horizon-mod-vocab/generated/mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0 non-generated lines); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs:153,158,169` and a doc-comment mention in `native_server.rs:1858`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative server or a non-current player (`native_player_break.rs:49,55`), and past its nested-break limit.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (trait `host/levels.rs:1640` `level_level_event` / `:1657` `level_global_level_event`; generated host `:2815`/`:2831`), but there is **no `level_event` hook**. `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517-525`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460-1461`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917` (version inside the archive matches).
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED 2026-12-19T02:14:56Z, earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). No other live session owns this port (the only accelerateddecay-titled session in `/api/session` is this one, `$OPENCODE_SESSION_ID`; HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 33) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup33/resume-check.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision` on this file and on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci` on this file and on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- Logs: `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup33/{gate,jar-and-pin,registry-state,session-check,pin-watch,pin-surface-recheck,resume-check,baseline-gates,final-gates}.log`.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup33/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (thirtieth) - pin-gated re-check top-up 34 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to thirty-third) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 34) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` timed out on the network (`PINWATCH_EXIT:124`, 100 s) - an environment fact. The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup34/pin-surface-recheck.log`):**
  - `surface.json`: 854 hooks, 244 traits, 2,031 handles, 1,934 types, 70 functions; `hook:break_block` present, **no** `level_event` hook (0).
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `fn break_block()` in its hook module). `dispatch_break_block` exists only in generated code (`horizon-mod-vocab/generated/mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0 non-generated lines); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs:153,158,169`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`host/levels.rs:1640` `level_level_event` / `:1657` `level_global_level_event`; generated host `:2815`/`:2831`), but there is **no `level_event` hook**. `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460-1461`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917` (version inside the archive matches).
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED 2026-12-19T02:14:56Z, earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). No other live session owns this port (the only accelerateddecay-titled session in `/api/session` is this one, `ses_d636d36a5ffeYKFuZWFe0uTKd9` = `$OPENCODE_SESSION_ID`; HANDOVER/NEXT record only historical mentions).
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 34) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup34/resume-check.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log, so the non-`--shots` gate applies.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision` on this file and on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci` on this file and on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- Logs: `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup34/` (`gate.log`, `jar-and-pin.log`, `registry-state.log`, `session-check.log`, `pin-watch.log`, `pin-surface-recheck.log`, `resume-check.log`, `baseline-gates.log`, `final-gates.log`).

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup34/` (evidence). Deleted: `/tmp/opencode/accd-topup34/` (scratch) after the evidence logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (thirty-first) - pin-gated re-check top-up 35 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to thirty-fourth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 35) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest of its eight pin checkouts).
- **Pin watch:** `check-pin-updates.py` timed out on the network (`PINWATCH_EXIT:124`, 90 s) - an environment fact. The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup35/pin-surface-recheck.log`):**
  - `surface.json`: 854 hooks, 244 traits, 2,031 handles, 1,934 types, 70 functions; `hook:break_block` present, **no** `level_event` hook (0).
  - `break_block` is a stamped **listener** hook (`fn break_block()` in its hook module, `hooks/break_block.rs:23`). `dispatch_break_block` exists only in generated code (`horizon-mod-vocab/generated/mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0 non-generated lines); the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs:153,158,169`; one doc mention at `native_server.rs:1858`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`host/levels.rs:1640` `level_level_event` / `:1657` `level_global_level_event`; generated host `:2815`/`:2831`), but there is **no `level_event` hook**. `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460-1461`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917` (the registry's record on main matches).
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED, earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). No other live session owns this port: the full `/api/session` list has two accelerateddecay-titled sessions - this one (`ses_d6362947fffeEiFJsZWrqjrCU0` = `$OPENCODE_SESSION_ID`) and top-up 34's (`ses_d636d36a5ffeYKFuZWFe0uTKd9`), which is not in `/api/session/active`; HANDOVER/NEXT record only historical mentions.
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 35) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup35/resume-check.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, `checked=1 problems=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS` (boot + superpowers + Beautiful Rust + SKILLS header + GH-primary + hosted-only), exit 0.
- Logs: `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup35/` (`gate.log`, `jar-and-pin.log`, `registry-state.log`, `session-check.log`, `pin-watch.log`, `pin-surface-recheck.log`, `resume-check.log`, `baseline-gates.log`, `final-gates-1.log`, `final-gates-2.log`, `final-gates-3.log`, `final-gates-4.log`).

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup35/` (evidence). Deleted: `/tmp/opencode/accd-topup35/` (scratch) after the evidence logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Slice 2026-12-22 (thirty-second) - pin-gated re-check top-up 36 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/none (no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to thirty-fifth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 36) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest of its eight pin checkouts).
- **Pin watch:** `check-pin-updates.py` timed out on the network (`PINWATCH_EXIT:124`, 200 s) - an environment fact. The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup36/pin-surface-recheck.log`):**
  - `surface.json`: 854 hooks, 244 traits, 2,031 handles, 1,934 types, 70 functions; `hook:break_block` present, **no** `level_event` hook (0).
  - `break_block` is a stamped **listener** hook (`contract = "cancel"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs:19-23`). `dispatch_break_block` exists only in generated code (`horizon-mod-vocab/generated/mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0 non-generated lines); the pin's `native_break_block` is `pub(in crate::game)` (`crates/horizon-client/src/game/native_hooks/base.rs:3559`) and its only game caller is the player break path (`crates/horizon-client/src/game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs:153,158,169`; one doc mention at `native_server.rs:1858`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`host/levels.rs:1640` `level_level_event` / `:1657` `level_global_level_event`; generated host `:2815`/`:2831`), but there is **no `level_event` hook**. `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460-1461`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (inherent) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (4 classes, 16,211 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917` (the registry's record on main matches).
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED 2026-12-19T02:14:56Z, earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). No other live session owns this port: the active-session list holds no other accelerateddecay-titled session (this one is `ses_d6356d5bcf…`); HANDOVER/NEXT record only historical mentions.
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 36) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt 2026-12-19T02:23:10Z, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup36/resume-check.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> exit 0 (`... notes, shots`).
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid (mod=accelerateddecay)`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0; on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS` (boot + superpowers + Beautiful Rust + SKILLS header + GH-primary + hosted-only), exit 0.
- Logs: `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup36/` (`gate.log`, `jar-and-pin.log`, `registry-state.log`, `session-check.log`, `pin-watch.log`, `pin-surface-recheck.log`, `resume-check.log`, `baseline-gates.log`, `final-gates-1.log`, `final-gates-2.log`, `final-gates-3.log`).

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup36/` (evidence). Deleted after the report: `/tmp/opencode/accd-topup36/` (scratch) - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (thirty-third) - pin-gated re-check top-up 37 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to thirty-sixth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 37) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest of its eight pin checkouts).
- **Pin watch:** `check-pin-updates.py` produced no output and was killed by its own timeout (`PINWATCH_EXIT:124` at 60 s) - an environment fact (network). The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup37/pin-surface-recheck.log`):**
  - `surface.json`: 854 hooks, 244 traits, 2,031 handles, 1,934 types, 70 functions; `hook:break_block` present, **no** `level_event` hook (0).
  - `break_block` is a stamped **listener** hook (`api-source/crates/horizon-mod-vocab/src/hooks/break_block.rs:18-21`: `side = "server"`, `contract = "cancel"`, `out = "canceled"`, `neoforge = "BreakBlockEvent"`; `fn break_block()` at `:23`). `dispatch_break_block` exists only in generated code (`horizon-mod-vocab/generated/mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0 non-generated lines); the pin's `native_break_block` is `pub(in crate::game)` (`crates/horizon-client/src/game/native_hooks/base.rs:3559`) and its only game caller is the player break path (`crates/horizon-client/src/game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs:153,158,169`; one doc mention at `native_server.rs:1858`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `mod_api_generated_host.rs:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`host/levels.rs:1640` `level_level_event` / `:1657` `level_global_level_event`; generated host `:2815`/`:2831`), but there is **no `level_event` hook**. `Level.destroy_block` plays `2001` unconditionally per removal (`crates/horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` 10,478 B, sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (total uncompressed 16,211 B; 4 classes, 14,885 class bytes; classes, mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917` (the registry's record on main matches).
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED, `mergedAt` measured this pass as 2026-12-19T02:19:22Z; earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt `2026-12-19T02:23:10Z`, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). No other live session owns this port: of the accelerateddecay-titled sessions in `/api/session`, only this one is active (`ses_d6349b45cffev3bCsyWEaq2YRO` = `$OPENCODE_SESSION_ID`, title "accelerateddecay topup slice"; 49 sessions active overall); HANDOVER/NEXT record only historical mentions.
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 37) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt `2026-12-19T02:23:10Z`, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup37/resume-check.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup37/` (evidence). Deleted after the report: `/tmp/opencode/accd-topup37/` (scratch) - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (thirty-fourth) - pin-gated re-check top-up 38 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes this same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to thirty-seventh) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 38) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest of its eight pin checkouts).
- **Pin watch:** `check-pin-updates.py` produced no output and was killed by its own timeout (`PINWATCH_EXIT:124` at 180 s) - an environment fact (network). The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup38/pin-surface-recheck.log`):**
  - `surface.json`: 854 hooks, 244 traits, 2,031 handles, 1,934 types, 70 functions; `hook:break_block` present, **no** `level_event` hook (0).
  - `break_block` is a stamped **listener** hook (`api-source/crates/horizon-mod-vocab/src/hooks/break_block.rs:18-21`: `side = "server"`, `contract = "cancel"`, `out = "canceled"`, `neoforge = "BreakBlockEvent"`; `fn break_block()` at `:23`). `dispatch_break_block` exists only in generated code (`horizon-mod-vocab/generated/mod_api_generated.rs:11953`) with **no non-generated caller**; the pin's `native_break_block` is `pub(in crate::game)` (`crates/horizon-client/src/game/native_hooks/base.rs:3559`) and its only game caller is the player break path (`crates/horizon-client/src/game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs:153,158,169`; one doc mention at `native_server.rs:1858`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `mod_api_generated_host.rs:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`host/levels.rs:1640`/`:1657`; generated host `:2815`/`:2831`), but there is **no `level_event` hook**. `Level.destroy_block` plays `2001` unconditionally per removal (`crates/horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` 10,478 B, sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (total uncompressed 16,211 B; 4 classes) - classes, mixin configs, an empty lang file; no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917` (the registry's record on main matches).
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED; earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9`, createdAt `2026-12-19T02:23:10Z`, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). No other session with "accelerateddecay" in its title is active (47 active sessions checked via the session API); HANDOVER/NEXT record only historical mentions.
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 38) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt `2026-12-19T02:23:10Z`, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup38/resume-check.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup38/` (evidence). Deleted after the report: `/tmp/opencode/accd-topup38/` (scratch) - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (thirty-fifth) - pin-gated re-check top-up 39 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes the same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to thirty-eighth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 39) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest of its eight pin checkouts).
- **Pin watch:** `check-pin-updates.py` produced no output and was killed by its own timeout (`PINWATCH_EXIT:124` at 60 s) - an environment fact (network). The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup39/pin-surface-recheck.log`):**
  - `surface.json`: 854 hooks, 244 traits, 2,031 handles, 1,934 types, 70 functions; `hook:break_block` present, **no** `level_event` hook (0; the only break_block-matching id is `hook:break_block`).
  - `break_block` is a stamped **listener** hook (`api-source/crates/horizon-mod-vocab/src/hooks/break_block.rs:18-21`: `side = "server"`, `contract = "cancel"`, `out = "canceled"`, `neoforge = "BreakBlockEvent"`; `fn break_block()` at `:23`). `dispatch_break_block` exists only in generated code (`horizon-mod-vocab/generated/mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0 non-generated lines); the pin's `native_break_block` is `pub(in crate::game)` (`crates/horizon-client/src/game/native_hooks/base.rs:3559`) and its only game caller is the player break path (`crates/horizon-client/src/game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs:153,158,169`; one doc mention at `native_server.rs:1858`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `mod_api_generated_host.rs:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`host/levels.rs:1640`/`:1657`; generated host `:2815`/`:2831`), but there is **no `level_event` hook** (`grep -rn 'fn level_event' hooks/` = 0). `Level.destroy_block` plays `2001` unconditionally per removal (`crates/horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` 10,478 B, sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (total uncompressed 16,211 B) - classes, mixin configs, an empty lang file; no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917` (the registry's record on main matches).
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED, `mergedAt` 2026-12-19T02:19:22Z; earlier #2615, #2417, #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9fb273d674be078df930f087b956f3becc`, createdAt `2026-12-19T02:23:10Z`, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). Of the accelerateddecay-titled sessions in `/api/session`, only this one is active (`ses_d6330f668ffeuP0IbMLGJYd0Ec` = `$OPENCODE_SESSION_ID`, title "accelerateddecay topup slice"; 52 sessions active overall); HANDOVER/NEXT record only historical mentions.
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 39) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt `2026-12-19T02:23:10Z`, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup39/resume-check.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup39/` (evidence). Deleted after the report: `/tmp/opencode/accd-topup39/` (scratch) - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (thirty-sixth) - pin-gated re-check top-up 40 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes the same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to thirty-ninth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 40) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); `ports/_shared/pins/horizon-7ec3f5b` is the newest Horizon pin checkout on disk (mtime 2026-12-14 12:32, ahead of `horizon-11cd443` at 2026-12-11 17:19).
- **Pin watch:** `check-pin-updates.py` produced no output and was killed by its own timeout (`PINWATCH_EXIT:124` at 60 s) - an environment fact (network). The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup40/pin-surface-recheck.log`):**
  - `surface.json`: 854 hooks, 244 traits, 2,031 handles, 1,934 types, 70 functions (4 macros, 6 parts, 12 capabilities, 3 behaviours); `hook:break_block` present, **no** `level_event` hook and no `2001` hook (0 each).
  - `break_block` is a stamped **listener** hook (`api-source/crates/horizon-mod-vocab/src/hooks/break_block.rs:33-39`: `side = "server"`, `contract = "cancel"`, `out = "canceled"`, `neoforge = "BreakBlockEvent"`; `fn break_block()` at `:39`). Its own doc says it runs when "A player breaks the block" (`:21`). `dispatch_break_block` exists only in generated code (`horizon-mod-vocab/generated/mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 1 line, generated); the pin's `native_break_block` is `pub(in crate::game)` (`crates/horizon-client/src/game/native_hooks/base.rs:3559`) and its only game caller is the player break path (`crates/horizon-client/src/game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs:153,158,169`; one doc mention at `native_server.rs:1858`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `mod_api_generated_host.rs:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`host/levels.rs:1640`/`:1657`; generated host `:2815`/`:2831`), but there is **no `level_event` hook** (`grep -rn 'fn level_event' hooks/` = 0). `Level.destroy_block` plays `2001` unconditionally per removal (`crates/horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` 10,478 B, sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (total uncompressed 16,211 B; 4 classes) - classes, mixin configs, an empty lang file; no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917` (the registry's record on main matches).
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, `name = "Accelerated Decay"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED, `mergedAt` 2026-12-19T02:19:22Z; earlier #2615 (0.2.3), #2417 (0.2.2), #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9fb273d674be078df930f087b956f3becc`, createdAt `2026-12-19T02:23:10Z`, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). Of the accelerateddecay-titled sessions in `/api/session`, only this one is active (`$OPENCODE_SESSION_ID` = `ses_d632a09fcffe0no0ubgX6zN9vu`, title "accelerateddecay topup slice"; the other title match `ses_d6330f668ffeuP0IbMLGJYd0Ec` is top-up 39's and is not in `/api/session/active`; 50 sessions active overall); HANDOVER/NEXT record only historical mentions.
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep counts 0/0/0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 40) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt `2026-12-19T02:23:10Z`, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup40/pin-surface-recheck.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup40/` (evidence: `licence-gate.log`, `dispatch-gate.log`, `precheck.log`, `merge-state.log`, `jar-census.log`, `pin-surface-recheck.log`, `resume-check.log`, `session-ownership.log`). Deleted after the report: `/tmp/opencode/accd-topup40/` (scratch) - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (thirty-seventh) - pin-gated re-check top-up 41 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes the same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to fortieth) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (a respawn of the re-check, top-up 41) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); `ports/_shared/pins/horizon-7ec3f5b` is the newest Horizon pin checkout on disk (mtime 2026-12-14 12:32, ahead of `horizon-11cd443` at 2026-12-11 17:19).
- **Pin watch:** `check-pin-updates.py` produced no output and was killed by its own timeout (`PINWATCH_EXIT:124` at 60 s) - an environment fact (network). The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup41/pin-surface-recheck.log`):**
  - `surface.json`: 854 hooks, 244 traits, 2,031 handles, 1,934 types, 70 functions (4 macros, 6 parts, 12 capabilities, 3 behaviours); `hook:break_block` present, **no** `level_event` hook and no `2001` hook (0 each).
  - `break_block` is a stamped **listener** hook (`api-source/crates/horizon-mod-vocab/src/hooks/break_block.rs:18-21`: `side = "server"`, `contract = "cancel"`, `out = "canceled"`, `neoforge = "BreakBlockEvent"`; `fn break_block()` at `:23`). Its own doc says it runs when "A player breaks the block" (`:5`). `dispatch_break_block` exists only in generated code (`horizon-mod-vocab/generated/mod_api_generated.rs:11953`) with **no non-generated caller** (grep over the api crates: 0 non-generated lines); the pin's `native_break_block` is `pub(in crate::game)` (`crates/horizon-client/src/game/native_hooks/base.rs:3559`) and its only game caller is the player break path (`crates/horizon-client/src/game.rs:4502`, plus its own unit tests in `explosion_part_tests.rs:153,158,169`; one doc mention at `native_server.rs:1858`). The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `mod_api_generated_host.rs:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (`host/levels.rs:1640`/`:1657`; generated host `:2815`/`:2831`), but there is **no `level_event` hook** (`grep -rn 'fn level_event' hooks/` = 0). `Level.destroy_block` plays `2001` unconditionally per removal (`crates/horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` 10,478 B, sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (11 file entries; total uncompressed 16,211 B; 4 classes, 2 lang files, 2 mixin configs) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917` (the registry's record on main matches).
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, `name = "Accelerated Decay"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED; earlier #2615 (0.2.3), #2417 (0.2.2), #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9fb273d674be078df930f087b956f3becc`, createdAt `2026-12-19T02:23:10Z`, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). Of the accelerateddecay-titled sessions in `/api/session`, only this one is active (`$OPENCODE_SESSION_ID` = `ses_d6322017affeXG9kiCfP5ffUlx`, title "accelerateddecay topup slice"; 52 sessions active overall); HANDOVER/NEXT record only historical mentions.
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep counts 0/0/0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 41) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt `2026-12-19T02:23:10Z`, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup41/resume-check.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup41/` (evidence). Deleted after the report: `/tmp/opencode/accd-topup41/` (scratch) - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (thirty-eighth) - pin-gated re-check top-up 42 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes the same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (top-up 42) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer Horizon pin checkout exists on disk (`ports/_shared/pins/` newest is `horizon-7ec3f5b`, mtime 2026-12-14).
- **Pin watch:** `check-pin-updates.py` timed out on the network (`PINWATCH_EXIT:124` at 90 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup42/pin-surface-recheck.log`):**
  - `surface.json`: 854 hooks, 244 traits, 2,031 handles, 1,934 types, 70 functions (4 macros, 6 parts, 12 capabilities, 3 behaviours); `hook:break_block` present, **0** `level_event` hooks, **0** `2001` hooks.
  - `break_block` is a stamped **server listener** (`contract = "cancel"`, `out = "canceled"`, `neoforge = "BreakBlockEvent"`, `hooks/break_block.rs`); its own doc says it runs when "A player breaks the block `state` at `pos`".
  - `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **0 non-generated callers**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests at `explosion_part_tests.rs:153,158,169` and one doc mention at `native_server.rs:1858`).
  - The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a dead or absent player (`native_player_break.rs:55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (`grep -rln 'fn level_event' hooks/` = 0). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` 10,478 B, sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (11 file entries; 16,211 B uncompressed; 4 classes, 2 mixin configs, an empty lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917` (the registry's record on main matches).
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`; main's versions are 0.2.4, 0.2.3, 0.2.2, 0.2.1); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED 2026-12-19T02:14:56Z; earlier #2615 (0.2.3), #2417 (0.2.2), #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9fb273d674be078df930f087b956f3becc`, createdAt `2026-12-19T02:23:10Z`, title `test-pipeline 1 groundbox-2vcpu-ubuntu-2404`). Exactly one accelerateddecay-titled session exists in `/api/session` - this one (`ses_d63197596ffeRvR9RLYMDDRnd9`, active); no other live session owns the port.
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 42) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt `2026-12-19T02:23:10Z`, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup42/resume-check.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` -> `Visual line valid`, exit 0; `check-skills.py --ci ports/accelerateddecay/notes.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup42/` (evidence). Deleted: nothing else was created - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 (thirty-ninth) - pin-gated re-check top-up 43 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (notes tail, verbatim):** "**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, ..."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes the same pin-gated re-check that the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices (first to forty-second) already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass (top-up 43) re-measures the surface and records the result instead of duplicating the hosted run.
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`). No newer Horizon pin checkout exists on disk (`ports/_shared/pins/` newest is `horizon-7ec3f5b`, mtime 2026-12-14 12:32, ahead of `horizon-11cd443` at 2026-12-11 17:19).
- **Pin watch:** `check-pin-updates.py` produced no output and was killed by its own timeout (`PINWATCH_EXIT:124` at 90 s) - an environment fact (network). The brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup43/pin-surface-recheck.log`):**
  - `surface.json`: 854 hooks, 244 traits, 2,031 handles, 1,934 types, 70 functions (4 macros, 6 parts, 12 capabilities, 3 behaviours); `hook:break_block` present, **0** `level_event` hooks, **0** `2001` hooks (the one hook whose JSON mentions "2001" is `hook:can_harvest_block`, a hash digit run, not a level-event hook).
  - `break_block` is a stamped **server listener** (`hooks/break_block.rs:17-23`: `side = "server"`, `contract = "cancel"`, `out = "canceled"`, `neoforge = "BreakBlockEvent"`); its own doc says it runs when "A player breaks the block `state` at `pos`".
  - `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **0 non-generated callers**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests at `explosion_part_tests.rs:153,158,169` and one doc mention at `native_server.rs:1858`).
  - The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a dead or absent player.
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (`grep -rln 'fn level_event' hooks/` = 0). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`).
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` 10,478 B, sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (total uncompressed 16,211 B; 4 classes, 2 mixin configs, an empty 3 B lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917` (the registry's record on main matches).
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state open` is empty; #2955 `Update accelerateddecay 0.2.4` is MERGED; earlier #2615 (0.2.3), #2417 (0.2.2), #1994, #1809). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (public, default `main`) -> Tier G hosted applies; no branch cut (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9fb273d674be078df930f087b956f3becc`, createdAt `2026-12-19T02:23:10Z`, jobs `ladder (fmt/test/clippy)` success and `e2e (install/prepare/native-build + tools/e2e.sh)` success). Exactly one accelerateddecay-titled session is active - this one (`ses_d63112dedffeA4nXCXIrEKbmFT`); the other title match (`ses_d63197596ffeRvR9RLYMDDRnd9`, topup 42's) is not in `/api/session/active`; no other live session owns the port.
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep counts 0/0/0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 43) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt `2026-12-19T02:23:10Z`, re-verified now via `gh run view`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer; recorded in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup43/resume-check.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree (`1/1 package(s) verified`, 18/18 checks ok, exit 0).

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE`, `NO-SHOTS`): both inherited - every one of the 37 logs predates the 2026-12-19 screenshot ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.
- `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` -> `SKILLS GATE: PASS`, exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup43/` (evidence: `licence-gate.log`, `dispatch-gate.log`, `precheck.log`, `package-before.log`, `merge-state.log`, `jar-census.log`, `pin-surface-recheck.log`, `pin-watch.log`, `resume-check.log`, `session-ownership.log`, `gate-extra.log`, `baseline-gates.log`, `final-gates-*.log`). Deleted after the report: `/tmp/opencode/accd-topup43/` (scratch) - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-22 - pin-gated re-check top-up 44 (0.2.4, GH-first, evidence-only)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

### Gate (first, before any edit)

- **Scoped goal (brief, verbatim):** "nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves stay pin-gated/trade-off-bound, so the next slice is a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event"."
- **Brief vs state:** `var/migration/brief-slice-accelerateddecay-topup.md` scopes the same pin-gated re-check the 2026-12-19 slices (third to fifth), the 2026-12-21 slice and the 2026-12-22 top-up slices already executed at this pin and tree. Nothing has changed since (pin unchanged, no product byte, no new assertion), so this pass re-measures the surface and records the result instead of duplicating the hosted run; `check-skills.py --brief var/migration/brief-slice-accelerateddecay-topup.md` is green (`SKILLS GATE: PASS`, exit 0).
- **Pin:** `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (`horizon-mod.toml:26`), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (`:27`); no newer pin is adopted in the tree (`ports/_shared/pins/` holds `horizon-7ec3f5b` as the newest).
- **Pin watch:** `check-pin-updates.py` -> `PINWATCH_EXIT:124` (network timeout at 60 s) - an environment fact; the brief fixes this slice at `7ec3f5b`, and a repin audit is the orchestrator's action, not this slice's.
- **Pin surface (re-measured at `7ec3f5b`; exact greps in `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup44/pin-surface-recheck.log`; the generated `mod_api_generated*.rs` cited are the SDK api-source's shipped `crates/horizon-mod-vocab/generated/` copies):**
  - `surface.json`: 854 hooks, 244 traits, 2,031 handles, 1,934 types, 70 functions (4 macros, 6 parts, 12 capabilities, 3 behaviours); `hook:break_block` present; **0** `level_event` hooks, **0** `2001` hooks (the one hook whose JSON mentions "2001" is `hook:can_harvest_block`, a hash digit run, not a level-event hook).
  - `break_block` is a stamped **server listener** (`hooks/break_block.rs:17-23`: `side = "server"`, `contract = "cancel"`, `out = "canceled"`, `neoforge = "BreakBlockEvent"`); its doc says it runs when "A player breaks the block `state` at `pos`".
  - `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:11953`) with **0 non-generated callers**; the pin's `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3559`) and its only game caller is the player break path (`game.rs:4502`, plus its own unit tests at `explosion_part_tests.rs:153,158,169` and one doc mention at `native_server.rs:1858`).
  - The only mod-callable route that fires it is `PlayerRef::destroy_block` (generated host `:5453`), a **full player break**: held tool, wear, exhaustion, statistics and the player's own checks, refused for a non-authoritative or absent player (`native_player_break.rs:55`).
  - `LevelRef::level_event` and `global_level_event` **are stamped handles** (generated host `:2815`/`:2831`; trait methods `host/levels.rs:1640`/`:1657`), but there is **no `level_event` hook** (`grep -rl 'fn level_event' hooks/` = 0). `Level.destroy_block` plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:526` -> `destroy_particles` `:545` -> `level_event(2001, ...)` `:550`), while `Level.remove_block` (`:517`) does not. A manual route is expressible **but** the `block_drops` handle does not dispatch the `block_drops` hook (`host/levels.rs:1460`: "No `block_drops` event, item entity or experience: that is `destroy_block`") while `destroy_block` does, and the number of `2001` events has no in-game observable in the headless harness. No product byte changes.
  - Breaker liveness (carried in 0.2.4): `PlayersHost::player(uuid)` (`host/players.rs:18`), `LivingRef::alive` (generated host `:3201`), `LivingHost::living` (`host/living.rs:15`), `PlayerRef::uuid` (`entity/types.rs:1098`) and `PlayerRef::entity` (`entity/types.rs:199`) - re-measured present.
  - `LevelRef::destroy_block` (the port's write, `src/lib.rs:179`) is stamped at generated host `:2523` (`drop`/`tool`/`collect`); the tree's `src/lib.rs` sha256 `3908c8d01e2c2d92f2e95512acb3961aba0a310324fc044477c79d84670a4d75` and `src/runtime.rs` `5313771d10e3f820a0032257543e75817ffb8ae5d5deb903c16d0b32ead6eb11` equal the copies inside the delivered package.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar` 10,478 B, sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 B uncompressed: classes, mixin configs, an empty 3 B lang file) - no blocks/items/recipes/loot/data families to re-check.
- **Licence:** `licence-gate.py accelerateddecay` -> `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; the jar declares GPL3).
- **Dispatch:** `dispatch-gate.py accelerateddecay` -> `accelerateddecay: licence -> GPL-3.0-only: ok` / `accelerateddecay: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py accelerateddecay` exit **3** = already-ported continuation (verbatim: "already in the horizon-mods registry - this campaign's port is merged; work only continuation slices of ports/accelerateddecay").
- **Manifest/package before:** `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`; delivered `accelerateddecay.hmod` **35,657 B**, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = 0.2.4 (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`, sha256 `50347a32…f917`, read with `gh api .../contents/mods/accelerateddecay.toml`); **no open PR** (`gh pr list --repo horizon-rust/horizon-mods --search accelerateddecay --state all`: #2955 `Update accelerateddecay 0.2.4` MERGED 2026-12-19T02:14:56Z; #2615, #2417, #1994, #1809 merged). `0.2.5` is unused; an evidence-only slice keeps 0.2.4 and publishes nothing.
- **Author repo:** `AdLf0208/accelerated_decay` exists (default `main`) -> Tier G hosted applies; no branch was cut this slice (nothing to push).
- **Resume-check:** no in-flight work; baseline **26 tests** (22 runtime + 4 glue in `src/`) and the full e2e green at 0.2.4 (last hosted acceptance run `50431266265`, re-verified now via `gh run view`: conclusion `success`, head `60390a9fb273d674be078df930f087b956f3becc`, createdAt `2026-12-19T02:23:10Z`, workflow `test-pipeline`). Exactly one accelerateddecay-titled session is active - this one (`ses_d6304a748ffe9To2802O6Zp83R`, of 56 active sessions); no other live session owns the port.
- **Harness inspection (owner's screenshot ruling, before any edit):** `tools/e2e.sh` has no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR` (grep count 0); it launches `--headless` (line 155). No harness edit: this slice runs no in-game leg (pin-gated blocked re-check, no new assertion, no product byte), which is the legitimate headless form.
- **Route:** no dispatch this slice, so no `ROUTE_DECISION` was printed.

### Verdicts (re-measured, not guessed)

| Row | Verdict at `7ec3f5b` |
|---|---|
| Cancelable per-leaf break event | remains **blocked(no-event-only-break-dispatch)**: no helper fires `break_block` for a mod without running a full player break; `PlayerRef::destroy_block` is the only route and it deviates (held tool, wear, exhaustion, statistics, player checks) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); the once-per-tree cadence is reachable only by trading away the `block_drops` hook dispatch, and the count is unobservable in game - kept a stated deviation |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |

### Coverage

| Jar family | State |
|---|---|
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured at `7ec3f5b` (top-up 44) |
| Per-leaf `2001` level event | helper present (`LevelRef::level_event`); once-per-tree cadence blocked by `destroy_block`'s unconditional per-removal 2001 and unobservable in the headless harness |
| Dead-breaker cancel | tested in 0.2.4 - e2e phase 11 (hosted green `50428713737`) |
| (all earlier rows) | unchanged, see the tables above |

### TDD (hosted)

- No family RED of its own: this slice adds no assertion (nothing to invert) and no product byte; the inverted `SELFTEST=1` leg is the counterfactual and the pin-surface log is the gate evidence.
- **No new hosted run was dispatched:** every packed input is unchanged since the full green hosted acceptance run at this pin - **run `50431266265`** (`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`, conclusion `success`, head `60390a9`, createdAt `2026-12-19T02:23:10Z`): ladder `running 26 tests` / `test result: ok. 26 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; e2e `PASS` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)` + `EXIT:1`. The mtimes of every packed input (`src/lib.rs` 2026-12-19 03:56 local, `tools/e2e.sh` 03:42, `horizon-mod.toml`/`README.md` 03:32, `Cargo.toml` 03:31, `src/runtime.rs` 03:29, `LICENSE`/`LICENSE-NOTICE.md` 2026-11-11) predate that run (2026-12-19T04:23 local; only `notes.md`, not a packed input, is newer - recorded in `no-packed-input-changed.log`). A further dispatch of the same bytes cannot change a verdict and would only consume shared CI capacity.
- Two inherited pre-rule shot problems are disclosed by the `--shots` gate: all 37 e2e logs predate the 2026-12-19 screenshot ruling and this slice adds no in-game log.

### Package (unchanged version)

The delivered package is unchanged: **0.2.4, 35,657 B, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`** (the registry's record on main). No build ran this slice, so no package duty applies; `verify-sdk-package.py accelerateddecay` re-reads the deployed provenance and the tree.

### Gates on the final state

- `check-slice.py accelerateddecay --strict` -> `ok accelerateddecay: pin, ladder, both verdicts, notes`, `checked=1 problems=0`, exit 0.
- `check-slice.py accelerateddecay --strict --shots` -> `ok accelerateddecay: pin, ladder, both verdicts, notes, shots`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict` -> `logs=37  ok=37  missing-exit=0  bad-exit=0`, exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` -> exit 1 with `shot-problems=2` (`NO-CAPTURE` harness has no screenshot call; `NO-SHOTS` green in-game logs with no shots-manifest): both inherited - every one of the 37 logs predates the 2026-12-19 ruling and this slice adds no in-game log (no in-game leg ran), so the non-`--shots` gate is the applicable one and the harness capture belongs to the next in-game slice.
- `check-skills.py --notes ports/accelerateddecay --strict` -> `Skills line present`, `SKILLS GATE: PASS`, exit 0.
- `check-skills.py --vision ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `Visual line valid`, exit 0.
- `check-skills.py --ci ports/accelerateddecay/notes.md` and on `var/migration/slice-accelerateddecay-topup.md` -> `CI backend line valid`, exit 0.
- `verify-sdk-package.py accelerateddecay` -> `1/1 package(s) verified` (18/18 checks incl. runtime byte-identity, 26 tests, 0 clippy warnings, `check`, `fits`, skills gate), exit 0.

Visual: headless (no in-game leg ran this slice: pin-gated blocked re-check, no new assertion and no product byte; the last full e2e at this tree is run 50431266265), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: pin-gated evidence-only re-check, no new assertion or product byte; the last full acceptance run at this exact tree was ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404, run 50431266265); single backend: no other backend tried

### Cleanup (this slice's artefacts)

Created and kept: the measurement logs under `ports/_shared/evidence/accelerateddecay/slice-2026-12-22-topup44/` (licence, dispatch, precheck, package, merge state, jar census, pin surface, pin watch, resume check, packed-input mtimes, session ownership, gates). Deleted: `/tmp/opencode/accd-topup44/` (the probe script and the unpacked package) after the logs were written - no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no screenshot PNGs, no scratch world. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** nothing new is dispatchable at `7ec3f5b`: both remaining break-event halves are re-measured and stay pin-gated/trade-off-bound (see the table above), so the next slice is again a **pin-gated re-check at the next pin** after the orchestrator's repin audit, or the Unknown row's separate scene only if a console-free mod-write source is measured. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless the pin stamps a break-event dispatch. **In-game assertion:** at the next pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a level-event-only route lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. **Before that in-game leg:** `tools/e2e.sh` still has no capture call (`--headless`, no `ctl screenshot`/`SHOT_DIR`), so the first in-game slice after a repin must add `ctl screenshot "$SHOT_DIR/<name>.png"` in the same default leg and read-open the frame (owner ruling 2026-12-19); this slice ran no in-game leg, so none was added.

## Slice 2026-12-24 (Hy4) - re-pin to `ee172b7` (0.2.5) + breaker attribution on leaf drops

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal (brief/notes tail):** the pin-gated re-check at the next pin: "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event", with the in-game assertion for a stamped break-event or level-event route plus the same-default-leg screenshot capture.
- **Pin:** Horizon `ee172b7b26ebc080a62d0914363e5e3c4de68c84` + mixins `4b21053b491513f3991272cca1898e39889de06c`, launcher `0.2.123`, game `26.4.1` (961 hooks, 289 traits, 2,656 handles, 2,275 types). Minecraft 26.4.1 prepared resources used by the hosted workflow; no 26.3/1.21.1 assets.
- **Licence:** `licence-gate.py` → `accelerateddecay: GPL-3.0-only  status=ported -> dispatchable`, `LICENCE_EXIT:0` (rank 1 copyleft; jar declares GPL3).
- **Dispatch:** `dispatch-gate.py` → `OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`; `precheck-mod.py` exit **3** = already-ported continuation.
- **Jar census (re-derived):** `ports/_shared/licence-cache/accelerated-decay-neoforge-21.0.0.jar`, sha256 `808cd7c554ca5953aa7b3ee54da15cabe9bbad7cdb8b2d9133929269cf8a00ac`, 20 entries (16,211 B uncompressed: 4 classes, mixin configs, empty lang file) - no blocks/items/recipes/loot/data families.
- **Manifest before / recut:** `0.2.4`, `[native] game = "26.3"`, horizon `7ec3f5b…`; delivered `35,657 B`, sha256 `50347a323109273a329cdbedab09bf47a2a295946c31b6c3666ad24ff67fd917`. `ports/tools/repin-port.sh accelerateddecay --bump patch --apply` → **0.2.5**, game `26.4.1`, horizon `ee172b7…`, mixins `4b21053b…`, `.horizon/sdk/` staged from `ports/_shared/sdk/ee172b7/`; `Cargo.toml` version synced to `0.2.5`.
- **Merge state (checked before any action, `gh`):** upstream main `mods/accelerateddecay.toml` head = `0.2.4` (ours, `owners = ["AdLf0208"]`, `kind = "native-mod"`), no open PR; `0.2.5` unused. Author repo `AdLf0208/accelerated_decay` exists (default `main`).
- **Harness inspection (before edit):** `tools/e2e.sh` had no `--offscreen`, no `ctl screenshot` and no `SHOT_DIR`; the same-default-leg capture and `--offscreen` launch were added as part of this slice.

### Pin surface re-measurement at `ee172b7` (`ports/_shared/evidence/accelerateddecay/slice-2026-12-24-hy4/pin-surface-recheck.log`)

| Row | Verdict at `ee172b7` |
|---|---|
| Cancelable per-leaf break event | still **blocked(no-event-only-break-dispatch)**: `break_block` is a server listener (`contract = "cancel"`, `hooks/break_block.rs`), `dispatch_break_block` exists only in generated code (`mod_api_generated.rs:14695`, 0 non-generated callers), `native_break_block` is `pub(in crate::game)` (`native_hooks/base.rs:3686`, sole game caller the player break path `game.rs:4941`). `PlayerRef::destroy_block` remains the only firing route, with held tool, wear, exhaustion, statistics and player checks (upstream fires an empty-tool `BlockEvent.BREAK`). |
| Per-leaf `2001` level event | new `hook:client_level_event` (client listener, hears 2001 before the client plays sound/particles) cannot suppress vanilla's event; there is **no** server `level_event` hook (0 of 961). `Level.destroy_block` still plays `2001` unconditionally per removal (`horizon-world/src/level/update.rs:540` → `destroy_particles` `:560` → `level_event(2001, …)`). Once-per-tree cadence stays a stated deviation. |
| **New expressible surface: `handle:LevelRef::destroy_block_with_entity`** | stamped at `host/levels.rs:1531` / generated host `:3269` (`drop`, `breaker: Option<EntityRef>`, `tool`, `collect`): passes the breaking entity to `block_drops` (`breaker_entity`), the enchanted block loot roll (`THIS_ENTITY`) and the `minecraft:block_destroy` game event. Upstream passes the breaking player to `Block.dropResources` (`AcceleratedDecay.java:124-125`), so this closes the recorded "sourceless `BLOCK_DESTROY` / no `THIS_ENTITY`" deviation. **Product change.** |

Pin detail that shaped the glue: `drop_resources_now` (`spill.rs:763`) passes `breaker = None` (player UUID) to `block_drops`, while `drop_event_refs` (`exp_drop.rs:72-73`) supplies `drop_entity` as `event.breaker_entity`. The port therefore counts attribution on `breaker_entity`.

### How it works here

- `src/lib.rs` (only file changed in `src/`; `src/runtime.rs` stays byte-identical): `level_tick_post` resolves the live player entity from `removal.breaker` after the existing `breaker_alive` check and calls `event.level.destroy_block_with_entity(..., Some(entity), None, false)`, falling back to `destroy_block` on refusal so a stale breaker cannot leave a leaf standing. A `block_drops` listener watches the positions being destroyed and counts `attached` (`event.breaker_entity.is_some()`) vs `sourceless`. `register_commands` / `run_mod_command` answer `/accelerateddecay breaker` with `attribution_line`, plus one pure unit test.
- `tools/e2e.sh`: launched `--offscreen` under the hosted Xvfb/lavapipe display; captures `ctl screenshot "$SHOT_DIR/accelerateddecay-leaf-decay.png"` in the same default leg after the headline verdict; adds the `/accelerateddecay breaker` phase asserting `attached >= 6` (the 24 `sourceless` drops are the earlier console-felled self-trigger arm, legitimately playerless) and flips that assertion first in the inverted SELFTEST leg.

### TDD (hosted red → green; `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` throughout)

- **RED** run `51675040831` (head `e9fe015`, old `destroy_block` glue + new harness): ladder green (`26 passed`, `fmt EXIT:0`, `clippy EXIT:0`, `CHECK_EXIT:0`, `FITS_EXIT:0`), e2e `breaker readout: {"chat":["Unknown or incomplete command…"],"ok":true}` → `FAIL: leaf drops did not carry the breaking player (destroy_block_with_entity not used)` + `EXIT:1`. (An earlier sengi dispatch `51672775854` was cancelled after the queue stalled with 0 active jobs for >10 min.)
- **Measurement** run `51681213001` (head `ac3626b`): `fmt` line-wrap diff fixed; ladder green (`27 passed`, 0 warnings, package x2 `39,041 B`, `CHECK_EXIT:0`, `FITS_EXIT:0`), e2e `attached=0 sourceless=30` → root cause: the predicate required `event.breaker` (UUID), which the level path passes as `None`; fixed to `breaker_entity`.
- **Measurement** run `51686258293` (head `f468b54`): e2e `attached=6 sourceless=24` → the 6 player-felled leaves were attributed; the assertion's extra `sourceless=0` term wrongly counted the earlier playerless arm, so it became `attached >= 6`.
- **GREEN** run `51687576170` (head `ebaf264c`, conclusion `success`, jobs ladder + e2e success): `running 27 tests` / `test result: ok. 27 passed; 0 failed`, `fmt EXIT:0`, `clippy EXIT:0` (0 warnings); native-build `EXIT:0`; `PASS: …; leaf drops carried the breaking player` + `EXIT:0`; inverted leg `FAIL: SELFTEST run: the flipped assertion (no breaker attached to leaf drops) failed the run, as required (selftest, must fail)` + `EXIT:1`; `SHOT_GATE=PASS frames=1`. GH admission used `GHSLICE_ADMISSION_BYPASS=1` after ~25 min at queue cap with sengi/groundbox/circle unavailable.

### Coverage

| Jar family | State |
|---|---|
| Breaker attribution on leaf removal (`block_drops.breaker_entity`, `block_destroy` actor, empty tool as upstream) | tested — e2e `/accelerateddecay breaker` `attached=6` for the 6 player-felled leaves, red with the old level-only `destroy_block` (`attached=0`), inverted SELFTEST flips the new assertion |
| Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)` - re-measured `ee172b7` |
| Per-leaf `2001` level event | `hook:client_level_event` is a new client listener that cannot suppress vanilla's per-removal event; once-per-tree cadence stays a stated deviation |
| (all earlier rows) | unchanged, see the tables above |

### Package (duty x2, bumped, hosted)

`BUILD1_SHA256=BUILD2_SHA256=e4997a06c0e373a57349b2bfb5aebb256beaff2935d573a24fa4e13192ba6452`, `BUILD_CMP=identical`, **0.2.5, 39,105 B**; `cargo horizon-mod check` `CHECK_EXIT:0` (`accelerateddecay 0.2.5 (native-mod, format native-1/ee172b7…/4b21053b…, for 26.4.1)`), `FITS_EXIT:0`; `gh-slice.sh mirror` verified and deployed `ports/accelerateddecay/accelerateddecay.hmod` (`PACKAGE_SHA256=e4997a06…`). `verify-sdk-package.py accelerateddecay` → **18/18 checks ok** (runtime byte-identical, 27 tests, 0 clippy warnings, package matches the tree).

### Visual evidence

`ports/_shared/evidence/accelerateddecay/shots-51687576170/shots-manifest.txt` carries sha256 `353c99199acdf9d28aa37ba6921c7f8431af975200d9ec7b41fe11bb4994a178` and the verdict: the read-open frame shows the open vertical shaft where the three oak logs and six ready leaves stood (sky visible above the stone step) and the chat line `accelerateddecay breaker: attached=6 sourceless=24`, agreeing with the parsed assertions; PNG deleted locally.

Visual: screenshots read-open 1 frame(s), sha256 353c99199acdf9d28aa37ba6921c7f8431af975200d9ec7b41fe11bb4994a178, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried for an acceptance leg (one sengi RED dispatch 51672775854 was cancelled on a stalled queue; GH admission bypassed its backlog cap after ~25 min with all other providers unavailable)

CF: not-applicable (publish pending at the end of this slice)

### Gates on the final state

- `check-slice.py accelerateddecay --strict --shots` → exit 0.
- `check-e2e-logs.py accelerateddecay --strict --shots` → exit 0 (new logs: `e2e-0.2.5-hy4.log`, `e2e-selftest-0.2.5-hy4.log`, `e2e-red-0.2.5-hy4.log`).
- `check-skills.py --notes ports/accelerateddecay --strict`, `--vision`, `--ci`, `--cf` → exit 0.
- `verify-sdk-package.py accelerateddecay` → 18/18 checks ok, exit 0.

### Cleanup (this slice's artefacts)

Deleted `ports/_shared/evidence/accelerateddecay/shots-51687576170/accelerateddecay-leaf-decay.png` after read-open and sha256 verdict; no `ports/accelerateddecay/target`, no `Cargo.lock`, no `~/.cache/horizon-e2e` export cache, no scratch world in the port tree. Delivered `.hmod`, evidence logs and other ports' caches untouched.

## Next slice

**Family:** at `ee172b7` the port now runs on game 26.4.1 and attaches the breaking player to leaf drops; both original break-event gaps remain pin-gated/trade-off-bound (`blocked(no-event-only-break-dispatch)` and the new client-only `hook:client_level_event` that cannot suppress vanilla's per-removal `2001`). The next workable family is the Unknown row's separate scene only if a console-free mod-write source is measured, otherwise a re-check at the next upstream pin. **Exact gap line:** "Cancelable per-leaf break event | `blocked(no-event-only-break-dispatch)`" and "Per-leaf `2001` level event". **Tier fit:** `logic` - the same hooks, no new surface unless a future pin stamps an event-only break dispatch or a server level-event hook. **In-game assertion:** at that pin, if a stamped break event lands, a felled column's leaf removal must fire it once per leaf with the breaker named, and a cancelled break must leave the leaf standing while the sealed chain beyond `SEARCH_RADIUS` still stays `minecraft:oak_leaves[distance=7,…]`, with `SELFTEST=1` inverting the new assertion to `EXIT:1`; if a server level-event hook lands, a felled column must play `2001` once while every ready leaf is still removed and its loot drops. The same-default-leg screenshot capture (`--offscreen` + `ctl screenshot "$SHOT_DIR/<name>.png"`) is now in `tools/e2e.sh` and must be preserved.
