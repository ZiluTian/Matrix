#!/usr/bin/env bash
# check_equiv.sh [DESIGN] - prove RTL and a generic-gate Yosys netlist match.
#
# This is the smallest bridge from RTL simulation to synthesis: Yosys maps the
# design to generic gates (`$and`, `$xor`, `$dff`, ...), then `equiv_make` +
# `equiv_simple` check matching outputs (the state bits for Counter).
# It does not replace gate-level simulation with the ASAP7 library; it does
# answer "did synthesis change the logic?" without needing the PDK.
#
# Usage: bash tools/verification/check_equiv.sh [counter]
# Requires: Yosys (YOSYS_EXE overrides discovery).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
DESIGN="${1:-counter}"
PROFILE="designs/$DESIGN"

if [[ ! "$DESIGN" =~ ^[a-zA-Z0-9_-]+$ || ! -f "$PROFILE/rtl.f" ]]; then
    echo "ERROR: no design profile '$DESIGN'" >&2
    exit 2
fi
if [[ ! -f "$PROFILE/config.mk" ]]; then
    echo "ERROR: $PROFILE/config.mk is needed to find DESIGN_NAME" >&2
    exit 2
fi

TOP="$(sed -n 's/^[[:space:]]*export[[:space:]]\+DESIGN_NAME[[:space:]]*:=[[:space:]]*\([^[:space:]]*\).*/\1/p' "$PROFILE/config.mk" | head -1)"
if [[ -z "$TOP" ]]; then
    echo "ERROR: could not read DESIGN_NAME from $PROFILE/config.mk" >&2
    exit 2
fi

YOSYS="${YOSYS_EXE:-}"
if [[ -z "$YOSYS" ]]; then
    for candidate in "$HOME/yosys/build-rel/yosys" /root/yosys/build-rel/yosys \
                     "$(command -v yosys || true)"; do
        [[ -n "$candidate" && -x "$candidate" ]] && { YOSYS="$candidate"; break; }
    done
fi
if [[ -z "$YOSYS" || ! -x "$YOSYS" ]]; then
    echo "ERROR: Yosys not found; set YOSYS_EXE or run tools/install/bootstrap.sh --check" >&2
    exit 1
fi

mkdir -p build
GATES="build/$DESIGN-gates.v"
SOURCES=()
while IFS= read -r line; do
    line="${line%%$'\r'}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    SOURCES+=("$line")
done < "$PROFILE/rtl.f"
if [[ ${#SOURCES[@]} -eq 0 ]]; then
    echo "ERROR: $PROFILE/rtl.f lists no sources" >&2
    exit 2
fi

read_rtl="read_verilog -sv"
for source in "${SOURCES[@]}"; do
    read_rtl+=" $source"
done

echo "[equiv] $DESIGN top=$TOP yosys=$YOSYS"
"$YOSYS" -q -p "$read_rtl; synth -top $TOP; write_verilog -noattr $GATES"
if ! "$YOSYS" -p "$read_rtl; prep -top $TOP; design -stash gold; \
read_verilog $GATES; prep -top $TOP; design -stash gate; \
design -copy-from gold -as gold $TOP; design -copy-from gate -as gate $TOP; \
equiv_make gold gate equiv; hierarchy -top equiv; \
equiv_simple; equiv_induct; equiv_status -assert" > "build/$DESIGN-equiv.log" 2>&1; then
    echo "[equiv] FAIL: see build/$DESIGN-equiv.log" >&2
    tail -20 "build/$DESIGN-equiv.log" >&2
    exit 1
fi
echo "[equiv] PASS: $TOP RTL and generic gates are equivalent"
echo "[equiv] log: build/$DESIGN-equiv.log  gates: $GATES"
