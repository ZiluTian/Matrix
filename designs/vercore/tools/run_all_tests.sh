#!/usr/bin/env bash
# run_all_tests.sh - build + verify every directed test, print a summary table.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
mkdir -p sw/build || exit 1
PASS=0
FAIL=0
for t in t_alu t_mul t_mem t_branch t_md5; do
  echo "===== $t ====="
  if bash tools/run_test.sh "$t" > "sw/build/$t.run.log" 2>&1; then
    grep -E 'RESULT|cycles=|mismatches=' "sw/build/$t.run.log" | head -4
    PASS=$((PASS+1))
  else
    echo "FAILED (see sw/build/$t.run.log)"
    tail -5 "sw/build/$t.run.log"
    FAIL=$((FAIL+1))
  fi
done
echo
echo "SUMMARY: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
