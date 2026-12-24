//! Accelerated Decay for Horizon — the one `impl Hooks` at the crate root.
//!
//! Upstream (`AcceleratedDecay.java`, tag `r/1.21/21.0.0`) schedules one scan a real second after
//! a player fells a `#minecraft:logs` block: a single flood fill over the 26-neighbour cube that
//! breaks every leaf already marked ready to decay (`distance == 7`, not `persistent`). The rules
//! live in [`runtime`], byte-identical to the retired bundle's `runtime.rs` and tested by
//! `cargo test` without the game; this module is only the glue between them and the SDK:
//!
//! | Hook | When it runs | What the glue does |
//! |---|---|---|
//! | [`Hooks::player_destroyed_block`] | a player's break removed a block, before the drops | opens a merge when the block is a `#minecraft:logs` member, in the acting player's dimension, carrying that player's UUID |
//! | [`Hooks::block_changed_by`] | any server block change, with its cause | opens the same merge when a `#minecraft:logs` member became a non-log for a non-player cause (explosion, fire, command, a mod) - the player's own break is the hook above and is skipped so its delay is not reset |
//! | [`Hooks::server_tick`] | start of every running authoritative tick | steps the engine, reading blocks by dimension, and queues the removals it decides |
//! | [`Hooks::level_tick_post`] | after a level's tick pass, that level in place | destroys the queued removals of that dimension (`destroy_block_with_entity` with drops and the breaking player, as upstream breaks each leaf), unless the merge's breaker is dead or gone |
//! | [`Hooks::block_drops`] | a block's loot is about to drop | listens to our watched leaf removals and counts whether the breaking player was attached |
//! | [`Hooks::register_commands`] / [`Hooks::run_mod_command`] | `/accelerateddecay breaker` | reports the breaker-attribution counts for the in-game assertion |
//!
//! Reads and writes are split over two hooks for the same reason as in the retired bundle: a
//! `server_tick` host can read any loaded level, while the write belongs to the level that has
//! just ticked.
use std::sync::{Mutex, MutexGuard};

use mod_api::{
    self, BlockChangeCause, BlockChangedByEvent, BlockDropsEvent, Command, EntityRef, Flow, Hooks,
    HostSide, LevelHost, LevelTickPostEvent, PlayerDestroyedBlockEvent, RegisterCommandsEvent,
    RunModCommandEvent, ServerHost, ServerTickEvent, ServerTickPhase, Text, WorldEpoch,
};

pub mod runtime;

use runtime::{Breaker, Engine, Reader, Removal, Snapshot, opens_scan};

/// `#minecraft:logs`: the tag the original opens a scan for.
const LOGS: &str = "minecraft:logs";
/// `#minecraft:leaves`: the tag a candidate block must be a member of.
const LEAVES: &str = "minecraft:leaves";

/// Cross-hook state: the engine, the server-tick counter it schedules on, the world epoch the
/// state belongs to, and the removals waiting for their level's pass.
///
/// The macro boxes one `Default` instance for the session, and `Hooks` is `Send + Sync`, so the
/// state is a `Mutex` field and lives exactly as long as the session.
#[derive(Default)]
struct Core {
    /// The open attempt this state belongs to. A different epoch (a reopened or a new world)
    /// drops everything: the anchors of a closed world must never touch a later one's blocks.
    epoch: Option<WorldEpoch>,
    /// Our own running tick count, advanced once per running server tick. (The destroy hook has
    /// no tick in its event, so it stamps a break with the count the last server tick set.)
    tick: i64,
    engine: Engine,
    /// Removals decided by the engine, executed by the next pass of their own level.
    pending: Vec<Removal>,
    /// Positions of the removals being destroyed right now, matched in `block_drops`.
    watched: Vec<[i32; 3]>,
    /// Leaf drops where `block_drops` saw the breaking player, and where it did not.
    breaker_attached: usize,
    breaker_sourceless: usize,
}

#[derive(Default)]
struct Mod {
    core: Mutex<Core>,
}

impl Mod {
    fn core(&self) -> MutexGuard<'_, Core> {
        self.core
            .lock()
            .expect("accelerateddecay state lock poisoned")
    }
}

