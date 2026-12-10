#!/usr/bin/env bash
# run_synth.sh - run the pinned ORFS physical-design flow for a profile.
#
# Usage:
#   run_synth.sh [--design NAME] [make-target ...]
#   run_synth.sh --list
#
#   run_synth.sh synth                 # logic synthesis only
#   run_synth.sh                       # full flow (synth..finish)
#   run_synth.sh place cts route       # resume from a stage
#
# Stages: synth floorplan place cts route finish
#
# Tool discovery (first match wins):
#   ORFS_ROOT    $ORFS_ROOT, ~/ORFS-may, ~/ORFS, /opt/ORFS, /root/ORFS-may
#   OPENROAD_EXE $OPENROAD_EXE, `openroad` on PATH, /usr/bin/openroad
#   YOSYS_EXE    $YOSYS_EXE, ~/yosys/build-rel/yosys, /root/yosys/build-rel/yosys,
#                `yosys` on PATH
#   OPENSTA_EXE  $OPENSTA_EXE, `sta` on PATH, /usr/bin/sta
#
# See MATRIX_BOOK.md (Environment and tools) for the archived toolchain. Run
# `bash tools/install/bootstrap.sh --check` to diagnose a host.
set -euo pipefail

usage() {
    sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'
}

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
    usage
    exit 0
fi
if [[ "${1:-}" == --list ]]; then
    shopt -s nullglob
    for config in "$ROOT"/designs/*/config.mk; do
        basename "$(dirname "$config")"
    done
    exit 0
fi

if [[ "${1:-}" == --design ]]; then
    DESIGN="${2:?usage: run_synth.sh [--design NAME] [make-target ...]}"
    shift 2
elif [[ "${1:-}" == --* ]]; then
    echo "ERROR: unknown option '$1' (see run_synth.sh --help)" >&2
    exit 2
else
    DESIGN="$(<"$ROOT/designs/default.profile")"
    DESIGN="${DESIGN//[$'\r\n']/}"
fi
CONFIG="$ROOT/designs/$DESIGN/config.mk"
if [[ ! "$DESIGN" =~ ^[a-zA-Z0-9_-]+$ || ! -f "$CONFIG" ]]; then
    echo "ERROR: no design profile '$DESIGN' (expected designs/<name>/config.mk)" >&2
    exit 2
fi

# Resolve the ORFS checkout without silently depending on /root.
if [[ -z "${ORFS_ROOT:-}" ]]; then
    for candidate in "$HOME/ORFS-may" "$HOME/ORFS" /opt/ORFS /root/ORFS-may; do
        if [[ -f "$candidate/flow/Makefile" ]]; then
            ORFS_ROOT="$candidate"
            break
        fi
    done
fi
if [[ -z "${ORFS_ROOT:-}" || ! -f "$ORFS_ROOT/flow/Makefile" ]]; then
    echo "ERROR: ORFS flow not found." >&2
    echo "       Set ORFS_ROOT to a checkout containing flow/Makefile, or run" >&2
    echo "       'bash tools/install/bootstrap.sh' (see MATRIX_BOOK.md#environment-and-tools)." >&2
    exit 1
fi
ORFS_ROOT="$(cd "$ORFS_ROOT" && pwd)"

# Resolve each tool, then fail early with one actionable message.
pick_tool() {  # pick_tool VAR default_paths...
    local var="$1"; shift
    local current="${!var:-}"
    if [[ -n "$current" ]]; then
        command -v -- "$current"
        return
    fi
    local candidate
    for candidate in "$@"; do
        if [[ -x "$candidate" ]]; then
            printf '%s' "$candidate"
            return 0
        fi
    done
    return 1
}

OPENROAD_EXE="$(pick_tool OPENROAD_EXE "$(command -v openroad || true)" /usr/bin/openroad 2>/dev/null || true)"
YOSYS_EXE="$(pick_tool YOSYS_EXE "$HOME/yosys/build-rel/yosys" /root/yosys/build-rel/yosys "$(command -v yosys || true)" 2>/dev/null || true)"
OPENSTA_EXE="$(pick_tool OPENSTA_EXE "$(command -v sta || true)" /usr/bin/sta 2>/dev/null || true)"
PYTHON_EXE="$(pick_tool PYTHON_EXE "$(command -v python3 || true)" 2>/dev/null || true)"

missing=0
for pair in "OPENROAD_EXE:$OPENROAD_EXE" "YOSYS_EXE:$YOSYS_EXE" "PYTHON_EXE:$PYTHON_EXE"; do
    var="${pair%%:*}"; value="${pair#*:}"
    if [[ -z "$value" || ! -x "$value" ]]; then
        echo "ERROR: $var is not executable (run tools/install/bootstrap.sh --check)" >&2
        missing=1
    else
        printf -v "$var" '%s' "$(realpath -s "$value")"
    fi
done
if [[ -z "$OPENSTA_EXE" || ! -x "$OPENSTA_EXE" ]]; then
    echo "WARNING: OPENSTA_EXE not found; timing-report stages may fail" >&2
else
    OPENSTA_EXE="$(realpath -s "$OPENSTA_EXE")"
fi
[[ "$missing" -eq 0 ]] || exit 1

export OPENROAD_EXE OPENSTA_EXE YOSYS_EXE PYTHON_EXE

if [[ $# -eq 0 ]]; then
    set -- all
fi

LOG="$ORFS_ROOT/${DESIGN}_flow.log"
# Serialise invocations of this profile sharing the ORFS output and log.
exec 9>"$LOG.lock"
if ! flock -n 9; then
    echo "ERROR: an ORFS run for '$DESIGN' is already using $ORFS_ROOT" >&2
    exit 1
fi
echo "[synth] design=$DESIGN config=$CONFIG targets=$*"
echo "[synth] ORFS=$ORFS_ROOT openroad=$OPENROAD_EXE yosys=$YOSYS_EXE"
echo "[synth] full log: $LOG"
make -C "$ORFS_ROOT/flow" -f Makefile -f "$ROOT/tools/orfs_inputs.mk" \
    "DESIGN_CONFIG=$CONFIG" "$@" 2>&1 | tee "$LOG" | tail -40
echo "[synth] full log: $LOG"
