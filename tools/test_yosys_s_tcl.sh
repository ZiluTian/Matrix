#!/usr/bin/env bash
# test_yosys_s_tcl.sh - does yosys 0.71 -s execute a .tcl script like old -c?
set -uo pipefail
Y=/root/yosys/build-rel/yosys
cat > /tmp/t.v <<'EOF'
module t(input a, output b);
    assign b = a;
endmodule
EOF
cat > /tmp/t.tcl <<'EOF'
puts {TCL-EXEC-OK}
read_verilog /tmp/t.v
hierarchy -check -top t
write_rtlil /tmp/t.rtlil
puts {SCRIPT-DONE}
EOF
rm -f /tmp/t.rtlil
"$Y" -s /tmp/t.tcl 2>&1 | tail -8
echo "---"
ls -l /tmp/t.rtlil 2>/dev/null && echo "RTLIL WRITTEN: -s handles TCL scripts" || echo "NO RTLIL: -s does not run TCL"
