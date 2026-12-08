#!/usr/bin/env bash
# run_test.sh - full VerCore test flow for one program (run inside WSL):
#   1. build sw/tests/<TEST>.c (or example/<TEST>.c for TEST=hello)
#      -> build/<TEST>.elf
#   2. Spike commit log -> trace (truncated at the magic-word store)
#   3. ELF -> $readmemh byte hex
#   4. Icarus simulation with trace comparison + CPI report
#
# Usage: ./tools/run_test.sh <test_name>          (e.g. t_alu)
#        INSN_LIMIT=<n> ./tools/run_test.sh <test_name>
set -euo pipefail

TEST="${1:?usage: run_test.sh <test_name>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INSN_LIMIT="${INSN_LIMIT:-2000000}"
MAX_CYCLES="${MAX_CYCLES:-5000000}"

# Source location: the worked example lives in example/, the directed
# suite in sw/tests/.
if [ "$TEST" = hello ]; then
  SRC="$ROOT/example/hello.c"
else
  SRC="$ROOT/sw/tests/$TEST.c"
fi

cd "$ROOT/sw"
mkdir -p build
riscv64-unknown-elf-gcc -march=rv32izmmul -mabi=ilp32 -O2 -g -nostdlib \
    -nostartfiles -ffreestanding -fno-builtin -T vercore.ld -I. \
    -nostdlib crt0.S "$SRC" -o "build/$TEST.elf"

cd "$ROOT/sw/build"
# Spike: commit log goes to the file given by --log (stdout/stderr carry
# only warnings). Stop the log at the magic store (programs spin forever
# afterwards); the tohost warning is harmless.
spike --no-dm --disable-dtb --isa=rv32izmmul -m0:65536 \
      --instructions="$INSN_LIMIT" --log-commits --log="$TEST.commit.log" \
      "$TEST.elf" 2>/dev/null || true
awk '{print} /mem 0x00000010/{exit}' "$TEST.commit.log" > "$TEST.commit.trunc"
mv "$TEST.commit.trunc" "$TEST.commit.log"

python3 "$ROOT/tools/spike_trace2txt.py" "$TEST.commit.log" "$TEST.trace"
python3 "$ROOT/tools/elf2hex.py" "$TEST.elf" "$TEST.hex"

cd "$ROOT"
mkdir -p build
iverilog -g2012 -I rtl -o "build/$TEST.vvp" \
    rtl/cache_model.v rtl/regfile.v rtl/riscv_zmmul_mul.v \
    rtl/if_stage.v rtl/id_stage.v rtl/ex_stage.v rtl/mem_stage.v \
    rtl/wb_stage.v rtl/vercore.v tb/vercore_tb.v

vvp "build/$TEST.vvp" "+hex=sw/build/$TEST.hex" \
    "+trace=sw/build/$TEST.trace" "+max=$MAX_CYCLES"
