#!/usr/bin/env bash
# In-game check for the Accelerated Decay port.
#
# Random ticks are turned OFF (gamerule random_tick_speed 0) for every phase
# but the natural-cause one, so vanilla leaf decay cannot fire: any leaf the
# port removes is provably its work. We fell a
# 3-log column, plant ready-to-decay leaves (distance 7, not persistent) in its
# old neighbours, and also one control leaf 10 blocks away that belongs to no
# felled tree. A second, separate column plants a *waterlogged* ready leaf:
# upstream replaces a leaf with its fluid's legacy block, so that position must
# read minecraft:water afterwards, not air. The run ends with a verdict: no leaf
# or log may be left in the box around the column, the control leaf must still
# be oak_leaves, and the waterlogged leaf's position must be water.
#
#   tools/e2e.sh            # uses the fast build under target/horizon-cargo
#   SELFTEST=1 tools/e2e.sh # repeats the scenario, then asserts that a removed
#                           # column leaf is still present: the run MUST fail
#                           # (exit 1), proving the verdict can fail.
#                           # (The hosted template sets REGFILTER_SELFTEST=1 for
#                           # this leg; it is honoured as an alias below.)
#
# A third phase fells a slab of 112 ready leaves and asserts their loot
# (oak_sapling / stick / apple item entities): upstream breaks each leaf with
# `Block.dropResources`, so a removal that drops nothing fails this run.
#
# A fourth phase fells a column with the console (`setblock ... air`, cause
# Command) and a fifth primes TNT beside a column (cause Explosion), asserting
# that the ready leaves around each also decay: the port opens a scan for any
# non-player cause, not just a player's break. A sixth phase ignites a log
# with flint and steel (cause Fire) and asserts the same; its leaves are
# waterlogged, which fire can never burn, so their removal is the scan's.
# A seventh phase pushes a log with a piston (cause Piston, no player) and
# asserts the ready waterlogged leaves sealed around its old position also
# decay, with in-box and outside controls.
#
# An eighth phase places a water source beside a torch and a log. The water
# really flows - it washes the torch, a #minecraft:washed_away_by_fluids
# member - but it can never enter the log's cell (a fluid only enters liquid
# containers and washed-tag blocks, and can_pass_through_wall refuses any
# full-block target), so the log survives and a sealed ready-leaf chain beside
# the washed cell must not decay: a fluid change of a non-log is not a log
# removal. The red run (an old_is_log mutation treating every Fluid change as
# a log removal) proves the sealed-chain assertion can fail.
#
# A self-trigger phase (first, so its assertion is attributable under a
# self-anchoring mutation) fells a column whose ready canopy is a 24-leaf arm
# reaching the search box's edge, with a sealed ready chain one step beyond it.
# The port's own removals are block changes too; if one of them opened a new
# scan, that scan's box would reach the chain and decay it. The arm must go
# (the scan ran) and the chain must stay.
#
# A ninth phase proves the Entity cause: a wither is summoned into a one-wide
# bedrock shaft, a log is planted in its break box and a sealed ready chain
# just outside it, then the wither is hurt by a command. Twenty ticks later it
# breaks every non-immune block in the box (WitherBoss.aiStep): the log goes
# (an entity's own block removal), and the chain decays only if that Entity
# change opened a scan. The sealed in-box control and the outside control
# stay. The wither is the one entity at this pin that can remove a log; the
# shaft pins its box, and difficulty easy keeps its side heads from idle
# volleys. The red run (an Entity-ignoring mutation in breaker()) proves the
# chain assertion can fail.
#
# A natural-cause phase (first, before any other scene) turns random ticks ON
# until one exposed ready leaf decays - the only Natural-caused block change in
# the scene, since vanilla random-ticks no log at all - then turns them OFF at
# once and only then plants a sealed ready chain inside the merge's one-second
# delay. A ready chain cannot be judged while random ticks are on (any ready
# leaf decays on its first random tick), so it is planted after the window; if
# the leaf decay wrongly opened a scan, the chain decays. The log under the
# same random ticks must survive: nothing in vanilla removes a log by a
# Natural cause.
#
# A dead-breaker phase (last: it kills the player) proves the liveness half of
# the break-event row. A player fells one log, then is killed inside the
# one-second delay. Upstream keeps the breaking player with the pending scan
# and drops it when that player is dead or absent at scan time
# (AcceleratedDecay.java:47-50); the pin's full-break route refuses the same
# two cases (PlayerRef::destroy_block). Every ready leaf around the log must
# stay, and the control leaf is untouched. A red run with the liveness check
# disabled removes them. The SELFTEST block flips this phase's assertion
# first. One log, not a column: each ctl call costs ticks, and the /kill must
# land inside the 20-tick delay.
#
# STATUS (SDK `0b14f8a`, 2026-11-18): the port is one flat `.hmod` built by
# `cargo horizon-mod build`, so this script needs a **launcher-built** game with
# the package installed in its instance:
#
#   horizon-launcher native-build . --instance <instance> --trust-native-code
#   GAME=<instance>/horizon-client CTL=<horizon-ctl> tools/e2e.sh
#
# The staged `target/horizon-cargo` path below and the old `--dev-mod content`
# leg are retired with the `.hnmod` container; the scenario and its assertions
# are unchanged.
#
# Needs the prepared 26.3 resources (RES) and a built horizon-client +
# horizon-ctl (or CTL/GAME overrides).
set -euo pipefail

# Hosted template env alias: its inverted leg sets REGFILTER_SELFTEST=1.
if [ "${REGFILTER_SELFTEST:-0}" = 1 ]; then
    SELFTEST=1
fi

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
PORT=$CLONE/ports/accelerateddecay
CTL=${CTL:-$PORT/target/horizon-cargo/fast/horizon-ctl}
GAME=${GAME:-$PORT/target/horizon-cargo/fast/horizon-client}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/tmp/opencode/accdecay-e2e.sock}

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d /tmp/opencode/accdecay-home.XXXXXX)
SHOT_DIR=${SHOT_DIR:-$SCRATCH/shots}
mkdir -p "$SHOT_DIR"
export HORIZON_HOME=$SCRATCH/game
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }

# The game keeps writing its world for a moment after `ctl quit`, so one
# rm -rf can race it ("Directory not empty") and, under set -e, fail a run
# whose every assertion passed. Retry briefly; a leftover scratch dir is
# harmless, a false red is not.
remove_scratch() {
    for _ in 1 2 3 4 5; do
        rm -rf "$SCRATCH" 2>/dev/null && return 0
        sleep 1
    done
    echo "warning: could not fully remove $SCRATCH (the game still holds it)" >&2
}

cleanup() {
    rc=$?
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    remove_scratch
    echo "EXIT:$rc"
}
trap cleanup EXIT

# The game writes worlds to ./saves relative to its working directory, so run
# it from the scratch home: every run then gets a fresh world instead of
# inheriting the last run's blocks and gamerules. A fixed seed keeps the test
# site the same from run to run.
cd "$SCRATCH"

echo "== launch (world AccDecayE2E) =="
"$CTL" --socket "$SOCK" launch \
    --game "$GAME" --world AccDecayE2E --seed 20261102 --creative --offscreen --wait \
    --resources "$RES"
ctl wait-ready 120

echo "== random ticks off; gamerule =="
ctl command "gamerule random_tick_speed 0"
ctl command "time set noon"

