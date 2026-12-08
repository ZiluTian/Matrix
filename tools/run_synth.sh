#!/usr/bin/env bash
# run_synth.sh - Run ORFS for a design profile in designs/.
#
# Toolchain pairing (deliberate):
#   - ORFS checkout: /root/ORFS-may  (git b23706a6, 2026-05-19) — a worktree
#     of /root/ORFS at the commit contemporary with the prebuilt OpenROAD
#     below (VaultLink 26Q2-1164-g08f67ee5ec, built 2026-05-14). This pair
#     is CI-tested together and is chronologically closest to the paper
#     (arXiv 2603.08716, March 2026). ORFS master (Dec 2026) requires a
#     Bazel-only OpenROAD build and was NOT used (see results notes).
#   - OpenROAD/OpenSTA: prebuilt deb in /usr/bin (26Q2).
#   - Yosys: built from master (0.71+, /root/yosys/build-rel/yosys) because
#     May-ORFS uses `read_verilog -defer -sv`, newer than apt's 0.33.
#
# Usage: run_synth.sh [--design NAME] [make-target ...]
#   e.g. run_synth.sh synth                 # logic synthesis only
#        run_synth.sh                       # full flow (synth..finish)
#        run_synth.sh place cts route       # resume from a stage
#
# Stages: synth floorplan place cts route finish
# ORFS stores results by platform, design nickname and flow variant.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ORFS_ROOT="${ORFS_ROOT:-/root/ORFS-may}"
if [[ "${1:-}" == --design ]]; then
    DESIGN="${2:?usage: run_synth.sh [--design NAME] [make-target ...]}"
    shift 2
else
    DESIGN="$(<"$ROOT/designs/default.profile")"
fi
CONFIG="$ROOT/designs/$DESIGN/config.mk"
if [[ ! "$DESIGN" =~ ^[a-zA-Z0-9_-]+$ || ! -f "$CONFIG" ]]; then
    echo "ERROR: no design profile '$DESIGN' (expected designs/<name>/config.mk)" >&2
    exit 2
fi
if [[ ! -f "$ORFS_ROOT/flow/Makefile" ]]; then
    echo "ERROR: ORFS Makefile not found under $ORFS_ROOT/flow (set ORFS_ROOT)" >&2
    exit 1
fi
ORFS_ROOT="$(cd "$ORFS_ROOT" && pwd)"
if [[ $# -eq 0 ]]; then
    set -- all
fi

# Supply the documented defaults as overridable environment values.
# Do not copy sources or replace the ORFS user's settings.mk.
export OPENROAD_EXE="${OPENROAD_EXE:-/usr/bin/openroad}"
export OPENSTA_EXE="${OPENSTA_EXE:-/usr/bin/sta}"
export YOSYS_EXE="${YOSYS_EXE:-/root/yosys/build-rel/yosys}"
export PYTHON_EXE="${PYTHON_EXE:-/usr/bin/python3}"

LOG="$ORFS_ROOT/${DESIGN}_flow.log"
# Serialise invocations of this profile sharing the ORFS output and log.
exec 9>"$LOG.lock"
if ! flock -n 9; then
    echo "ERROR: an ORFS run for '$DESIGN' is already using $ORFS_ROOT" >&2
    exit 1
fi
echo "[synth] design=$DESIGN config=$CONFIG targets=$*"
echo "[synth] full log: $LOG"
make -C "$ORFS_ROOT/flow" -f Makefile -f "$ROOT/tools/orfs_inputs.mk" \
    "DESIGN_CONFIG=$CONFIG" "$@" 2>&1 | tee "$LOG" | tail -40
echo "[synth] full log: $LOG"
