#!/usr/bin/env bash
# scan_openroad_compat.sh - find OpenROAD commands used by ORFS stage scripts
# that the installed (prebuilt) openroad binary does not know.
set -uo pipefail
ORFS=/root/ORFS
FLOW=$ORFS/flow

# 1. dump the prebuilt openroad's command table (once)
CMP=/tmp/or_cmds.txt
if [ ! -s "$CMP" ]; then
    echo 'puts [join [lsort [info commands]] "\n"]; exit 0' > /tmp/dump_cmds.tcl
    openroad -no_init -exit -threads 1 /tmp/dump_cmds.tcl 2>/dev/null | grep -vE '^(This|\*\*|Components|OpenROAD |Features|\[INFO)' > "$CMP"
fi
echo "prebuilt openroad knows $(wc -l < "$CMP") commands"

# 2. collect candidate command names from ORFS stage scripts + asap7 platform scripts
#    patterns: "log_cmd NAME", bare "NAME -flag" at statement start, "ord::NAME"
grep -rhoE 'log_cmd +[a-z_][a-z0-9_]*|^[[:space:]]*[a-z_][a-z0-9_]* +-' \
    "$FLOW"/scripts/*.tcl "$FLOW"/platforms/asap7/openRoad/*.tcl \
    "$FLOW"/platforms/asap7/openRoad/pdn/*.tcl 2>/dev/null |
    sed -E 's/log_cmd +//; s/^[[:space:]]*//; s/ +-$//' |
    sort -u > /tmp/or_used.txt
echo "scripts reference $(wc -l < /tmp/or_used.txt) distinct command-like tokens"

# 3. report tokens that are NOT in the prebuilt command table
echo "== tokens referenced by ORFS scripts but unknown to prebuilt openroad =="
while read -r t; do
    [ -z "$t" ] && continue
    if ! grep -qx -- "$t" "$CMP"; then
        # locate references for context
        locs=$(grep -rln -- "$t" "$FLOW"/scripts/*.tcl "$FLOW"/platforms/asap7 2>/dev/null | sed "s|$FLOW/||" | tr '\n' ' ')
        echo "  $t   <- $locs"
    fi
done < /tmp/or_used.txt
echo "== scan done =="