echo "== natural cause: a leaf decaying by a random tick must not open a scan =="
# Random ticks are the only Natural-caused block changes: a scheduled or
# random tick of a block that is neither fire nor a piston is scoped Natural
# (horizon-world/src/level/tick.rs: tick_cause), and nothing vanilla
# random-ticks a log - the one destructive random tick in this scene is a ready
# leaf's decay (Class::Leaves). So the exposed ready leaf is the natural event,
# and the log under the same random ticks is the question: if anything removed
# a log naturally, it would vanish too.
# The sealed chain is planted only AFTER random ticks are off: a ready leaf
# decays on the first random tick it gets, so a chain judged under them would
# prove nothing. It is planted within the merge's one-second delay (MERGE_DELAY
# 20 ticks) of the decay, so a scan wrongly opened by that decay still finds it
# ready and removes it.
ctl command "tp 380 150 0"
# The chunks around the player load over the following ticks; the first
# fill/setblock after a teleport otherwise answers "That position is not loaded".
ctl wait 20
ctl command "fill 370 149 -10 400 149 10 minecraft:stone"
ctl command "fill 370 150 -10 400 165 10 minecraft:air"
ctl command "setblock 382 150 0 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 390 150 0 minecraft:oak_log"
# The sealed pocket the chain is planted into once random ticks are off: its
# interior is exactly the chain box, and the separate carved cell is the in-box
# control (sealed, connected to nothing).
ctl command "fill 383 149 0 388 153 3 minecraft:stone"
ctl command "fill 383 150 1 384 152 2 minecraft:air"
ctl command "setblock 388 151 1 minecraft:air"
ctl wait 5
NAT_ANCHOR=$(ctl block 382 150 0)
echo "the ready leaf before random ticks: $NAT_ANCHOR"
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$NAT_ANCHOR" || ! grep -q 'distance=7' <<<"$NAT_ANCHOR"; then
    echo "FAIL: the ready leaf was not planted (the scene cannot test the natural cause)" >&2
    exit 1
fi
echo "== random ticks on: the ready leaf decays (a Natural change of a leaf, not a log removal) =="
ctl command "gamerule random_tick_speed 100"
NAT_DECAYED=0
NAT_LEAF=""
for _ in $(seq 1 400); do
    ctl wait 3
    NAT_LEAF=$(ctl block 382 150 0)
    if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$NAT_LEAF"; then
        NAT_DECAYED=1
        break
    fi
done
# Off at once: from here on only a scan could remove the chain.
ctl command "gamerule random_tick_speed 0"
echo "the ready leaf after random ticks: $NAT_LEAF"
if [ "$NAT_DECAYED" -ne 1 ]; then
    echo "FAIL: the ready leaf did not decay under random ticks (the scene cannot test the natural cause)" >&2
    exit 1
