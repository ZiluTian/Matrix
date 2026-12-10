#!/usr/bin/env bash
# Run from an environment where GPGPU-Sim's setup_environment was sourced.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
CONFIG="$(realpath "${1:?usage: run.sh GPGPU_SIM_CONFIG_DIR [compute_70]}")"
ARCH="${2:-compute_70}"
: "${GPGPUSIM_ROOT:?source GPGPU-Sim setup_environment before running this script}"
command -v nvcc >/dev/null
test -f "$CONFIG/gpgpusim.config"

OUT="$ROOT/build/gpgpu-sim"
mkdir -p "$OUT"
cd "$ROOT"
bash tools/run_sim.sh warp4 "$OUT/warp4.vvp" +reference_rom > "$OUT/warp4.log"
bash tools/run_sim.sh warp2x4 "$OUT/warp2x4.vvp" +reference_rom > "$OUT/warp2x4.log"
python3 tools/benchmarks/gpgpu_sim/translate.py "$OUT/warp4.log" "$OUT/warp2x4.log" \
    --output "$OUT/translated.cuh"
nvcc --cudart=shared -gencode "arch=$ARCH,code=$ARCH" -I "$OUT" \
    tools/benchmarks/gpgpu_sim/reference.cu -o "$OUT/reference"

runtime="$(ldd "$OUT/reference" | awk '/libcudart\.so/ {print $3; exit}')"
if [[ ! -f "$runtime" || "$(realpath "$runtime")" != "$(realpath "$GPGPUSIM_ROOT")/"* ]]; then
    echo "ERROR: libcudart did not resolve to the GPGPU-Sim installation: $runtime" >&2
    exit 1
fi

mkdir -p "$OUT/run"
cp -a "$CONFIG/." "$OUT/run/"
(
    cd "$OUT/run"
    "$OUT/reference" > "$OUT/reference.log" 2>&1
) || { echo "GPGPU-Sim run failed; see $OUT/reference.log" >&2; exit 1; }
python3 "$ROOT/tools/benchmarks/gpgpu_sim/compare.py" \
    "$OUT/reference.log" "$OUT/warp4.log" "$OUT/warp2x4.log"
