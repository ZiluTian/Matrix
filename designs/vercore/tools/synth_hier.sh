#!/usr/bin/env bash
# Hierarchy-preserving synthesis of VerCore for module-level area attribution.
# Same ASAP7 NLDM libs + abc script as the ORFS flow, but WITHOUT flatten, so
# every cell keeps its module path (u_stage_ex.*, u_mul.*, ...).
# Output: /tmp/vercore_hier.v  (write to pnr/runs/v2/ to keep it)
set -euo pipefail
RTL="$(cd "$(dirname "$0")/../rtl" && pwd)"
ORFS_ROOT="${ORFS_ROOT:-/root/ORFS-may}"
PLAT="$ORFS_ROOT/flow/platforms/asap7/lib/NLDM"
YOSYS="${YOSYS_EXE:-/root/yosys/build-rel/yosys}"
OUT="${1:-/tmp/vercore_hier.v}"

"$YOSYS" -p "
read_verilog -I$RTL \
  $RTL/vercore.v $RTL/if_stage.v $RTL/id_stage.v $RTL/ex_stage.v \
  $RTL/mem_stage.v $RTL/wb_stage.v $RTL/regfile.v $RTL/rv32_alu.v $RTL/riscv_zmmul_mul.v
hierarchy -top vercore -check
proc
opt
techmap
opt
dfflibmap -liberty $PLAT/asap7sc7p5t_SEQ_RVT_FF_nldm_220123.lib
abc -script $ORFS_ROOT/flow/scripts/abc_speed.script \
  -liberty $PLAT/asap7sc7p5t_AO_RVT_FF_nldm_211120.lib.gz \
  -liberty $PLAT/asap7sc7p5t_INVBUF_RVT_FF_nldm_220122.lib.gz \
  -liberty $PLAT/asap7sc7p5t_OA_RVT_FF_nldm_211120.lib.gz \
  -liberty $PLAT/asap7sc7p5t_SIMPLE_RVT_FF_nldm_211120.lib.gz \
  -liberty $PLAT/asap7sc7p5t_SEQ_RVT_FF_nldm_220123.lib \
  -dont_use '*x1p*_ASAP7*' -dont_use '*xp*_ASAP7*' -dont_use 'SDF*' -dont_use 'ICG*' \
  -D 676
opt
write_verilog $OUT
" 2>&1 | tail -5
echo "wrote $OUT"
grep -cE '^\s+\S+_ASAP7' "$OUT" || true
