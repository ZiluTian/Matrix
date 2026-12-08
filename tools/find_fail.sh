#!/usr/bin/env bash
# find_fail.sh - locate the first jump to test_fail in a spike commit log
# and print surrounding context.
set -u
LOG="${1:?usage: find_fail.sh <commit.log> [test_fail_addr]}"
ADDR="${2:-}"
# find the line with a jal targeting test_fail: look for 'jal' lines whose
# encoding jumps backwards... simpler: find first store to 0x10 and print 12 lines before it
LINE=$(grep -n 'mem 0x00000010' "$LOG" | head -1 | cut -d: -f1)
if [ -z "$LINE" ]; then
  echo "no magic store found"
  exit 1
fi
START=$((LINE - 14))
[ "$START" -lt 1 ] && START=1
sed -n "${START},${LINE}p" "$LOG"