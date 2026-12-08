#!/usr/bin/env bash
# chk_grt.sh - check grt::/est:: helper availability in prebuilt openroad,
# and list orfs_load_parasitics call sites in ORFS.
set -uo pipefail
cat > /tmp/grtchk.tcl <<'EOF'
foreach c {grt::have_routes grt::design_is_placed est::parasitics_source} {
  set known [expr {[llength [info commands $c]] > 0}]
  puts "HELPCHK $c $known"
}
exit 0
EOF
openroad -no_init -exit /tmp/grtchk.tcl 2>&1 | grep '^HELPCHK'
echo "== orfs_load_parasitics call sites =="
grep -rn 'orfs_load_parasitics' /root/ORFS/flow/scripts/*.tcl | grep -v 'proc orfs_load_parasitics'