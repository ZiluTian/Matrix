#!/usr/bin/env bash
# run_profile.sh - simulate a warp-tile design with a waveform trace and
# profile it with tools/benchmarks/sim_profile.py.
#
# Usage:
#   run_profile.sh DESIGN
#
# Runs tools/run_sim.sh with +reference_rom and the tile's waveform
# plusarg (+simt_vcd for warp4/warp2x4, +memory_vcd for bankedwarp),
# keeps the log and trace under build/, then profiles the trace. The
# simulation must print its PASS line or this script fails.
#
# Supported designs: warp4, warp2x4, bankedwarp.
set -euo pipefail

usage() {
    sed -n '2,13p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
    usage
    exit 0
fi
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

DESIGN="${1:-}"
case "$DESIGN" in
    warp4|warp2x4) VCD_ARG="+simt_vcd=build/$DESIGN-profile.vcd" ;;
    bankedwarp)    VCD_ARG="+memory_vcd=build/$DESIGN-profile.vcd" ;;
    *)
        echo "ERROR: run_profile.sh supports warp4, warp2x4, and bankedwarp" >&2
        echo "       (got '${DESIGN:-}'; use --help)" >&2
        exit 2 ;;
esac

mkdir -p build
LOG="build/$DESIGN-profile.log"
bash tools/run_sim.sh "$DESIGN" "build/$DESIGN.vvp" +reference_rom "$VCD_ARG" \
    > "$LOG"
if ! grep -qF "$DESIGN: PASS" "$LOG"; then
    echo "ERROR: $DESIGN did not report PASS (see $LOG)" >&2
    tail -5 "$LOG" >&2
    exit 1
fi
python3 tools/benchmarks/sim_profile.py "build/$DESIGN-profile.vcd" --log "$LOG"
echo "[profile] log: $LOG  trace: build/$DESIGN-profile.vcd"
