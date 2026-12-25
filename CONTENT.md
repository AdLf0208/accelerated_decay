# Accelerated Decay — carried content

This is a **code-only** mod: the upstream jar ships no blocks, items, models, textures, lang,
recipes, loot tables or worldgen data of its own, so this package carries no `assets/` or `data/`
tree (upstream's are empty too). Since the SDK format the package root is the mod root:

| Path | What |
|---|---|
| `horizon-mod.toml` | the manifest and identity: id, version, api, side, capabilities, licence, `[native]` pin |
| `Cargo.toml` | one crate; its only dependency is `horizon-mod-api` from the fetched SDK |
| `src/lib.rs` | the one `impl Hooks`: `player_destroyed_block` (a player's log break, carrying the breaker's uuid), `block_changed_by` (any other cause that removed a log), `server_tick` (steps the engine), `level_tick_post` (destroys the queued leaves unless the breaker is dead or gone) |
| `src/runtime.rs` | the pure decay engine (merge delay, 26-neighbour flood, budgets, retries, scan-opening rule) and its tests |
| `LICENSE`, `LICENSE-NOTICE.md` | the GPL-3.0-only licence and where it was read |
| `uses.json` | generated: the SDK surface the sources name |

Everything the mod adds to the game is behaviour; there is no content inventory beyond the code.
