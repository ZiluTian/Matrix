#!/usr/bin/env bash
# Usage: run_sim.sh DESIGN OUTPUT.vvp [--compile-only | VVP-ARGS...]
set -euo pipefail

DESIGN="${1:?usage: run_sim.sh DESIGN OUTPUT.vvp [--compile-only | VVP-ARGS...]}"
OUTPUT="${2:?provide an output .vvp path}"
shift 2
PROFILE="designs/$DESIGN"

# Source lists and plusargs use repository-relative paths, regardless of
# where the launcher was invoked.
cd "$(dirname "$0")/.."
if [[ ! "$DESIGN" =~ ^[a-zA-Z0-9_-]+$ || ! -f "$PROFILE/rtl.f" ||
      ! -f "$PROFILE/sim.f" || ! -f "$PROFILE/sim.top" ]]; then
    echo "ERROR: '$DESIGN' needs rtl.f, sim.f and sim.top in designs/<name>/" >&2
    exit 2
fi
TOP="$(<"$PROFILE/sim.top")"
if [[ ! "$TOP" =~ ^[a-zA-Z_][a-zA-Z0-9_\$]*$ ]]; then
    echo "ERROR: $PROFILE/sim.top must contain one Verilog module name" >&2
    exit 2
fi

mkdir -p "$(dirname "$OUTPUT")"
iverilog -g2012 -s "$TOP" -o "$OUTPUT" -f "$PROFILE/rtl.f" -f "$PROFILE/sim.f"
if [[ "${1:-}" != --compile-only ]]; then
    vvp "$OUTPUT" "$@"
fi
