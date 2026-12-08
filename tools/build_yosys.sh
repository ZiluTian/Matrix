#!/usr/bin/env bash
# build_yosys.sh - build Yosys master (CMake build, TCL on by default) for ORFS
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

echo "[yosys] installing build deps ..."
apt-get install -y --no-install-recommends \
    g++ cmake ninja-build bison flex libreadline-dev tcl-dev pkg-config \
    libffi-dev zlib1g-dev clang 2>&1 | tail -2

if [ ! -d /root/yosys ]; then
    echo "[yosys] cloning ..."
    git clone --depth 1 https://github.com/YosysHQ/yosys.git /root/yosys
fi

cd /root/yosys
# vendored submodules (ABC etc.) are required; a plain clone leaves them empty.
# Idempotent: no-op if already initialized.
echo "[yosys] initializing submodules ..."
git submodule update --init --recursive --depth 1 2>&1 | tail -3

echo "[yosys] verifying Tcl detection (needed for -c/--tcl-scriptfile) ..."
pkg-config --modversion tcl || { echo "pkg-config cannot find tcl - Tcl support would be disabled"; exit 1; }

echo "[yosys] configuring (release preset) ..."
# drop stale cache so Tcl detection is re-run (previous configure ran without
# pkg-config installed, which silently disabled Tcl integration)
rm -f build-rel/CMakeCache.txt
cmake --preset release 2>&1 | tail -5

echo "[yosys] building (-j$(nproc)) ..."
cmake --build build-rel --config Release --parallel "$(nproc)" 2>&1 | tail -5

echo "[yosys] locate binary:"
find /root/yosys/build-rel -maxdepth 2 -name 'yosys*' -type f | head -5
BIN=$(find /root/yosys/build-rel -maxdepth 2 -name 'yosys' -type f | head -1)
if [ -z "$BIN" ]; then
    # some layouts name it yosys- or put it elsewhere
    BIN=$(find /root/yosys/build-rel -name 'yosys*' -type f -perm -u+x | head -1)
fi
echo "[yosys] binary: $BIN"
"$BIN" -V
echo "[yosys] check -unit_delay support:"
"$BIN" -h read_liberty 2>&1 | grep -c unit_delay && echo "unit_delay: PRESENT" || echo "unit_delay: MISSING"
echo "[yosys] check -c/--tcl-scriptfile support:"
"$BIN" --help 2>&1 | grep -q 'tcl-scriptfile' && echo "tcl-scriptfile: PRESENT" || echo "tcl-scriptfile: MISSING"
echo "[yosys] DONE"
