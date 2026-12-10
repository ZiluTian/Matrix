#!/usr/bin/env bash
# install_linux.sh - set up the pinned RTL-to-GDS toolchain in user space on
# a plain Linux host, with no sudo and no Docker.
#
# It installs, under a single prefix (default ~/.local/share/rtl-toolchain):
#   * micromamba        a single static binary (~/.local/bin) used only to
#                       fetch prebuilt Yosys and the OpenROAD runtime libs
#   * Yosys 0.71+       conda-forge build; verified to support the flags the
#                       pinned ORFS synthesis scripts use (-defer, -unit_delay,
#                       -c/--tcl-scriptfile)
#   * OpenROAD + STA    the pinned prebuilt deb (26Q2-1164-g08f67ee5ec) from
#                       VaultLink, extracted with dpkg-deb -x (no root). Its
#                       OR-Tools/absl libraries ship inside the deb; the
#                       remaining system libs (Qt5, yaml-cpp, tclreadline,
#                       readline) come from conda-forge.
#   * ORFS              a git clone checked out at the pinned commit.
#   * KLayout           pip --user, for the GDS/DRC finish stage (optional).
#
# The script is idempotent: re-running it reuses what is already installed.
# When it finishes, source the printed env file to use the tools:
#
#   source ~/.local/share/rtl-toolchain/env.sh
#   bash tools/run_synth.sh --design counter
#
# Usage:
#   bash tools/install/install_linux.sh              # install everything
#   bash tools/install/install_linux.sh --sim        # Icarus + Python only (no PD)
#   bash tools/install/install_linux.sh --prefix DIR # install under DIR (default below)
#   bash tools/install/install_linux.sh --check      # report status, install nothing
set -euo pipefail

PREFIX="${RTL_TOOLCHAIN_PREFIX:-$HOME/.local/share/rtl-toolchain}"
BIN_DIR="$HOME/.local/bin"
MODE="all"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --sim) MODE="sim" ;;
        --check) MODE="check" ;;
        --prefix) PREFIX="${2:?--prefix needs a directory}"; shift ;;
        --help|-h) sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "ERROR: unknown option '$1'" >&2; exit 2 ;;
    esac
    shift
done

# Pinned toolchain versions (see MATRIX_BOOK.md#environment-and-tools).
ORFS_COMMIT="b23706a6"                      # ORFS worktree pin (2026-05-19)
ORFS_REPO="https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts.git"
OR_DEB="openroad_26Q2-1164-g08f67ee5ec_amd64-ubuntu-24.04.deb"
OR_DEB_URL="https://vaultlink.precisioninno.com/api/releases/26Q2-1164-g08f67ee5ec/${OR_DEB}/download"
YOSYS_SPEC="yosys=0.71"
# Runtime libs the extracted OpenROAD links against but the deb does not bundle.
OR_RUNTIME_LIBS="tclreadline yaml-cpp qt-main readline ncurses"

