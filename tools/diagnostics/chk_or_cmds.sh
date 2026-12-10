#!/usr/bin/env bash
# chk_or_cmds.sh - data-driven compat check: extract every `log_cmd NAME`
# (and bare OpenROAD command) from ORFS stage + asap7 platform scripts, and
# report the ones the prebuilt openroad binary does not know.
set -uo pipefail
FLOW=/root/ORFS/flow
CMP=/tmp/or_cmds.txt
[ -s "$CMP" ] || { echo "run tools/diagnostics/scan_openroad_compat.sh first (builds $CMP)"; exit 1; }

# stage scripts that still need to run (floorplan partially done; include all
# to catch anything) + platform openRoad scripts
SCRIPTS="$FLOW/scripts $FLOW/platforms/asap7/openRoad"

# 1. explicit log_cmd names
grep -rhoE 'log_cmd[[:space:]]+[a-zA-Z_][a-zA-Z0-9_]*' $SCRIPTS --include='*.tcl' 2>/dev/null |
    awk '{print $2}' | sort -u > /tmp/or_logcmds.txt

# 2. also check flags ORFS passes to the known-problematic commands
echo "== log_cmd targets unknown to prebuilt openroad =="
while read -r c; do
    grep -qx -- "$c" "$CMP" || echo "  MISSING-CMD: $c"
done < /tmp/or_logcmds.txt

echo "== flag check: help text of key commands (prebuilt) =="
for c in check_placement set_placer_config repair_timing detailed_placement; do
    echo "--- help $c ---"
    echo "help $c; exit 0" > /tmp/h.tcl
    openroad -no_init -exit /tmp/h.tcl 2>&1 | grep -vE '^(This|\*\*|Components|OpenROAD |Features|\[INFO)' | head -8
done
echo "== done =="