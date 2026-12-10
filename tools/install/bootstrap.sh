#!/usr/bin/env bash
# bootstrap.sh - check (and explain how to fix) the host toolchain.
#
# Usage:
#   bash tools/install/bootstrap.sh --sim     # simulation only (Icarus + Python)
#   bash tools/install/bootstrap.sh --check   # simulation + physical design (default)
#   bash tools/install/bootstrap.sh --print   # print resolved paths for run_synth.sh
#
# The script never installs anything and never needs root. It reports what
# is missing and the shortest known fix, so a fresh Ubuntu 24.04 host or the
# repository Dockerfile can be brought to a known state.
set -euo pipefail

MODE="--check"
for arg in "$@"; do
    case "$arg" in
        --sim|--check|--print) MODE="$arg" ;;
        --help|-h) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "ERROR: unknown option '$arg'" >&2; exit 2 ;;
    esac
done

fail=0
warn=0

ok()   { printf '  OK   %-14s %s\n' "$1" "$2"; }
bad()  { printf '  FAIL %-14s %s\n' "$1" "$2"; fail=1; }
note() { printf '  WARN %-14s %s\n' "$1" "$2"; warn=1; }

version_of() { "$1" "$2" 2>&1 | sed -n '1p'; }

echo "Simulation toolchain"
if command -v iverilog >/dev/null; then
    ok iverilog "$(version_of iverilog -V)"
else
    bad iverilog "install with: sudo apt-get install iverilog"
fi
if command -v vvp >/dev/null; then
    ok vvp "$(command -v vvp)"
else
    bad vvp "install with: sudo apt-get install iverilog"
fi
if command -v python3 >/dev/null; then
    ok python3 "$(python3 --version 2>&1)"
else
    bad python3 "install with: sudo apt-get install python3"
fi
if python3 -c 'import matplotlib' >/dev/null 2>&1; then
    ok matplotlib "$(python3 -c 'import matplotlib; print(matplotlib.__version__)')"
else
    note matplotlib "only needed for placement figures: pip install matplotlib"
fi

if [[ "$MODE" == "--sim" ]]; then
    :
else
    echo
    echo "Physical-design toolchain"
    ORFS="${ORFS_ROOT:-}"
    if [[ -z "$ORFS" ]]; then
        for candidate in "$HOME/ORFS-may" "$HOME/ORFS" /opt/ORFS /root/ORFS-may; do
            [[ -f "$candidate/flow/Makefile" ]] && { ORFS="$candidate"; break; }
        done
    fi
    if [[ -n "$ORFS" && -f "$ORFS/flow/Makefile" ]]; then
        revision="$(git -C "$ORFS" rev-parse --short HEAD 2>/dev/null || true)"
        ok ORFS "$ORFS (${revision:-unknown revision})"
        [[ "$revision" == b23706a* ]] ||
            note ORFS "archived runs used b23706a6"
    else
        bad ORFS "clone OpenROAD-flow-scripts and set ORFS_ROOT (see MATRIX_BOOK.md#environment-and-tools)"
    fi

    OPENROAD="${OPENROAD_EXE:-$(command -v openroad || true)}"
    if [[ -n "$OPENROAD" && -x "$OPENROAD" ]]; then
        openroad_version="$(version_of "$OPENROAD" -version)"
        ok openroad "$openroad_version"
        [[ "$openroad_version" == *26Q2-1164-g08f67ee5ec* ]] ||
            note openroad "archived runs used 26Q2-1164-g08f67ee5ec"
    else
        bad openroad "set OPENROAD_EXE to a local install or use the Dockerfile"
    fi

    YOSYS="${YOSYS_EXE:-}"
    if [[ -z "$YOSYS" ]]; then
        for candidate in "$HOME/yosys/build-rel/yosys" /root/yosys/build-rel/yosys \
                         "$(command -v yosys || true)"; do
            [[ -n "$candidate" && -x "$candidate" ]] && { YOSYS="$candidate"; break; }
        done
    fi
    if [[ -n "$YOSYS" && -x "$YOSYS" ]]; then
        YOSYS_VERSION="$(version_of "$YOSYS" -V)"
        ok yosys "$YOSYS_VERSION"
        # The pinned May-2026 ORFS uses read_verilog -defer -sv; apt's 0.33
        # cannot parse it. Require the 0.40+ source build.
        if [[ "$YOSYS_VERSION" =~ Yosys\ 0\.([0-9]+) ]] && (( BASH_REMATCH[1] < 40 )); then
            bad yosys "found $YOSYS_VERSION; the pinned ORFS needs 0.40+ (run tools/install/build_yosys.sh)"
        fi
        [[ "$YOSYS_VERSION" == *bc7e35f27* ]] ||
            note yosys "archived runs used bc7e35f27"
    else
        bad yosys "set YOSYS_EXE to a compatible build or use the Dockerfile"
    fi

    if command -v klayout >/dev/null || python3 -c 'import klayout' >/dev/null 2>&1; then
        ok klayout "$(python3 -c 'import klayout; print(klayout.__version__)' 2>/dev/null || echo present)"
    else
        note klayout "only needed for GDS export/DRC: bash tools/install/install_klayout.sh"
    fi
fi

if [[ "$MODE" == "--print" ]]; then
    echo
    echo "export ORFS_ROOT=\"${ORFS:-}\""
    echo "export OPENROAD_EXE=\"${OPENROAD:-}\""
    echo "export YOSYS_EXE=\"${YOSYS:-}\""
fi

echo
if [[ "$fail" -ne 0 ]]; then
    echo "FAIL: required tools are missing (see the lines above)." >&2
    echo "The repository Dockerfile provides the full pinned set:" >&2
    echo "  docker build -t rtl-playground ." >&2
    exit 1
fi
if [[ "$warn" -ne 0 ]]; then
    echo "OK: simulation and physical-design requirements are present; optional pieces are missing."
else
    echo "OK: toolchain looks complete."
fi
