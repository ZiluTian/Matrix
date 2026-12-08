#!/usr/bin/env bash
# run_coremark_test.sh - build + run CoreMark (2K performance run) on VerCore.
#
# Usage: run_coremark_test.sh <iterations> [max_cycles]
#
# No Spike trace comparison here: a full commit trace of a multi-million
# instruction benchmark run is impractical, and functional correctness is
# established by the EEMBC known-CRC check inside cm_main.c (crclist /
# crcmatrix / crcstate must equal the published values for the 2K
# performance run) on top of the cycle-exact directed tests.
#
# The testbench reports the timed region (START/STOP markers around
# iterate()); the CoreMark score is computed offline:
#     score = ITERATIONS * f_Hz / timed_cycles
set -euo pipefail

ITERS="${1:?usage: run_coremark_test.sh <iterations> [max_cycles]}"
MAXC="${2:-50000000}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CM=sw/coremark
PORT=sw/coremark_port

mkdir -p sw/build build

echo "[coremark] building (ITERATIONS=$ITERS, TOTAL_DATA_SIZE=2000) ..."
riscv64-unknown-elf-gcc -march=rv32izmmul -mabi=ilp32 -O2 -g \
    -nostdlib -nostartfiles -ffreestanding -fno-builtin \
    -T sw/vercore.ld -I sw -I "$CM" -I "$PORT" \
    -DTOTAL_DATA_SIZE=2000 -DITERATIONS="$ITERS" \
    sw/crt0.S "$PORT/cm_main.c" \
    "$CM/core_list_join.c" "$CM/core_matrix.c" "$CM/core_state.c" \
    "$CM/core_util.c" \
    -lgcc \
    -o sw/build/coremark.elf
# -lgcc: CoreMark's core_list_init does `blksize / per_item` (non-power-of-2
# constant); GCC emits a call to the SOFTWARE division routine __udivsi3,
# which uses only RV32I base instructions (no div/rem hardware needed).

python3 tools/elf2hex.py sw/build/coremark.elf sw/build/coremark.hex

iverilog -g2012 -I rtl -o build/coremark.vvp \
    rtl/cache_model.v rtl/regfile.v rtl/riscv_zmmul_mul.v \
    rtl/if_stage.v rtl/id_stage.v rtl/ex_stage.v rtl/mem_stage.v \
    rtl/wb_stage.v rtl/vercore.v tb/vercore_tb.v

echo "[coremark] simulating (max=$MAXC cycles) ..."
vvp build/coremark.vvp "+hex=sw/build/coremark.hex" "+trace=none" "+max=$MAXC"