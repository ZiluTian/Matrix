#!/usr/bin/env bash
# run_sim.sh - compile and run a design profile, or reuse an existing DUT
# with a testbench of your own.
#
# Usage:
#   run_sim.sh DESIGN OUTPUT.vvp [OPTIONS] [VVP-ARGS...]
#   run_sim.sh --list
#
# Options:
#   --rtl FILE       Hardware source list (default: designs/DESIGN/rtl.f)
#   --sim-f FILE     Testbench source list (default: designs/DESIGN/sim.f)
#   --top MODULE     Testbench top module (default: designs/DESIGN/sim.top)
#   --define NAME[=V] Add an Icarus Verilog preprocessor define
#   --seed N         Define SEED and pass +seed=N to the testbench
#   --timeout SEC    Kill a hung simulation after SEC seconds (0 = no limit)
#   --compile-only   Build OUTPUT.vvp but do not run it
#   --list           List design profiles that ship a simulation path
#   --help           Show this help
#
# Everything after the output path that is not a recognised option is passed
# to vvp, so existing `+plusarg` callers keep working.
set -euo pipefail

usage() {
    sed -n '2,21p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
    usage
    exit 0
fi
cd "$(dirname "${BASH_SOURCE[0]}")/.."

DESIGN=""
OUTPUT=""
RTL_LIST=""
SIM_LIST=""
TOP_FILE=""
TOP=""
DEFINES=()
SEED=""
TIMEOUT="${SIM_TIMEOUT:-}"
COMPILE_ONLY=0
VVP_ARGS=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --list)
            shopt -s nullglob
            for rtl in designs/*/rtl.f; do
                dir="$(dirname "$rtl")"
                name="$(basename "$dir")"
                [[ -s "$dir/sim.f" && -s "$dir/sim.top" ]] && echo "$name"
            done
            exit 0 ;;
        --rtl)     RTL_LIST="${2:?--rtl needs a file}"; shift 2 ;;
        --sim-f)   SIM_LIST="${2:?--sim-f needs a file}"; shift 2 ;;
        --top)     TOP="${2:?--top needs a module name}"; shift 2 ;;
        --define)  DEFINES+=("${2:?--define needs NAME or NAME=VALUE}"); shift 2 ;;
        --seed)
            SEED="${2:?--seed needs a number}"
            [[ "$SEED" =~ ^[0-9]+$ ]] || { echo "ERROR: --seed must be a non-negative integer" >&2; exit 2; }
            shift 2 ;;
        --timeout)
            TIMEOUT="${2:?--timeout needs seconds}"
            [[ "$TIMEOUT" =~ ^[0-9]+$ ]] || { echo "ERROR: --timeout must be a non-negative integer" >&2; exit 2; }
            shift 2 ;;
        --compile-only) COMPILE_ONLY=1; shift ;;
        --) shift; VVP_ARGS+=("$@"); break ;;
        --*)
            echo "ERROR: unknown option '$1' (use -- before simulator arguments)" >&2
            exit 2 ;;
        *)
            if [[ -z "$DESIGN" ]]; then
                DESIGN="$1"
            elif [[ -z "$OUTPUT" ]]; then
                OUTPUT="$1"
            else
                VVP_ARGS+=("$1")
            fi
            shift ;;
    esac
done

[[ -n "$DESIGN" ]] || { echo "ERROR: provide a design name (or --list)" >&2; exit 2; }
[[ -n "$OUTPUT" ]] || { echo "ERROR: provide an output .vvp path" >&2; exit 2; }

PROFILE="designs/$DESIGN"
if [[ ! "$DESIGN" =~ ^[a-zA-Z0-9_-]+$ || ! -d "$PROFILE" ]]; then
    echo "ERROR: no design profile '$DESIGN' (expected designs/<name>/)" >&2
    exit 2
fi

RTL_LIST="${RTL_LIST:-$PROFILE/rtl.f}"
SIM_LIST="${SIM_LIST:-$PROFILE/sim.f}"
TOP_FILE="${TOP_FILE:-$PROFILE/sim.top}"

if [[ ! -s "$RTL_LIST" ]]; then
    echo "ERROR: hardware list '$RTL_LIST' is missing or empty" >&2
    echo "       pass --rtl FILE to reuse this design with your own sources" >&2
    exit 2
fi
if [[ ! -s "$SIM_LIST" ]]; then
    echo "ERROR: testbench list '$SIM_LIST' is missing or empty" >&2
    echo "       pass --sim-f FILE to reuse this design with your own testbench" >&2
    exit 2
fi
if [[ -z "$TOP" ]]; then
    if [[ ! -s "$TOP_FILE" ]]; then
        echo "ERROR: '$TOP_FILE' is missing or empty; pass --top MODULE" >&2
        exit 2
    fi
    TOP="$(<"$TOP_FILE")"
    TOP="${TOP//[$'\r\n']/}"
fi
if [[ ! "$TOP" =~ ^[a-zA-Z_][a-zA-Z0-9_\$]*$ ]]; then
    echo "ERROR: testbench top must be one Verilog module name, got '$TOP'" >&2
    exit 2
fi

compile=(iverilog -g2012 -s "$TOP" -o "$OUTPUT")
for define in "${DEFINES[@]}"; do
    compile+=(-D "$define")
done
if [[ -n "$SEED" ]]; then
    compile+=(-D "SEED=$SEED")
fi
compile+=(-f "$RTL_LIST" -f "$SIM_LIST")

mkdir -p "$(dirname "$OUTPUT")"
"${compile[@]}"

if [[ "$COMPILE_ONLY" -eq 1 ]]; then
    echo "[sim] compiled $TOP -> $OUTPUT"
    exit 0
fi

[[ -n "$SEED" ]] && VVP_ARGS+=("+seed=$SEED")
run=(vvp "$OUTPUT")
[[ ${#VVP_ARGS[@]} -gt 0 ]] && run+=("${VVP_ARGS[@]}")

if [[ -n "$TIMEOUT" && ! "$TIMEOUT" =~ ^[0-9]+$ ]]; then
    echo "ERROR: SIM_TIMEOUT must be a non-negative integer" >&2
    exit 2
fi
if [[ -n "$TIMEOUT" && ! "$TIMEOUT" =~ ^0+$ ]]; then
    if ! command -v timeout >/dev/null; then
        echo "ERROR: --timeout needs the 'timeout' command" >&2
        exit 2
    fi
    exec timeout --kill-after=5 "$TIMEOUT" "${run[@]}"
else
    exec "${run[@]}"
fi