#[mod_api::horizon_mod]
impl Hooks for Mod {
    /// A player's break removed `event.state` at `event.pos`: open a felled-tree scan when the
    /// block is a member of the merged `#minecraft:logs` tag. The break itself is untouched.
    fn player_destroyed_block(
        &self,
        host: &mut dyn ServerHost,
        event: &mut PlayerDestroyedBlockEvent,
    ) {
        let Some(player) = host.players().acting_player() else {
            return;
        };
        let Some(dimension) = player.dimension(&*host) else {
            return;
        };
        // Unknown or unavailable tags answer false/None, which is "not a log": the original
        // leaves unsupported trees alone too.
        if host.block_in_tag(event.state.block(), LOGS) != Some(true) {
            return;
        }
        let dimension = dimension.to_string();
        let mut core = self.core();
        let tick = core.tick;
        core.engine
            .on_log_removed_by_player(&dimension, event.pos, tick, player.uuid());
    }

    /// A block changed for any cause: when a `#minecraft:logs` member became a
    /// non-log (an explosion, fire, a command, another mod's machine), open the
    /// same felled-tree scan the player hook opens. A player's own break is
    /// skipped: [`Hooks::player_destroyed_block`] already opened that merge, and
    /// a second anchor at the same position would reset its one-second delay.
    fn block_changed_by(&self, level: &dyn LevelHost, event: &mut BlockChangedByEvent<'_>) {
        let old_is_log = level.block_in_tag(event.old.block(), LOGS) == Some(true);
        let new_is_log = level.block_in_tag(event.new.block(), LOGS) == Some(true);
        if !opens_scan(old_is_log, new_is_log, breaker(event.cause)) {
            return;
        }
        let dimension = event.dimension.key().id();
        let mut core = self.core();
        let tick = core.tick;
        core.engine
            .on_log_removed(dimension, [event.pos.x, event.pos.y, event.pos.z], tick);
    }

    /// The start of a running authoritative tick: read the neighbourhoods the engine asks for and
    /// queue the leaves it declares ready. The level passes that follow write them.
    fn server_tick(&self, host: &mut dyn ServerHost, event: &mut ServerTickEvent<'_>) {
        // The end of the tick has nothing to do, and a frozen step does not advance the world.
        let ServerTickPhase::ServerTickStart {
            world_running: true,
        } = event.phase
        else {
            return;
        };
        let epoch = event.context.epoch;
        let mut core = self.core();
        if core.epoch != Some(epoch) {
            core.epoch = Some(epoch);
            core.tick = 0;
            core.engine = Engine::new();
            core.pending.clear();
        }
        core.tick += 1;
        let tick = core.tick;
        let mut reader = ServerReader { host };
        let removals = core.engine.step(tick, &mut reader);
        core.pending.extend(removals);
    }

    /// A level finished its tick pass, with that level in place: destroy this dimension's queued
    /// leaves as upstream breaks them — `Level.destroyBlock` with the breaking player (empty tool,
    /// as upstream's `Block.dropResources` call drops the leaf's loot with the player), plays the
    /// block-break particles and leaves the fluid's legacy block behind (water for a waterlogged
    /// leaf, air otherwise). The player reaches `block_drops` and `minecraft:block_destroy`.
    fn level_tick_post(&self, host: HostSide<'_>, event: &mut LevelTickPostEvent) {
        let HostSide::Server(host) = host else {
            return;
        };
        let Some(dimension) = event.level.dimension().id(&*host) else {
            return;
        };
        // Take this level's removals out under the lock, then write outside it: a world write
        // asks the game's other hooks, and no lock of ours is held while they run.
        let mut mine = Vec::new();
        {
            let mut core = self.core();
            let mut i = 0;
            while i < core.pending.len() {
                if core.pending[i].dimension == dimension {
                    mine.push(core.pending.swap_remove(i));
                } else {
                    i += 1;
                }
            }
        }
        self.core().watched = mine.iter().map(|r| r.pos).collect();
        for removal in mine {
            // The write belongs to this pass, but the decision was taken at ServerTickStart: the
            // cell may hold another block by now. Re-read it and destroy only the leaf the engine
            // decided on; `destroy_block` itself leaves the live cell's fluid legacy block.
            let live = read_live(&*host, event.level, removal.pos);
            let Some(_waterlogged) = runtime::confirm_removal(&removal, live.as_ref()) else {
                continue;
            };
            // A dead or absent breaker breaks nothing (upstream drops the
            // pending scan; `PlayerRef::destroy_block` refuses the same two
            // cases). A merge opened by any other cause has no breaker.
            let breaker = removal.breaker;
            let alive = breaker_alive(&*host, breaker);
            if !runtime::breaker_may_break(breaker, alive) {
                continue;
            }
            // `ee172b7` stamps `destroy_block_with_entity`: the live player reaches
            // `block_drops` (`breaker` and `breaker_entity`), the enchanted loot roll and
            // `minecraft:block_destroy`, matching upstream's `Block.dropResources(..., player)`.
            // A refusal (a breaker that went stale between the liveness read and the write)
            // falls back to the level-only break so the leaf is still removed.
            let breaker_entity = breaker_entity(&*host, breaker);
            let destroyed = event.level.destroy_block_with_entity(
                &mut *host,
                removal.pos,
                true,
                breaker_entity,
                None,
                false,
            );
            if !matches!(destroyed, Ok(Some(_))) {
                let _ = event
                    .level
                    .destroy_block(&mut *host, removal.pos, true, None, false);
            }
        }
    }

