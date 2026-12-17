# Accelerated Decay — Horizon port

Speeds up leaf decay: one second after a player fells a log, the ready leaves around it fall at once.

## Overview

Accelerated Decay is a Minecraft mod by ErrorMikey (published under nanite) that removes ready-to-decay leaves promptly instead of waiting for random ticks.

This repository is a clean-room Rust rewrite for Horizon, shipped as one flat `.hmod` package (mod API `0.2`). The Rust lives in `src/`; no upstream blocks, items or assets are carried because the original mod ships none.

## Original mod

| | |
|---|---|
| Upstream mod | Accelerated Decay 21.0.0 (NeoForge 1.21.1) |
| Original authors | ErrorMikey (upstream), nanite (Accelerated Decay) |
| Port author | AdLf0208 |
| Upstream repository | https://github.com/ErrorMikey/AcceleratedDecay |
| Project page | [Modrinth](https://modrinth.com/mod/accelerated-decay) |
| Port kind | Clean-room Rust rewrite; no upstream assets, data or Java source are carried. |

## Features

- **One-second leaf fall** — one real second (20 ticks) after a `#minecraft:logs` block is broken, ready leaves (`distance == 7`, not `persistent`) are removed in one flood fill over the 26-neighbour cube.
- **Water-aware** — a waterlogged leaf leaves `minecraft:water` behind; a dry leaf leaves air.
- **Bounded flood** — per-tick read/removal budgets, retries, a ±24-block search box, a merge cap and an age limit bound pathological modded trees.
- **Player-triggered** — the scan opens from the `player_destroyed_block` path.

### Not yet ported

- **Removal is a plain block set, not a full break** — Horizon has no drop-loot call at this pin, so removed leaves drop nothing and no block-break event fires.
- **Non-player causes** — removal by other causes is a recorded gap in `notes.md`; only player-caused log removal opens the scan in this tree.
- **Fluid state beyond water** — only waterlogged leaves are handled specially.
- No config file (the upstream mod has none).

## Install

1. Install the [Horizon launcher](https://github.com/horizon-rust/horizon/releases).
2. Download `accelerateddecay.hmod` from the latest release (or build it below).
3. Add the package to the instance's mods; the launcher checks the manifest pin.

## Compatibility

- Horizon `0b14f8acfd97fa2c750e42795249dcc981178ca4` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, Minecraft Java 26.3
- Mod API `0.2`; package kind `native-mod`; side `both`
- Package file `accelerateddecay.hmod`; pins are owned by `horizon-mod.toml`.

## Build, test and verification

Validation history is recorded in `VALIDATION.md` and `notes.md`; the campaign runs slice acceptance in hosted GitHub Actions, and the port’s own notes list any remaining in-game gaps for this tree.

For maintainers inspecting a checkout: `cargo test` runs the pure runtime tests; `cargo clippy --all-targets -- -D warnings` and `cargo fmt --check`; `cargo horizon-mod build` produces the `.hmod`, then `cargo horizon-mod check` and `cargo horizon-mod fits --build <pin>`.

Verification record:
- See `VALIDATION.md` and `notes.md` for the exact compilation, unit and in-game evidence recorded for this tree; the port notes are the authority for gaps.

## Licensing

**Code licence:** GPL-3.0-only — see [`LICENSE`](LICENSE).

**Assets:** None carried: the upstream mod ships no blocks, items, models, textures or lang, so the package contains the clean-room Rust only.

**Attribution / source:** Accelerated Decay was created by ErrorMikey (nanite). The upstream jar declares `license = "GPL3"`; the GPL-3.0-only text and provenance are in `LICENSE` and `LICENSE-NOTICE.md`, and the complete corresponding source is this repository.

**Files:** `LICENSE`, `LICENSE-NOTICE.md`.

## Links and media

- Upstream repository: https://github.com/ErrorMikey/AcceleratedDecay
- Official Modrinth page: https://modrinth.com/mod/accelerated-decay

**Media policy:** No upstream screenshots or ARR images are copied into this repository; link the official gallery instead or use generated visuals with a recorded licence basis.

## Project guide

- `notes.md` — scope, deviations, gaps and verification traps.
- `VALIDATION.md` — ladder and in-game evidence per version.
- `LICENSE-NOTICE.md` — upstream provenance and licence accounting.
- `REPIN-AUDIT.md` — pin re-cut record.