fi
ctl command "fill 383 150 1 384 152 2 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 388 151 1 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 376 150 -6 minecraft:oak_leaves[persistent=false,distance=7]"
ctl wait 5
NAT_CHAIN_BEFORE=$(ctl blocks 383 150 1 384 152 2)
echo "sealed chain planted (12 expected): $(grep -o ',"minecraft:oak_leaves' <<<"$NAT_CHAIN_BEFORE" | wc -l || true)"
if [ "$(grep -o ',"minecraft:oak_leaves' <<<"$NAT_CHAIN_BEFORE" | wc -l || true)" -ne 12 ]; then
    echo "FAIL: the sealed chain was not planted" >&2
    exit 1
fi
ctl wait 100
echo "== natural report =="
NAT_CHAIN=$(ctl blocks 383 150 1 384 152 2)
echo "sealed chain after the wait: $NAT_CHAIN"
NAT_LEFT=$(grep -o ',"minecraft:oak_leaves' <<<"$NAT_CHAIN" | wc -l || true)
NAT_CTL_IN=$(ctl block 388 151 1)
NAT_CTL_OUT=$(ctl block 376 150 -6)
NAT_LOG=$(ctl block 390 150 0)
NAT_ONE=$(ctl block 383 151 1)
echo "one sealed chain leaf after the wait: $NAT_ONE"
echo "in-box control leaf (sealed, unconnected): $NAT_CTL_IN"
echo "outside control leaf: $NAT_CTL_OUT"
echo "log under the same random ticks: $NAT_LOG"
if [ "$NAT_LEFT" -ne 12 ]; then
    echo "FAIL: $((12 - NAT_LEFT)) sealed ready leaf/leaves decayed after a natural leaf decay (a Natural change of a leaf opened a scan)" >&2
    exit 1
fi
if ! grep -q 'distance=7' <<<"$NAT_ONE"; then
    echo "FAIL: the sealed chain leaf is not ready (distance 7) - the assertion above proves nothing" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$NAT_CTL_IN"; then
    echo "FAIL: the sealed in-box control leaf is gone" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$NAT_CTL_OUT"; then
    echo "FAIL: the outside control leaf is gone" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_log"' <<<"$NAT_LOG"; then
    echo "FAIL: a log was removed by a Natural cause - re-open the Natural cause row (the port must then open a scan)" >&2
    exit 1
fi

echo "== self-trigger: the port's own leaf removals must not open a new scan =="
# A removal is itself a block change, written by the port. If the port opened
# a scan on its own write, the decay would amplify itself past the anchor's
# reach. SEARCH_RADIUS is 24, so: a 24-leaf ready arm runs from the felled
# column to the box's edge and a sealed ready chain sits one step beyond it.
# The column's scan removes the arm (the port's own writes really happen) but
# cannot enqueue the chain (outside its box); a scan anchored on any removed
# arm leaf has a box 24 further and would remove it. Teleport first: the arena
# is far from spawn and `fill`/`setblock` refuse unloaded chunks.
ctl command "tp 345 150 -3"
# The chunks around the player load over the following ticks; the first
# fill/setblock after a teleport otherwise answers "That position is not loaded".
ctl wait 20
ctl command "fill 325 149 -8 362 149 8 minecraft:stone"
ctl command "fill 325 150 -8 362 165 8 minecraft:air"
ctl command "fill 330 150 0 330 152 0 minecraft:oak_log"
ctl command "fill 331 150 0 354 150 0 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "fill 355 149 -1 357 152 1 minecraft:stone"
ctl command "setblock 355 150 0 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 355 151 0 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 357 151 0 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "fill 339 154 -1 341 156 1 minecraft:stone"
ctl command "setblock 340 155 0 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 340 150 -6 minecraft:oak_leaves[persistent=false,distance=7]"
ctl wait 5
SELF_ARM_BEFORE=$(ctl blocks 331 150 0 354 150 0)
echo "arm before the fall (24 ready leaves expected): $(grep -o ',"minecraft:oak_leaves' <<<"$SELF_ARM_BEFORE" | wc -l)"
SELF_CHAIN_BEFORE=""
for p in "355 150 0" "355 151 0"; do
    set -- $p
    SELF_CHAIN_BEFORE="$SELF_CHAIN_BEFORE $(ctl block $1 $2 $3)"
done
echo "sealed chain beside the felled column before the fall:$SELF_CHAIN_BEFORE"
if [ "$(grep -o ',"minecraft:oak_leaves' <<<"$SELF_ARM_BEFORE" | wc -l)" -ne 24 ] || [ "$(grep -o '"block":"minecraft:oak_leaves"' <<<"$SELF_CHAIN_BEFORE" | wc -l)" -ne 2 ]; then
    echo "FAIL: the self-trigger scene was not planted (arm or sealed chain missing)" >&2
    exit 1
fi
echo "== fell the column with the console (its scan then removes the arm) =="
ctl command "setblock 330 150 0 minecraft:air"
ctl command "setblock 330 151 0 minecraft:air"
ctl command "setblock 330 152 0 minecraft:air"
ctl wait 160
SELF_ARM=$(ctl blocks 331 150 0 354 150 0)
echo "arm after the scan: $(grep -o ',"minecraft:oak_leaves' <<<"$SELF_ARM" | wc -l) ready leaf/leaves left"
if grep -q ',"minecraft:oak_leaves' <<<"$SELF_ARM"; then
    echo "FAIL: the arm beside the felled column did not fully decay (the scan did not run, so the self-trigger check proves nothing)" >&2
    exit 1
fi
SELF_LEFT=0
for p in "355 150 0" "355 151 0"; do
    set -- $p
    ST=$(ctl block $1 $2 $3)
    echo "  sealed chain leaf $1,$2,$3 after the port's own removals: $ST"
    if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$ST" || ! grep -q 'distance=7' <<<"$ST"; then SELF_LEFT=$((SELF_LEFT + 1)); fi
done
SELF_CTL_IN=$(ctl block 340 155 0)
SELF_CTL_OUT=$(ctl block 340 150 -6)
echo "in-box control leaf (sealed, unconnected): $SELF_CTL_IN"
echo "outside control leaf: $SELF_CTL_OUT"
if [ "$SELF_LEFT" -ne 0 ]; then
    echo "FAIL: $SELF_LEFT sealed ready leaf/leaves decayed after the port's own removals (a self-caused write opened a scan: the decay amplified itself)" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$SELF_CTL_IN" || ! grep -q '"block":"minecraft:oak_leaves"' <<<"$SELF_CTL_OUT"; then
    echo "FAIL: a control leaf of the self-trigger scene is gone" >&2
    exit 1
fi
# The next phase builds at spawn: come back so its chunks are loaded again
# (a position far from the player unloads and its fill/setblock then refuses).
ctl command "tp 0 64 -2"
ctl wait 5

echo "== build a 3-log column, plant ready leaves around it, then fell it =="
ctl command "fill 0 64 0 0 66 0 minecraft:oak_log"
# Stand on the -z side, where no planted leaf covers a face of the column:
# `break` refuses a block whose faces are all hidden ("no face of block ...
# is visible from here"), and the three leaves at z=1 do exactly that from +z.
# A stone step keeps the player at the column's height (a bare `tp` drops him
# into whatever is below and out of sight of the top block); clearing the two
# cells in front of the column keeps the sight line free on any seed.
ctl command "fill -1 64 -2 1 66 -2 minecraft:air"
ctl command "fill 0 64 -1 0 66 -1 minecraft:air"
ctl command "fill -1 63 -2 1 63 -2 minecraft:stone"
ctl command "tp 0 64 -2"
ctl wait 10
# Leaves exist before the break, as in play: the log update and the engine's
# retries then see the same blocks.
for p in "0 64 1" "0 65 1" "0 66 1" "1 65 0" "-1 65 0" "0 67 0"; do
    set -- $p
    ctl command "setblock $1 $2 $3 minecraft:oak_leaves[persistent=false,distance=7]"
done
echo "== control leaf: no felled tree nearby =="
# Clear the control cells first: a generated tree would otherwise make the
# setblock a no-op ("Could not set the block" when the state is unchanged).
ctl command "fill 10 63 0 10 65 0 minecraft:air"
ctl command "setblock 10 64 0 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 10 63 0 minecraft:stone"

echo "== fell the column (player breaks -> destroy_block) =="
ctl command "tp 0 64 -2"
T0=$(ctl state | grep -o '"ticks":[0-9]*' | tail -1)
ctl break 0 64 0

echo "== early check: 13 ticks after the first break the leaf must still be there =="
# At this point only the bottom log is gone, so Horizon's distance chain has
# re-read the leaf as distance=2 (it is still next to the two standing logs):
# the engine must retry it, never remove it early. The 20-tick delay itself is
# pinned by the unit test (`first removal exactly 20 ticks after the break`);
# a ctl read lands ~15-19 ticks after the break here (call and chunk-update
# latency), too close to the boundary to time 6 vs 20 ticks in game.
ctl wait 13
EARLY=$(ctl block 0 64 1)
T1=$(ctl state | grep -o '"ticks":[0-9]*' | tail -1)
echo "tick markers: $T0 before the break, $T1 after the read"
echo "leaf at 0,64,1 thirteen ticks after the first break (must still be oak_leaves): $EARLY"
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$EARLY"; then
    echo "FAIL: a column leaf was removed before the 20-tick delay" >&2
    exit 1
fi

ctl break 0 65 0
ctl break 0 66 0

echo "== wait for the engine (delay 20 ticks, then budgets) =="
ctl wait 60

echo "== report =="
BOX=$(ctl blocks -2 62 -2 2 70 2)
echo "$BOX"
echo "-- control block (must still be oak_leaves):"
CONTROL=$(ctl block 10 64 0)
echo "$CONTROL"

echo "== verdict =="
if grep -q '"minecraft:oak_leaves' <<<"$BOX" || grep -q '"minecraft:oak_log' <<<"$BOX"; then
    echo "FAIL: a leaf or a log is left in the box around the felled column" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$CONTROL"; then
    echo "FAIL: the control leaf is gone" >&2
    exit 1
fi

echo "== breaker attribution: leaf drops carry the player who felled the log =="
# At ee172b7 `LevelRef::destroy_block_with_entity` attaches the breaking player
# to the leaf's `block_drops` event (`breaker_entity`) and the
# `minecraft:block_destroy` game event, as upstream's
# `Block.dropResources(..., player, empty)` does. The 24 sourceless drops in the
# readout are the earlier self-trigger phase's console-felled arm (no player);
# this phase removed six leaves for a player, so `attached` must be >= 6. With
# the old level-only `destroy_block` the readout answers attached=0.
BREAKER=$(ctl command "/accelerateddecay breaker")
echo "breaker readout: $BREAKER"
ATTACHED=$(grep -o 'attached=[0-9]*' <<<"$BREAKER" | head -1 | cut -d= -f2)
[ -n "$ATTACHED" ] || ATTACHED=0
if [ "$ATTACHED" -lt 6 ]; then
    echo "FAIL: only $ATTACHED leaf drops carried the breaking player (destroy_block_with_entity not used)" >&2
    exit 1
fi
# Visual evidence, in the same default e2e leg (owner ruling 2026-12-19).
ctl wait 5
ctl screenshot "$SHOT_DIR/accelerateddecay-leaf-decay.png" \
    || { echo "FAIL: screenshot leg captured no frame (offscreen)" >&2; exit 1; }
echo "screenshot: accelerateddecay-leaf-decay.png (the felled column and cleared canopy)"

echo "== waterlogged leaf: second felled column on an elevated stone arena =="
# Upstream breaks a leaf into its fluid's legacy block, so a waterlogged leaf
# must leave minecraft:water (not air). The arena is built in the air at y=149
# so no generated terrain can fall into the water or replace it: the water cell
# is enclosed by stone on every side but the felled log's face.
ctl command "fill 36 149 -12 48 149 12 minecraft:stone"
ctl command "fill 36 150 -12 48 172 12 minecraft:air"
ctl command "fill 40 150 6 40 152 6 minecraft:oak_log"
ctl command "setblock 41 150 6 minecraft:stone"
ctl command "setblock 42 151 6 minecraft:stone"
ctl command "setblock 41 152 6 minecraft:stone"
ctl command "setblock 41 151 5 minecraft:stone"
ctl command "setblock 41 151 7 minecraft:stone"
ctl command "setblock 41 151 6 minecraft:oak_leaves[persistent=false,distance=7,waterlogged=true]"
echo "== waterlogged control: same leaf, but no felled column nearby =="
# This leaf proves the water above comes from the break and the engine: with
# random ticks off, an untouched waterlogged leaf stays a leaf (a drain/decay
# would fail this check).
ctl command "setblock 36 150 -8 minecraft:oak_leaves[persistent=false,distance=7,waterlogged=true]"
# A `block` read straight after a `command` sees the pre-command chunk, so let
# a few ticks pass before reading the state back (dry leaves behave the same).
ctl wait 5
WATER_BEFORE=$(ctl block 41 151 6)
echo "waterlogged leaf before the break: $WATER_BEFORE"
if ! grep -q 'waterlogged=true' <<<"$WATER_BEFORE"; then
    echo "FAIL: the waterlogged test leaf was not planted" >&2
    exit 1
fi
WATER_CTL_BEFORE=$(ctl block 36 150 -8)
echo "waterlogged control before the break: $WATER_CTL_BEFORE"
if ! grep -q 'waterlogged=true' <<<"$WATER_CTL_BEFORE"; then
    echo "FAIL: the waterlogged control leaf was not planted" >&2
    exit 1
fi
ctl command "tp 40 150 4"
ctl wait 10
ctl break 40 150 6
ctl break 40 151 6
ctl break 40 152 6
ctl wait 60
WATER=$(ctl block 41 151 6)
echo "waterlogged leaf position after the scan: $WATER"
if ! grep -q '"block":"minecraft:water"' <<<"$WATER"; then
    echo "FAIL: a waterlogged leaf did not become water" >&2
    exit 1
fi
WATER_CTL=$(ctl block 36 150 -8)
echo "waterlogged control after the scan (must still be oak_leaves): $WATER_CTL"
if grep -q '"block":"minecraft:water"' <<<"$WATER_CTL" || ! grep -q '"block":"minecraft:oak_leaves"' <<<"$WATER_CTL"; then
    echo "FAIL: the untouched waterlogged control leaf did not stay a leaf" >&2
    exit 1
fi

echo "== loot drops: a felled slab of ready leaves drops its loot =="
# Upstream breaks each leaf (`Block.dropResources` with the breaking player
# and an empty tool, `AcceleratedDecay.java:124-125`): saplings/sticks/apples
# must appear as item entities on the stone below. 112 ready leaves make
# P(no drop) < 0.1% at vanilla's ~7.4% any-drop chance per leaf. The slab
# stands north of the column (z=0..3) so the column's south face stays
# visible to `ctl break`; the player stands 3 blocks south of the slab, out
# of pickup reach of the items that land on the stone.
ctl command "fill -46 149 -8 -30 149 8 minecraft:stone"
ctl command "fill -46 150 -8 -30 165 8 minecraft:air"
ctl command "fill -41 150 0 -35 153 3 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "fill -38 150 0 -38 152 0 minecraft:oak_log"
ctl command "tp -38 150 -3"
ctl wait 10
ctl break -38 150 0
ctl break -38 151 0
ctl break -38 152 0
ctl wait 120
SLAB=$(ctl blocks -41 150 0 -35 153 3)
echo "slab box after the scan: $SLAB"
if grep -q '"minecraft:oak_leaves' <<<"$SLAB" || grep -q '"minecraft:oak_log' <<<"$SLAB"; then
    echo "FAIL: a slab leaf or a slab log is left after the scan" >&2
    exit 1
fi
ITEMS=$(ctl entities 16 minecraft:item)
echo "item entities near the slab: $ITEMS"
LOOT_COUNT=$(grep -o '"item":"minecraft:\(oak_sapling\|stick\|apple\)"' <<<"$ITEMS" | wc -l) || true
echo "loot item entities (oak_sapling/stick/apple) near the slab: $LOOT_COUNT"
if [ "$LOOT_COUNT" -lt 1 ]; then
    echo "FAIL: no leaf loot dropped from the felled slab (observed $LOOT_COUNT oak_sapling/stick/apple item entities; the removal drops nothing)" >&2
    exit 1
fi

echo "== non-player log removal: a console-felled column opens the same scan =="
# Upstream only hears the player's break. This port also opens a scan when a
# `#minecraft:logs` block is replaced by a non-log for any other cause
# (`block_changed_by`: command, explosion, fire, a machine), while the
# player's own breaks stay the destroy hook's. A stone arena at y=149 in the
# air keeps generated terrain out of the scene. The five leaves are a
# connected chain around the column, so the 26-neighbour flood (which only
# expands through leaves) can reach every one of them.
ctl command "fill 100 149 -10 120 149 10 minecraft:stone"
ctl command "fill 100 150 -10 120 165 10 minecraft:air"
ctl command "fill 110 150 0 110 152 0 minecraft:oak_log"
for p in "111 150 0" "111 151 0" "111 152 0" "110 153 0" "109 151 0"; do
    set -- $p
    ctl command "setblock $1 $2 $3 minecraft:oak_leaves[persistent=false,distance=7]"
done
echo "== console-fall control leaf: no felled column nearby =="
ctl command "setblock 104 150 -6 minecraft:oak_leaves[persistent=false,distance=7]"
# Stand on the arena: the scan's world reads forget positions in unloaded
# chunks, so the column's chunks must be loaded around the player.
ctl command "tp 106 150 0"
ctl wait 5
CMD_LEAVES_BEFORE=""
for p in "111 150 0" "111 151 0" "111 152 0" "110 153 0" "109 151 0"; do
    set -- $p
    CMD_LEAVES_BEFORE="$CMD_LEAVES_BEFORE $(ctl block $1 $2 $3)"
done
echo "console column leaves before the fall:$CMD_LEAVES_BEFORE"
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$CMD_LEAVES_BEFORE" || [ "$(grep -o '"block":"minecraft:oak_leaves"' <<<"$CMD_LEAVES_BEFORE" | wc -l)" -ne 5 ]; then
    echo "FAIL: the console column's test leaves were not all planted" >&2
    exit 1
fi
echo "== fell the column with the console (cause Command, not a player break) =="
ctl command "setblock 110 150 0 minecraft:air"
ctl command "setblock 110 151 0 minecraft:air"
ctl command "setblock 110 152 0 minecraft:air"
ctl wait 60
CMD_BOX=$(ctl blocks 108 150 -1 112 154 1)
echo "$CMD_BOX"
CMD_CTL=$(ctl block 104 150 -6)
echo "console-fall control leaf after the scan (must still be oak_leaves): $CMD_CTL"
if grep -q '"minecraft:oak_leaves' <<<"$CMD_BOX"; then
    echo "FAIL: a leaf is left around the console-felled column (a non-player log removal did not open a scan)" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$CMD_CTL"; then
    echo "FAIL: the console-fall control leaf is gone" >&2
    exit 1
fi

echo "== explosion-felled column: a TNT blast opens the same scan =="
# The command phase proved the Command cause; this phase proves Explosion.
# The five connected ready leaves sit in a stone-sealed chamber beside the
# column: the scan only needs 26-neighbour adjacency, so the chamber can be
# closed, and a closed chamber means every blast ray spends stone (resistance
# 6) before it can reach a leaf - a blast that removed them would prove
# nothing about the scan. A sixth ready leaf sealed in the same chamber but
# connected to nothing is the in-box control: if the blast were eating
# chamber leaves, it would go too. The TNT is primed by an adjacent redstone
# block (no player involved), and the log column must be gone afterwards.
ctl command "fill 140 149 -10 165 149 10 minecraft:stone"
ctl command "fill 140 150 -10 165 155 10 minecraft:air"
ctl command "fill 152 150 -1 156 154 3 minecraft:stone"
ctl command "fill 152 150 0 152 152 0 minecraft:oak_log"
for p in "153 152 0" "154 152 0" "154 153 0" "153 153 0" "154 153 1"; do
    set -- $p
    ctl command "setblock $1 $2 $3 minecraft:oak_leaves[persistent=false,distance=7]"
done
ctl command "setblock 155 150 2 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 144 150 -6 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "tp 146 150 4"
ctl wait 5
EXP_BEFORE=""
for p in "153 152 0" "154 152 0" "154 153 0" "153 153 0" "154 153 1"; do
    set -- $p
    EXP_BEFORE="$EXP_BEFORE $(ctl block $1 $2 $3)"
done
echo "explosion column leaves before the blast:$EXP_BEFORE"
if [ "$(grep -o '"block":"minecraft:oak_leaves"' <<<"$EXP_BEFORE" | wc -l)" -ne 5 ]; then
    echo "FAIL: the explosion column's test leaves were not all planted" >&2
    exit 1
fi
ctl command "setblock 150 150 0 minecraft:tnt"
ctl command "setblock 149 150 0 minecraft:redstone_block"
ctl wait 2
TNT_LEFT=$(ctl block 150 150 0)
echo "the TNT block after the redstone prime (must be gone): $TNT_LEFT"
if grep -q '"block":"minecraft:tnt"' <<<"$TNT_LEFT"; then
    echo "FAIL: the TNT was not primed by the adjacent redstone block" >&2
    exit 1
fi
ctl wait 160
echo "== explosion report =="
EXP_BOX=$(ctl blocks 152 150 -1 156 154 3)
echo "$EXP_BOX"
EXP_LEFT=0
for p in "153 152 0" "154 152 0" "154 153 0" "153 153 0" "154 153 1"; do
    set -- $p
    ST=$(ctl block $1 $2 $3)
    echo "  leaf $1,$2,$3 after the blast: $ST"
    if grep -q '"block":"minecraft:oak_leaves"' <<<"$ST"; then
        EXP_LEFT=$((EXP_LEFT + 1))
    fi
done
EXP_CTL_IN=$(ctl block 155 150 2)
EXP_CTL_OUT=$(ctl block 144 150 -6)
EXP_LOG=$(ctl block 152 151 0)
echo "in-box control leaf (sealed, unconnected) after the scan: $EXP_CTL_IN"
echo "outside control leaf after the scan: $EXP_CTL_OUT"
echo "log column centre after the blast: $EXP_LOG"
if grep -q '"block":"minecraft:oak_log"' <<<"$EXP_LOG"; then
    echo "FAIL: the TNT blast did not remove the log column" >&2
    exit 1
fi
if [ "$EXP_LEFT" -ne 0 ]; then
    echo "FAIL: $EXP_LEFT leaf/leaves are left around the explosion-felled column (an explosion did not open a scan)" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$EXP_CTL_IN"; then
    echo "FAIL: the sealed in-box control leaf is gone (the blast reached the chamber; the removal is not attributable to the scan)" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$EXP_CTL_OUT"; then
    echo "FAIL: the outside control leaf is gone" >&2
    exit 1
fi

echo "== fire-burned log: a burning log opens the same scan =="
# The command phase proved Command and the explosion phase Explosion; this
# phase proves Fire: one log is ignited with flint and steel (a player
# interact, cause Fire) and the ready leaves around it must decay once the
# fire consumes it. One log, not a column: a leaf's `distance` is recomputed
# from the nearest standing log, so around a column the leaves read 1..3 and
# are not "ready" until every log is gone (measured in the red run: 1000+
# ticks per log, and the chain stays blocked while any log stands). One log
# burns once and leaves no log within six steps, so all five leaves reach
# distance 7 in the same update. The five chain leaves are all direct
# 26-neighbours of that log and *waterlogged* on purpose: FireBlock.getBurnOdds
# is 0 for a waterlogged state (the pin's fire_odds returns (0, 0) for it), so
# fire can never remove them - any removal is the port's scan, and a run
# without the Fire cause keeps all five, which makes the assertion
# fail-capable. The chamber is stone-sealed (the scan needs only 26-neighbour
# adjacency), with one unconnected ready leaf inside as the in-box control and
# one outside the fire's reach as the outside control.
ctl command "fill 170 149 -10 200 149 10 minecraft:stone"
ctl command "fill 170 150 -10 200 165 10 minecraft:air"
ctl command "weather clear"
ctl command "fill 181 150 -2 183 153 2 minecraft:stone"
ctl command "setblock 180 150 0 minecraft:oak_log"
for p in "181 150 0" "181 151 0" "181 150 1" "181 151 1" "181 150 -1"; do
    set -- $p
    ctl command "setblock $1 $2 $3 minecraft:oak_leaves[persistent=false,distance=7,waterlogged=true]"
done
ctl command "setblock 183 152 -1 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 174 150 -6 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "tp 178 150 0"
ctl give minecraft:flint_and_steel 1
ctl wait 5
ctl select minecraft:flint_and_steel
FIRE_BEFORE=""
for p in "181 150 0" "181 151 0" "181 150 1" "181 151 1" "181 150 -1"; do
    set -- $p
    FIRE_BEFORE="$FIRE_BEFORE $(ctl block $1 $2 $3)"
done
echo "fire chain leaves before the ignition:$FIRE_BEFORE"
if [ "$(grep -o '"block":"minecraft:oak_leaves"' <<<"$FIRE_BEFORE" | wc -l)" -ne 5 ]; then
    echo "FAIL: the fire phase's chain leaves were not all planted" >&2
    exit 1
fi
ctl interact 180 150 0 west
ctl wait 5
FIRE_AT=$(ctl block 179 150 0)
echo "the fire beside the log after the flint-and-steel interact: $FIRE_AT"
if ! grep -q '"block":"minecraft:fire"' <<<"$FIRE_AT"; then
    echo "FAIL: the flint-and-steel interact did not place a fire beside the log" >&2
    exit 1
fi
# Fire burns its neighbours on its *scheduled* tick (30-40 ticks apart), so
# random_tick_speed 0 does not stop it; each attempt is a probability (the log's
# burn odds 5 against chance 300 per direction, ~1.7% every ~35 ticks), so wait
# in bounded rounds until the ignited log is gone. 100 rounds (10,000 ticks)
# leave ~0.8% failure instead of the ~30% of 25 rounds (measured flake: run
# 50419738845 failed here after 2500 ticks without a burn).
FIRE_BURNED=0
FIRE_LOG=""
for _ in $(seq 1 100); do
    ctl wait 100
    FIRE_LOG=$(ctl block 180 150 0)
    if ! grep -q '"block":"minecraft:oak_log"' <<<"$FIRE_LOG"; then
        FIRE_BURNED=1
        break
    fi
    # Fire burns out after a while; keep one beside the log so a burned-out
    # attempt does not end the phase with the log still standing.
    if ! grep -q '"block":"minecraft:fire"' <<<"$(ctl block 179 150 0)"; then
        ctl command "setblock 179 150 0 minecraft:fire"
    fi
done
echo "the ignited log after the fire: $FIRE_LOG"
if [ "$FIRE_BURNED" -ne 1 ]; then
    echo "FAIL: the ignited log did not burn within 10000 ticks (fire ticks on a schedule even with random ticks off)" >&2
    exit 1
fi
ctl wait 160
echo "== fire report =="
FIRE_LEFT=0
for p in "181 150 0" "181 151 0" "181 150 1" "181 151 1" "181 150 -1"; do
    set -- $p
    ST=$(ctl block $1 $2 $3)
    echo "  fire chain leaf $1,$2,$3 after the scan: $ST"
    if grep -q '"block":"minecraft:oak_leaves"' <<<"$ST"; then FIRE_LEFT=$((FIRE_LEFT + 1)); fi
done
FIRE_CTL_IN=$(ctl block 183 152 -1)
FIRE_CTL_OUT=$(ctl block 174 150 -6)
echo "in-box control leaf (sealed, unconnected) after the fire: $FIRE_CTL_IN"
echo "outside control leaf after the fire: $FIRE_CTL_OUT"
if [ "$FIRE_LEFT" -ne 0 ]; then
    echo "FAIL: $FIRE_LEFT leaf/leaves are left around the fire-burned log (fire did not open a scan)" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$FIRE_CTL_IN"; then
    echo "FAIL: the sealed in-box control leaf is gone (the fire reached the chamber; the removal is not attributable to the scan)" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$FIRE_CTL_OUT"; then
    echo "FAIL: the outside control leaf is gone" >&2
    exit 1
fi

echo "== piston-pushed log: a piston move opens the same scan =="
# The command phase proved Command, the explosion phase Explosion and the fire
# phase Fire; this phase proves Piston. A piston at 220,150,0 faces east and
# pushes the log at 221,150,0 into a sealed cell at 222,150,0 - no player: the
# redstone block placed beside the base powers it. The five ready leaves are
# waterlogged and embedded in a stone mass beside the log's old position, each
# a 26-neighbour of that position or of another chain leaf: the scan needs only
# 26-neighbour adjacency, so the chamber can be closed, and a closed chamber
# means the piston cannot move the leaves - any removal is the scan's. A
# waterlogged leaf leaves water behind (the port's fluid legacy block), a
# marker no other cause in this scene can produce. The in-box control is sealed
# in the same mass but connected to nothing; the outside control stands on the
# open arena. The sealed cell at the destination keeps every chain leaf out of
# the landed log's distance chain, so they stay "ready" (distance 7) after the
# push.
ctl command "fill 210 149 -10 240 149 10 minecraft:stone"
ctl command "fill 210 150 -10 240 165 10 minecraft:air"
ctl command "fill 219 149 1 225 154 3 minecraft:stone"
ctl command "setblock 220 150 0 minecraft:piston[facing=east]"
ctl command "setblock 221 150 0 minecraft:oak_log"
ctl command "setblock 223 150 0 minecraft:stone"
ctl command "setblock 222 151 0 minecraft:stone"
ctl command "setblock 222 150 -1 minecraft:stone"
for p in "221 150 1" "220 150 1" "220 151 1" "221 151 1" "221 152 1"; do
    set -- $p
    ctl command "setblock $1 $2 $3 minecraft:oak_leaves[persistent=false,distance=7,waterlogged=true]"
done
ctl command "setblock 224 153 2 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 214 150 -6 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "tp 215 150 2"
ctl wait 5
PISTON_BEFORE=""
for p in "221 150 1" "220 150 1" "220 151 1" "221 151 1" "221 152 1"; do
    set -- $p
    PISTON_BEFORE="$PISTON_BEFORE $(ctl block $1 $2 $3)"
done
echo "piston chain leaves before the push:$PISTON_BEFORE"
if [ "$(grep -o '"block":"minecraft:oak_leaves"' <<<"$PISTON_BEFORE" | wc -l)" -ne 5 ]; then
    echo "FAIL: the piston phase's chain leaves were not all planted" >&2
    exit 1
fi
echo "== power the piston (redstone block beside the base, no player) =="
ctl command "setblock 219 150 0 minecraft:redstone_block"
PISTON_MOVED=0
for _ in 1 2 3 4 5; do
    ctl wait 10
    PISTON_SRC=$(ctl block 221 150 0)
    PISTON_LOG=$(ctl block 222 150 0)
    if ! grep -q '"block":"minecraft:oak_log"' <<<"$PISTON_SRC" && grep -q '"block":"minecraft:oak_log"' <<<"$PISTON_LOG"; then
        PISTON_MOVED=1
        break
    fi
done
echo "the log's old position after the push (must not be oak_log): $PISTON_SRC"
echo "the log's new position after the push (must be oak_log): $PISTON_LOG"
if [ "$PISTON_MOVED" -ne 1 ]; then
    echo "FAIL: the piston did not move the log (the scenario cannot test the cause)" >&2
    exit 1
fi
ctl wait 120
echo "== piston report =="
PISTON_LEFT=0
for p in "221 150 1" "220 150 1" "220 151 1" "221 151 1" "221 152 1"; do
    set -- $p
    ST=$(ctl block $1 $2 $3)
    echo "  piston chain leaf $1,$2,$3 after the scan: $ST"
    if grep -q '"block":"minecraft:oak_leaves"' <<<"$ST"; then PISTON_LEFT=$((PISTON_LEFT + 1)); fi
done
PISTON_CTL_IN=$(ctl block 224 153 2)
PISTON_CTL_OUT=$(ctl block 214 150 -6)
echo "in-box control leaf (sealed, unconnected) after the piston: $PISTON_CTL_IN"
echo "outside control leaf after the piston: $PISTON_CTL_OUT"
if [ "$PISTON_LEFT" -ne 0 ]; then
    echo "FAIL: $PISTON_LEFT leaf/leaves are left around the piston-moved log (a piston move did not open a scan)" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$PISTON_CTL_IN"; then
    echo "FAIL: the sealed in-box control leaf is gone (the piston reached the chamber; the removal is not attributable to the scan)" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$PISTON_CTL_OUT"; then
    echo "FAIL: the outside control leaf is gone" >&2
    exit 1
fi
echo "== fluid beside a log: water washes a torch but never a log, and opens no scan =="
# The earlier phases proved Command, Explosion, Fire and Piston. A fluid can
# never change a log: spread targets must be liquid containers or members of
# #minecraft:washed_away_by_fluids, and can_pass_through_wall refuses any
# full-block target (horizon-world/src/level/fluids.rs) - a log is a full block
# and neither a container nor washed. So this phase proves the nearest facts in
# game: the water really flows (it washes the torch), the log beside it
# survives, and a sealed ready chain next to the washed cell does not decay.
ctl command "fill 250 149 -10 280 149 10 minecraft:stone"
ctl command "fill 250 150 -10 280 165 10 minecraft:air"
ctl command "setblock 263 150 0 minecraft:oak_log"
for p in "263 151 0" "264 151 0" "264 150 0" "263 150 -1"; do
    set -- $p
    ctl command "setblock $1 $2 $3 minecraft:oak_leaves[persistent=false,distance=7]"
done
ctl command "setblock 262 150 1 minecraft:torch"
# A sealed 2-leaf ready chain one step from the torch cell: stone seals its
# distance updates, so only a scan that wrongly opened on the fluid change
# could reach it.
ctl command "fill 259 150 0 261 152 2 minecraft:stone"
ctl command "setblock 261 150 1 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 261 151 1 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 256 150 -6 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "tp 258 150 0"
ctl wait 5
FLUID_TORCH_BEFORE=$(ctl block 262 150 1)
echo "torch before the flow: $FLUID_TORCH_BEFORE"
if ! grep -q '"block":"minecraft:torch"' <<<"$FLUID_TORCH_BEFORE"; then
    echo "FAIL: the torch was not planted (the scene cannot test the fluid cause)" >&2
    exit 1
fi
echo "== let the water flow (a source beside the torch and the log) =="
ctl command "setblock 262 150 0 minecraft:water"
ctl wait 60
echo "== fluid report =="
FLUID_SRC=$(ctl block 262 150 0)
FLUID_TORCH=$(ctl block 262 150 1)
FLUID_LOG=$(ctl block 263 150 0)
echo "water source: $FLUID_SRC"
echo "torch cell after the flow (must not be torch): $FLUID_TORCH"
echo "log beside the water: $FLUID_LOG"
SEAL_LEFT=0
for p in "261 150 1" "261 151 1"; do
    set -- $p
    ST=$(ctl block $1 $2 $3)
    echo "  sealed chain leaf $1,$2,$3 after the flow: $ST"
    if grep -q '"block":"minecraft:oak_leaves"' <<<"$ST"; then SEAL_LEFT=$((SEAL_LEFT + 1)); fi
done
FLUID_CTL=$(ctl block 256 150 -6)
echo "outside control leaf: $FLUID_CTL"
if ! grep -q '"block":"minecraft:water' <<<"$FLUID_SRC"; then
    echo "FAIL: the water source is gone" >&2
    exit 1
fi
if grep -q '"block":"minecraft:torch"' <<<"$FLUID_TORCH"; then
    echo "FAIL: the water never reached the torch (the scene cannot test the fluid cause)" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_log"' <<<"$FLUID_LOG"; then
    echo "FAIL: a fluid replaced the log at this pin - re-open the Fluid cause row (the port must then open a scan)" >&2
    exit 1
fi
if [ "$SEAL_LEFT" -ne 2 ]; then
    echo "FAIL: $((2 - SEAL_LEFT)) sealed ready leaf/leaves decayed although no log was removed (a fluid change opened a spurious scan)" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$FLUID_CTL"; then
    echo "FAIL: the outside control leaf is gone" >&2
    exit 1
fi

echo "== entity-removed log: a wither's block breaking opens the same scan =="
# The earlier phases proved Command, Explosion, Fire, Piston and Fluid. An
# entity's own block removal is the last player-free family, and the wither is
# the one entity at this pin that can remove a LOG: twenty ticks after it is
# hurt it breaks every block in the box around it that is not in
# #minecraft:wither_immune (WitherBoss.aiStep). It is summoned into a one-wide
# bedrock shaft, so that box is fixed: the log stands in it, the sealed ready
# chain beside it lies one step outside it. The chain decays only if the
# Entity cause opened a scan; the sealed unconnected leaf is the in-box
# control, the leaf on the open arena the outside one. Difficulty easy keeps
# the side heads from idle volleys (they need Normal or Hard) and the shaft is
# sealed, so the only thing that can reach the scene is the wither's break.
ctl command "fill 290 149 -10 320 149 10 minecraft:stone"
ctl command "fill 290 150 -10 320 165 10 minecraft:air"
ctl command "difficulty easy" 2>/dev/null || true
# The shaft is one wide and five high: the wither is 0.9 x 3.5, so its feet
# stay in floor 150 or 151 and its box (feet..feet+3) always holds y=152.
ctl command "fill 298 149 -2 302 155 2 minecraft:bedrock"
ctl command "fill 300 150 0 300 154 0 minecraft:air"
ctl command "summon minecraft:wither 300.5 150.0 0.5"
ctl command "tp 296 150 0"
# A summoned wither may start an invulnerable charge whose end is a power-7
# blast; the bedrock shell contains it. Wait the longest charge out, then hurt
# it twice on the still-empty shaft so the break clock is spent on bedrock
# before the scene is planted.
ctl wait 240
ctl command "damage @e[type=minecraft:wither,limit=1] 1" || true
ctl wait 30
ctl command "damage @e[type=minecraft:wither,limit=1] 1" || true
ctl wait 30
ctl command "setblock 301 152 0 minecraft:oak_log"
# The pocket: stone everywhere around the chain, so its distance stays 7.
ctl command "fill 302 149 -1 304 155 1 minecraft:stone"
ctl command "setblock 302 152 0 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 302 151 0 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 304 153 0 minecraft:oak_leaves[persistent=false,distance=7]"
ctl command "setblock 290 150 -6 minecraft:oak_leaves[persistent=false,distance=7]"
ctl wait 5
WITHER_LOG_BEFORE=$(ctl block 301 152 0)
WITHER_CHAIN_BEFORE=""
for p in "302 152 0" "302 151 0"; do
    set -- $p
    WITHER_CHAIN_BEFORE="$WITHER_CHAIN_BEFORE $(ctl block $1 $2 $3)"
done
echo "log in the wither's box before the break: $WITHER_LOG_BEFORE"
echo "sealed chain leaves before the break:$WITHER_CHAIN_BEFORE"
if ! grep -q '"block":"minecraft:oak_log"' <<<"$WITHER_LOG_BEFORE" || [ "$(grep -o '"block":"minecraft:oak_leaves"' <<<"$WITHER_CHAIN_BEFORE" | wc -l)" -ne 2 ]; then
    echo "FAIL: the wither scene was not planted (the scene cannot test the entity cause)" >&2
    exit 1
fi
echo "== hurt the wither once (a command, no player hit): its break clock runs out =="
ctl command "damage @e[type=minecraft:wither,limit=1] 1" || true
ctl wait 60
WITHER_LOG_AFTER=$(ctl block 301 152 0)
echo "log in the wither's box after the break: $WITHER_LOG_AFTER"
if grep -q '"block":"minecraft:oak_log"' <<<"$WITHER_LOG_AFTER"; then
    echo "FAIL: the wither did not remove the log (the scene cannot test the entity cause)" >&2
    exit 1
fi
CHAIN_LEFT=0
for p in "302 152 0" "302 151 0"; do
    set -- $p
    ST=$(ctl block $1 $2 $3)
    echo "  sealed chain leaf $1,$2,$3 after the wither's break: $ST"
    if grep -q '"block":"minecraft:oak_leaves"' <<<"$ST"; then CHAIN_LEFT=$((CHAIN_LEFT + 1)); fi
done
WITHER_CTL_IN=$(ctl block 304 153 0)
WITHER_CTL_OUT=$(ctl block 290 150 -6)
echo "in-box control leaf (sealed, unconnected) after the break: $WITHER_CTL_IN"
echo "outside control leaf after the break: $WITHER_CTL_OUT"
if [ "$CHAIN_LEFT" -ne 0 ]; then
    echo "FAIL: $CHAIN_LEFT sealed ready leaf/leaves are left after an entity removed the log (the Entity cause did not open a scan)" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$WITHER_CTL_IN"; then
    echo "FAIL: the sealed in-box control leaf is gone (the wither reached the pocket; the removal is not attributable to the scan)" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$WITHER_CTL_OUT"; then
    echo "FAIL: the outside control leaf is gone" >&2
    exit 1
fi
echo "== dead breaker: a player who dies inside the one-second delay cancels the scan =="
# Upstream keeps the breaking player with the pending scan and drops it when
# that player is dead or gone at scan time (AcceleratedDecay.java:47-50); the
# pin's full-break route refuses a dead or absent player the same way
# (PlayerRef::destroy_block). The port carries the breaker's uuid and refuses
# every write while that player is not alive. One log, not a column: each ctl
# call costs ticks, and the /kill must land inside the 20-tick delay.
ctl command "tp 420 150 -2"
ctl wait 20
ctl command "fill 405 149 -10 445 149 10 minecraft:stone"
ctl command "fill 405 150 -10 445 165 10 minecraft:air"
ctl command "setblock 420 150 0 minecraft:oak_log"
for p in "421 150 0" "421 151 0" "420 151 0" "420 150 1" "419 150 0"; do
    set -- $p
    ctl command "setblock $1 $2 $3 minecraft:oak_leaves[persistent=false,distance=7]"
done
ctl command "setblock 410 150 -6 minecraft:oak_leaves[persistent=false,distance=7]"
ctl wait 5
DEAD_BEFORE=""
for p in "421 150 0" "421 151 0" "420 151 0" "420 150 1" "419 150 0"; do
    set -- $p
    DEAD_BEFORE="$DEAD_BEFORE $(ctl block $1 $2 $3)"
done
echo "dead-breaker chain before the fall:$DEAD_BEFORE"
if [ "$(grep -o '"block":"minecraft:oak_leaves"' <<<"$DEAD_BEFORE" | wc -l)" -ne 5 ]; then
    echo "FAIL: the dead-breaker chain was not planted (the scene cannot test the breaker's death)" >&2
    exit 1
fi
# The first tp only loaded the chunks (the player fell to the terrain while the
# arena was being built above); stand on the finished floor for the break.
ctl command "tp 420 150 -2"
ctl wait 5
ctl break 420 150 0
ctl command "kill @p"
echo "player state after the kill: $(ctl state 2>&1 | head -c 400)"
ctl wait 60
echo "== dead-breaker report =="
DEAD_KEPT=0
for p in "421 150 0" "421 151 0" "420 151 0" "420 150 1" "419 150 0"; do
    set -- $p
    ST=$(ctl block $1 $2 $3)
    echo "  leaf $1,$2,$3 after the dead-breaker scan: $ST"
    if grep -q '"block":"minecraft:oak_leaves"' <<<"$ST" && grep -q 'distance=7' <<<"$ST"; then
        DEAD_KEPT=$((DEAD_KEPT + 1))
    fi
done
DEAD_CTL=$(ctl block 410 150 -6)
echo "outside control leaf: $DEAD_CTL"
if [ "$DEAD_KEPT" -ne 5 ]; then
    echo "FAIL: $((5 - DEAD_KEPT)) of 5 ready leaf/leaves were removed although the breaker died before the delay (a dead player still breaks leaves)" >&2
    exit 1
fi
if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$DEAD_CTL"; then
    echo "FAIL: the dead-breaker control leaf is gone" >&2
    exit 1
fi

echo "PASS: no leaf and no log left in the box; the control leaf is still oak_leaves; the waterlogged leaf became water; the unfelled waterlogged control stayed a leaf; the felled slab dropped $LOOT_COUNT loot item entities; the console-felled column also decayed; the TNT-felled column also decayed; the fire-burned log also decayed; the piston-pushed log also decayed; the water washed only the torch and left the log and the sealed chain; the wither broke only the log and the sealed chain decayed; the sealed chain beyond the felled column's reach stayed (no self-trigger); the natural leaf decay opened no scan and the log survived; the dead breaker left every ready leaf standing; leaf drops carried the breaking player"

if [ "${SELFTEST:-0}" = 1 ]; then
    echo "== SELFTEST: a deliberately false assertion must fail the run =="
    BREAKER_FLIP=$(ctl command "/accelerateddecay breaker")
    echo "breaker readout in the inverted leg (this run asserts attached=0): $BREAKER_FLIP"
    if grep -q 'accelerateddecay breaker: attached=[1-9][0-9]* ' <<<"$BREAKER_FLIP"; then
        echo "FAIL: SELFTEST run: the flipped assertion (no breaker attached to leaf drops) failed the run, as required (selftest, must fail)" >&2
        exit 1
    fi
    DEAD_GONE=$(ctl block 421 150 0)
    echo "the dead-breaker leaf at 421,150,0 reads $DEAD_GONE; this run asserts it is gone"
    if grep -q '"block":"minecraft:oak_leaves"' <<<"$DEAD_GONE"; then
        echo "FAIL: SELFTEST run: the flipped assertion (dead-breaker leaf gone) failed the run, as required (selftest, must fail)" >&2
        exit 1
    fi
    NAT_CHAIN_GONE=$(ctl block 383 151 1)
    echo "the sealed chain leaf at 383,151,1 reads $NAT_CHAIN_GONE; this run asserts it is gone"
    if grep -q '"block":"minecraft:oak_leaves"' <<<"$NAT_CHAIN_GONE"; then
        echo "FAIL: SELFTEST run: the flipped assertion (natural-decay chain leaf gone) failed the run, as required (selftest, must fail)" >&2
        exit 1
    fi
    SELF_CHAIN_GONE=$(ctl block 355 150 0)
    echo "the sealed chain leaf at 355,150,0 reads $SELF_CHAIN_GONE; this run asserts it is gone"
    if grep -q '"block":"minecraft:oak_leaves"' <<<"$SELF_CHAIN_GONE"; then
        echo "FAIL: SELFTEST run: the flipped assertion (sealed chain leaf gone) failed the run, as required (selftest, must fail)" >&2
        exit 1
    fi
    WITHER_LEAF_GONE=$(ctl block 302 152 0)
    echo "the wither-felled chain leaf at 302,152,0 reads $WITHER_LEAF_GONE; this run asserts it is still oak_leaves"
    if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$WITHER_LEAF_GONE"; then
        echo "FAIL: SELFTEST run: the flipped assertion (wither-felled chain leaf still present) failed the run, as required (selftest, must fail)" >&2
        exit 1
    fi
    FLUID_TORCH_GONE=$(ctl block 262 150 1)
    echo "the washed torch cell at 262,150,1 reads $FLUID_TORCH_GONE; this run asserts it is still a torch"
    if ! grep -q '"block":"minecraft:torch"' <<<"$FLUID_TORCH_GONE"; then
        echo "FAIL: SELFTEST run: the flipped assertion (washed torch still present) failed the run, as required (selftest, must fail)" >&2
        exit 1
    fi
    PISTON_GONE=$(ctl block 221 150 1)
    echo "the piston-pushed leaf at 221,150,1 reads $PISTON_GONE; this run asserts it is still oak_leaves"
    if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$PISTON_GONE"; then
        echo "FAIL: SELFTEST run: the flipped assertion (piston-pushed leaf still present) failed the run, as required (selftest, must fail)" >&2
        exit 1
    fi
    FIRE_GONE=$(ctl block 181 151 0)
    echo "the fire-burned leaf at 181,151,0 reads $FIRE_GONE; this run asserts it is still oak_leaves"
    if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$FIRE_GONE"; then
        echo "FAIL: SELFTEST run: the flipped assertion (fire-burned leaf still present) failed the run, as required (selftest, must fail)" >&2
        exit 1
    fi
    EXP_GONE=$(ctl block 153 152 0)
    echo "the explosion-felled leaf at 153,152,0 reads $EXP_GONE; this run asserts it is still oak_leaves"
    if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$EXP_GONE"; then
        echo "FAIL: SELFTEST run: the flipped assertion (explosion-felled leaf still present) failed the run, as required (selftest, must fail)" >&2
        exit 1
    fi
    CMD_GONE=$(ctl block 111 151 0)
    echo "the console-felled leaf at 111,151,0 reads $CMD_GONE; this run asserts it is still oak_leaves"
    if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$CMD_GONE"; then
        echo "FAIL: SELFTEST run: the flipped assertion (console-felled leaf still present) failed the run, as required (selftest, must fail)" >&2
        exit 1
    fi
    GONE=$(ctl block 0 64 1)
    echo "the removed column leaf at 0,64,1 reads $GONE; this run asserts it is still oak_leaves"
    if ! grep -q '"block":"minecraft:oak_leaves"' <<<"$GONE"; then
        echo "FAIL: SELFTEST run: the flipped assertion (removed leaf still present) failed the run, as required (selftest, must fail)" >&2
        exit 1
    fi
    echo "SELFTEST run did not fail: the assertion is vacuous" >&2
    exit 2
fi

ctl quit >/dev/null 2>&1 || true
trap - EXIT
sleep 1
remove_scratch
echo "done: inspect the box above; the six column leaves should be gone, the control leaf present"
echo "EXIT:0"