    /// Listen to leaf drops to prove which removals carried the breaking player.
    /// Counts only positions this port is destroying right now, so a player's own
    /// break of some other leaf cannot skew the attribution readout.
    fn block_drops(&self, level: &dyn LevelHost, event: &mut BlockDropsEvent<'_>) -> Flow {
        if level.block_in_tag(event.state.block(), LEAVES) != Some(true) {
            return Flow::Continue;
        }
        let pos = [event.pos.x, event.pos.y, event.pos.z];
        let mut core = self.core();
        if let Some(index) = core.watched.iter().position(|watched| *watched == pos) {
            core.watched.swap_remove(index);
            // The level break path names the entity, not the player's UUID:
            // `drop_resources_now` passes `breaker = None` to `block_drops`, while
            // `destroy_block_with_entity` supplies `breaker_entity` (the player).
            if event.breaker_entity.is_some() {
                core.breaker_attached += 1;
            } else {
                core.breaker_sourceless += 1;
            }
        }
        Flow::Continue
    }

    /// Declare `/accelerateddecay breaker`, the attribution readout.
    fn register_commands(&self, _host: &mut dyn ServerHost, event: &mut RegisterCommandsEvent<'_>) {
        event
            .commands
            .push(Command::new("accelerateddecay breaker"));
    }

    /// Answer `/accelerateddecay breaker` from the leaf-drop counts.
    fn run_mod_command(
        &self,
        host: &mut dyn ServerHost,
        event: &mut RunModCommandEvent<'_>,
    ) -> Flow {
        let path: Vec<&str> = event.command.literals.iter().map(String::as_str).collect();
        if path.as_slice() != ["accelerateddecay", "breaker"] {
            return Flow::Continue;
        }
        let core = self.core();
        let line = attribution_line(core.breaker_attached, core.breaker_sourceless);
        drop(core);
        let _ = host.commands().feedback(Text::literal(line));
        Flow::Cancel
    }
}

/// The breaker a `block_changed_by` cause names: a player's own action is
/// [`Breaker::Player`] (the destroy hook already opens that scan); everything
/// else - entity, explosion, fire, fluid, piston, natural, command, a mod,
/// unknown - is [`Breaker::Other`].
fn breaker(cause: &BlockChangeCause) -> Breaker {
    match cause {
        BlockChangeCause::Player { .. } => Breaker::Player,
        _ => Breaker::Other,
    }
}

/// The live state at `pos`, as a [`Snapshot`], for the pre-write re-check.
fn read_live(host: &dyn ServerHost, level: mod_api::LevelRef, pos: [i32; 3]) -> Option<Snapshot> {
    let state = level.block_state(host, pos)?;
    let text = host.block_state_string(state)?;
    Some(snapshot(&text))
}

/// The breaker's liveness as the world answers it: the online player with
/// that UUID, its living handle, and whether that handle is alive.
/// `Some(true)` alive, `Some(false)` dead, `None` when the merge has no
/// breaker, the player is no longer online, or the read is unavailable.
fn breaker_alive(host: &dyn ServerHost, breaker: Option<u128>) -> Option<bool> {
    let player = host.player(breaker?)?;
    host.living(player.entity())?.alive(host)
}