log()  { printf '[install] %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

mkdir -p "$PREFIX" "$BIN_DIR"

# ---------------------------------------------------------------- simulation
install_sim() {
    log "checking simulation tools (Icarus Verilog + Python)"
    local missing=()
    have iverilog || missing+=(iverilog)
    have vvp      || missing+=(vvp)
    have python3  || missing+=(python3)
    if [[ ${#missing[@]} -eq 0 ]]; then
        log "simulation tools already present"
        return 0
    fi
    cat >&2 <<EOF
[install] Missing simulation tools: ${missing[*]}
[install] This script does not use sudo. Install them with your package
[install] manager, e.g. on Ubuntu/Debian:  sudo apt-get install iverilog python3
EOF
    if [[ "$MODE" == "sim" ]]; then
        exit 1
    fi
    log "continuing with physical-design tools (simulation not required for P&R)"
    return 0
}

# --------------------------------------------------------------- micromamba
install_micromamba() {
    local MM="$BIN_DIR/micromamba"
    if [[ -x "$MM" ]]; then log "micromamba already present"; return; fi
    log "installing micromamba (single static binary) into $BIN_DIR"
    curl -sL --max-time 180 \
        "https://micro.mamba.pm/api/micromamba/linux-64/latest" \
        | tar -xvj -C "$BIN_DIR" --strip-components=1 bin/micromamba
    "$MM" --version >/dev/null || { echo "ERROR: micromamba install failed" >&2; exit 1; }
}

# --------------------------------------------------------------------- Yosys
install_yosys() {
    local ENV="$PREFIX/yosys"
    if [[ -x "$ENV/bin/yosys" ]]; then
        log "Yosys already installed ($("$ENV/bin/yosys" -V 2>&1 | head -1))"
    else
        log "installing Yosys 0.71+ from conda-forge"
        "$BIN_DIR/micromamba" create -y -p "$ENV" -c conda-forge "$YOSYS_SPEC" 2>&1 | tail -2
    fi
    # The pinned ORFS synthesis scripts need these Yosys features.
    local YB="$ENV/bin/yosys"
    "$YB" -h read_verilog  2>&1 | grep -q -- '-defer'      || { echo "ERROR: Yosys lacks read_verilog -defer" >&2; exit 1; }
    "$YB" -h read_liberty 2>&1 | grep -q 'unit_delay'      || { echo "ERROR: Yosys lacks read_liberty -unit_delay" >&2; exit 1; }
    "$YB" --help          2>&1 | grep -q 'tcl-scriptfile'  || { echo "ERROR: Yosys lacks -c/--tcl-scriptfile" >&2; exit 1; }
    log "Yosys has the ORFS-required features (-defer, -unit_delay, -c)"
}

# ------------------------------------------------------------------ OpenROAD
install_openroad() {
    local DL="$PREFIX/download" EX="$PREFIX/openroad"
    mkdir -p "$DL"
    local DEB="$DL/$OR_DEB"
    # Resume-aware download: the VaultLink backend is slow; retry to full size.
    # `dpkg-deb -I` reads the control archive and fails on a truncated file,
    # so it is a reliable completeness check (unlike a bare size test).
    if [[ ! -s "$DEB" ]] || ! dpkg-deb -I "$DEB" >/dev/null 2>&1; then
        log "downloading OpenROAD deb (resume-aware)"
        for attempt in 1 2 3 4 5 6 7 8; do
            curl -sL -C - --max-time 1200 --retry 3 --retry-delay 2 \
                -o "$DEB" "$OR_DEB_URL" || true
            if dpkg-deb -I "$DEB" >/dev/null 2>&1; then
                break
            fi
            log "  retry $attempt (partial download)"
        done
        dpkg-deb -I "$DEB" >/dev/null 2>&1 \
            || { echo "ERROR: OpenROAD deb download incomplete" >&2; exit 1; }
    else
        log "OpenROAD deb already downloaded"
    fi

    if [[ ! -x "$EX/usr/bin/openroad" ]]; then
        log "extracting OpenROAD deb into user space (dpkg-deb -x, no root)"
        rm -rf "$EX" && mkdir -p "$EX"
        dpkg-deb -x "$DEB" "$EX"
    else
        log "OpenROAD already extracted"
    fi

    # Runtime libs the deb expects from the system but does not bundle.
    local RT="$PREFIX/runtime"
    if [[ ! -f "$RT/lib/libQt5Core.so.5" || ! -f "$RT/lib/libtclreadline-2.3.8.so" ]]; then
        log "installing OpenROAD runtime libs from conda-forge"
        "$BIN_DIR/micromamba" create -y -p "$RT" -c conda-forge $OR_RUNTIME_LIBS 2>&1 | tail -2
    else
        log "OpenROAD runtime libs already present"
    fi

    # Verify the binary loads with the bundled + conda libraries. tclreadline
    # leaves its readline symbols unresolved unless libreadline is preloaded
    # into the global scope (OpenROAD links tclreadline but not readline).
    export LD_LIBRARY_PATH="$RT/lib:$EX/opt/or-tools/lib:$EX/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    export LD_PRELOAD="$RT/lib/libreadline.so.8${LD_PRELOAD:+:$LD_PRELOAD}"
    "$EX/usr/bin/openroad" -version >/dev/null 2>&1 \
        || { echo "ERROR: extracted OpenROAD does not run; check libs" >&2; exit 1; }
    log "OpenROAD runs: $("$EX/usr/bin/openroad" -version 2>&1 | head -1)"
}

# ---------------------------------------------------------------------- ORFS
install_orfs() {
    local ORFS="$PREFIX/ORFS"
    if [[ -f "$ORFS/flow/Makefile" ]]; then
        log "ORFS already cloned at $ORFS"
    else
        log "cloning ORFS"
        git clone --quiet "$ORFS_REPO" "$ORFS"
    fi
    # Pin to the commit contemporary with the prebuilt OpenROAD above.
    if ! git -C "$ORFS" cat-file -e "${ORFS_COMMIT}^{commit}" 2>/dev/null; then
        log "fetching pinned ORFS commit $ORFS_COMMIT"
        git -C "$ORFS" fetch --quiet origin "$ORFS_COMMIT" || \
            git -C "$ORFS" fetch --quiet --depth 1 origin "$ORFS_COMMIT" || \
            { echo "ERROR: cannot fetch ORFS commit $ORFS_COMMIT" >&2; exit 1; }
    fi
    git -C "$ORFS" checkout --quiet "$ORFS_COMMIT"
    log "ORFS checked out at $ORFS_COMMIT"
}

# ------------------------------------------------------------------ KLayout
install_klayout() {
    # ORFS runs the GDS/DRC step as `exec klayout -zz ...`, so it needs the
    # klayout *executable* on PATH, not just the Python module. conda-forge's
    # `klayout` package provides the binary; install it into the runtime env,
    # then symlink it into ~/.local/bin (already on PATH). The symlink works
    # because klayout finds its libraries through an rpath relative to the
    # real binary. Symlinking just klayout (instead of putting the whole
    # conda bin on PATH) avoids shadowing python3 and other system tools.
    if command -v klayout >/dev/null 2>&1; then
        log "KLayout already available ($(command -v klayout))"
        return 0
    fi
    log "installing KLayout (optional finish-stage GDS/DRC dependency)"
    "$BIN_DIR/micromamba" install -y -p "$PREFIX/runtime" -c conda-forge klayout 2>&1 | tail -1 || \
        log "KLayout install failed (optional; GDS export needs it)"
    if [[ -x "$PREFIX/runtime/bin/klayout" ]]; then
        ln -sf "$PREFIX/runtime/bin/klayout" "$BIN_DIR/klayout"
        log "KLayout symlinked into $BIN_DIR/klayout"
    fi
    return 0
}

# -------------------------------------------------------------- env file
write_env() {
    local ENVF="$PREFIX/env.sh"
    cat > "$ENVF" <<EOF
# Generated by tools/install/install_linux.sh. Use the pinned RTL-to-GDS toolchain
# in user space (no sudo, no Docker). Source this, then run the flow:
#   source $ENVF
#   bash tools/run_synth.sh --design counter
export RTL_TOOLCHAIN_PREFIX="$PREFIX"
export ORFS_ROOT="$PREFIX/ORFS"
export OPENROAD_EXE="$PREFIX/openroad/usr/bin/openroad"
export OPENSTA_EXE="$PREFIX/openroad/usr/bin/sta"
export YOSYS_EXE="$PREFIX/yosys/bin/yosys"
# OpenROAD links tclreadline but not readline; preload the conda readline so
# tclreadline's rl_* symbols resolve, and put the bundled + conda libs first.
export LD_LIBRARY_PATH="$PREFIX/runtime/lib:$PREFIX/openroad/opt/or-tools/lib:$PREFIX/openroad/usr/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
export LD_PRELOAD="$PREFIX/runtime/lib/libreadline.so.8\${LD_PRELOAD:+:\$LD_PRELOAD}"
# ~/.local/bin holds micromamba and the klayout symlink; the rest of the
# conda runtime bin is deliberately NOT on PATH so it cannot shadow the
# system python3 that ORFS uses.
export PATH="$BIN_DIR:\$PATH"
EOF
    log "wrote environment file: $ENVF"
}

# --------------------------------------------------------------------- main
if [[ "$MODE" == "check" ]]; then
    bash "$(dirname "$0")/bootstrap.sh" --check || true
    exit 0
fi

install_sim
if [[ "$MODE" == "sim" ]]; then
    log "simulation-only mode: physical-design tools not installed"
    exit 0
fi

install_micromamba
install_yosys
install_openroad
install_orfs
install_klayout
write_env

log "DONE. Activate with:  source $PREFIX/env.sh"
log "Then verify:          bash tools/install/bootstrap.sh --check"
