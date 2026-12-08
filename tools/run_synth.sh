#!/usr/bin/env bash
# run_synth.sh - VerCore RTL-to-GDS on ASAP7 via OpenROAD Flow Scripts (ORFS)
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
# Usage: run_synth.sh [make-target ...]     (default target: all)
#   e.g. run_synth.sh synth                 # logic synthesis only
#        run_synth.sh                       # full flow (synth..finish)
#        run_synth.sh place cts route       # resume from a stage
#
# Stages: synth floorplan place cts route finish
# Results land in /root/ORFS-may/flow/results/asap7/vercore/base/
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ORFS=/root/ORFS-may
FLOW="$ORFS/flow"
SRC="$FLOW/designs/src/vercore"
CFG="$FLOW/designs/asap7/vercore"

if [ ! -d "$ORFS" ]; then
    echo "ERROR: $ORFS not found (create the ORFS worktree first)" >&2
    exit 1
fi

# 1. stage RTL into the ORFS design tree (fresh copy each run)
rm -rf "$SRC"
mkdir -p "$SRC"
cp "$ROOT"/rtl/*.v "$ROOT"/rtl/*.vh "$SRC"/
echo "[synth] staged $(ls "$SRC" | wc -l) RTL files into $SRC"

# 2. stage design config + SDC
mkdir -p "$CFG"
cp "$ROOT/pnr/config/vercore_config.mk" "$CFG/config.mk"
cp "$ROOT/pnr/config/vercore.sdc"        "$CFG/constraint.sdc"

# 3. tool paths (prebuilt OpenROAD/OpenSTA; yosys from master)
cat > "$FLOW/settings.mk" <<'EOF'
export OPENROAD_EXE ?= /usr/bin/openroad
export OPENSTA_EXE  ?= /usr/bin/sta
export YOSYS_EXE    ?= /root/yosys/build-rel/yosys
export PYTHON_EXE   ?= /usr/bin/python3
EOF
echo "[synth] wrote $FLOW/settings.mk"

# 4. run
TARGETS="${*:-all}"   # no args -> ORFS 'all' = check-yosys/openroad + synth..finish
echo "[synth] make DESIGN_CONFIG=./designs/asap7/vercore/config.mk $TARGETS"
cd "$FLOW"
LOG="$ORFS/vercore_flow.log"
make DESIGN_CONFIG=./designs/asap7/vercore/config.mk $TARGETS 2>&1 | tee "$LOG" | tail -40
echo "[synth] full log: $LOG"