/// The live breaking player as an entity handle for `destroy_block_with_entity`.
fn breaker_entity(host: &dyn ServerHost, breaker: Option<u128>) -> Option<EntityRef> {
    Some(host.player(breaker?)?.entity())
}

/// The `/accelerateddecay breaker` readout line.
fn attribution_line(attached: usize, sourceless: usize) -> String {
    format!("accelerateddecay breaker: attached={attached} sourceless={sourceless}")
}

/// The engine's view of the server: a block is read through its dimension's level handle (which
/// reads the level in place *and* parked ones), and leaf membership through the merged server tag.
struct ServerReader<'a> {
    host: &'a mut dyn ServerHost,
}

impl Reader for ServerReader<'_> {
    fn read(&mut self, dimension: &str, pos: [i32; 3]) -> Option<Snapshot> {
        let level = self.host.level(dimension)?;
        let state = level.block_state(self.host, pos)?;
        // One canonical text carries the name and every property, as `/setblock` serializes it:
        // `minecraft:oak_leaves[distance=7,persistent=false,waterlogged=false]`.
        let text = self.host.block_state_string(state)?;
        Some(snapshot(&text))
    }

    fn is_leaves(&mut self, name: &str) -> bool {
        let Some(block) = self.host.block_key(name) else {
            return false;
        };
        self.host.block_in_tag(block, LEAVES).unwrap_or(false)
    }
}

/// The [`Snapshot`] a state's canonical text describes. A block without a property reads the
/// engine's "absent" value for it, exactly as the retired glue's `properties.get(..)` did.
fn snapshot(text: &str) -> Snapshot {
    let (name, properties) = text.split_once('[').unwrap_or((text, ""));
    let properties = properties.strip_suffix(']').unwrap_or(properties);
    let mut snapshot = Snapshot {
        name: name.to_owned(),
        distance: 0,
        persistent: false,
        waterlogged: false,
    };
    for pair in properties.split(',') {
        let Some((key, value)) = pair.split_once('=') else {
            continue;
        };
        match key {
            "distance" => snapshot.distance = value.parse().unwrap_or(0),
            "persistent" => snapshot.persistent = value == "true",
            "waterlogged" => snapshot.waterlogged = value == "true",
            _ => {}
        }
    }
    snapshot
}

#[cfg(test)]
mod tests {
    use super::{attribution_line, breaker, snapshot};
    use crate::runtime::Breaker;
    use mod_api::BlockChangeCause;

    #[test]
    fn a_ready_waterlogged_leaf_reads_every_property() {
        let read = snapshot("minecraft:oak_leaves[distance=7,persistent=false,waterlogged=true]");
        assert_eq!(read.name, "minecraft:oak_leaves");
        assert_eq!(read.distance, 7);
        assert!(!read.persistent);
        assert!(read.waterlogged);
    }

    #[test]
    fn a_state_without_properties_is_never_ready() {
        let read = snapshot("minecraft:stone");
        assert_eq!(read.name, "minecraft:stone");
        assert_eq!(read.distance, 0);
        assert!(!read.persistent);
        assert!(!read.waterlogged);
    }

    #[test]
    fn properties_are_read_in_any_order() {
        let read = snapshot("mymod:leaves[waterlogged=false,persistent=true,distance=3]");
        assert_eq!(read.name, "mymod:leaves");
        assert_eq!(read.distance, 3);
        assert!(read.persistent);
        assert!(!read.waterlogged);
    }

    #[test]
    fn a_player_cause_is_the_player_breaker_and_everything_else_is_other() {
        assert_eq!(
            breaker(&BlockChangeCause::Player { uuid: 7 }),
            Breaker::Player
        );
        for cause in [
            BlockChangeCause::Command,
            BlockChangeCause::Explosion {
                kind: None,
                uuid: None,
            },
            BlockChangeCause::Fire,
            BlockChangeCause::Mod {
                id: "mymod".to_owned(),
            },
            BlockChangeCause::Unknown,
        ] {
            assert_eq!(breaker(&cause), Breaker::Other, "{cause:?}");
        }
    }

    #[test]
    fn the_breaker_readout_reports_attached_and_sourceless_counts() {
        assert_eq!(
            attribution_line(6, 0),
            "accelerateddecay breaker: attached=6 sourceless=0"
        );
        assert_eq!(
            attribution_line(0, 3),
            "accelerateddecay breaker: attached=0 sourceless=3"
        );
    }
}
