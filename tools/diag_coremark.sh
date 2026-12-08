#!/usr/bin/env bash
# diag_coremark.sh - diagnose why the CoreMark run doesn't complete.
# Builds an ITERATIONS=1 variant, runs it under Spike (fast), and reports:
#   - whether it completes (writes a magic to 0x10)
#   - how many instructions 1 iteration costs
#   - the START marker / PC hot spots
set -uo pipefail
cd "$(dirname "$0")/.."

CM=sw/coremark
PORT=sw/coremark_port
mkdir -p sw/build

echo "== build ITERATIONS=1 variant =="
riscv64-unknown-elf-gcc -march=rv32izmmul -mabi=ilp32 -O2 -g \
    -nostdlib -nostartfiles -ffreestanding -fno-builtin \
    -T sw/vercore.ld -I sw -I "$CM" -I "$PORT" \
    -DTOTAL_DATA_SIZE=2000 -DITERATIONS=1 \
    sw/crt0.S "$PORT/cm_main.c" \
    "$CM/core_list_join.c" "$CM/core_matrix.c" "$CM/core_state.c" \
    "$CM/core_util.c" \
    -lgcc -o sw/build/coremark1.elf 2>&1 | grep -v 'RWX permissions' || true
ls -l sw/build/coremark1.elf

echo "== Spike run: 4M instruction cap, commit log =="
LOG=/tmp/cm1.log
spike --no-dm --disable-dtb --isa=rv32izmmul -m0:65536 \
      --instructions=4000000 --log-commits --log=$LOG \
      sw/build/coremark1.elf >/dev/null 2>&1
echo "commit lines: $(wc -l < $LOG)"

echo "-- START marker (store 0x53544152 to 0x14)? --"
grep -c "mem 0x00000014 0x53544152" $LOG
echo "-- STOP marker (store 0x53544f50 to 0x14)? --"
grep -c "mem 0x00000014 0x53544f50" $LOG
echo "-- completion magic to 0x10 (PASS/FAIL/DONE)? --"
grep -E "mem 0x00000010 0x00000001|mem 0x00000010 0x0000baad|mem 0x00000010 0xdead" $LOG | tail -3 || echo "  (none)"
echo "-- CRC result stores to 0x18..0x24? --"
grep -E "mem 0x000000(18|19|1a|1b|1c|1d|1e|1f|20|21|22|23|24) " $LOG | tail -8 || echo "  (none)"

echo "-- PC histogram (top 12) --"
grep -oE '0x0000[0-9a-f]{4} \(' $LOG | sort | uniq -c | sort -rn | head -12
echo "-- last 6 commit lines --"
tail -6 $LOG

echo "-- timed region: instructions between START and STOP markers --"
S=$(grep -n "mem 0x00000014 0x53544152" $LOG | cut -d: -f1)
E=$(grep -n "mem 0x00000014 0x53544f50" $LOG | cut -d: -f1)
if [ -n "$S" ] && [ -n "$E" ]; then
    echo "START at log line $S, STOP at log line $E -> $((E - S)) committed instructions in timed region (1 iteration)"
else
    echo "markers not found (S=$S E=$E)"
fi
