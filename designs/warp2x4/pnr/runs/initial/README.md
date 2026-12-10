# Warp2x4 initial ASAP7 run

The two-warp tile (`dual_warp_tile`) completed the OpenROAD Flow Scripts
flow through final GDS on the pinned toolchain. This run implements two
resident four-lane warps sharing one issue slot and a 128-byte
scratchpad, with a round-robin arbiter between them.

The clock target was met: **0 setup and 0 hold violations** against the
[2,000 ps](../../../constraint.sdc) constraint, with the worst path
finishing **+160.19 ps** early (the `wns max` line reads 0.00 because
no endpoint violates), and the detailed router converged to **0**
routing violations. This is a single clean run, so there is no fix iteration to
compare against; see the [VerCore runs](../../../../vercore/pnr/runs/README.md)
for a worked example of a design that missed its target and was improved.

| Metric | Recorded result |
| --- | --- |
| Clock target | 2,000 ps (500 MHz) |
| Extracted setup and hold | 0 setup and 0 hold violations; setup WNS/TNS both 0.00 ps; worst slack +160.19 ps (MET) |
| Timing estimate | Minimum period 1,839.81 ps; estimated Fmax 543.54 MHz |
| Standard-cell area | 9,559.65 µm² |
| Die | 149.849 × 149.849 µm (design area 9,560 µm² at 48 % utilization) |
| Maximum slew | 0 violations in the finish report |
| Total power (vectorless) | 67.9 mW |
| OpenROAD detailed routing | 0 final routing violations |

## Read the artifacts

| Artifact | What to inspect |
| --- | --- |
| [`synth_stat.txt`](synth_stat.txt), [`synth_check.txt`](synth_check.txt) | Yosys cell statistics and the post-synthesis sanity check. |
| [`2_floorplan_final.rpt`](2_floorplan_final.rpt) | Early timing and die sizing before clock-tree synthesis and routing. |
| [`warp2x4_flow.log`](warp2x4_flow.log) | Full stage transcript: area breakdown, power, antenna, PDN, and the routing-DRC countdown. |
| [`5_route_drc.rpt`](5_route_drc.rpt) | Empty after detailed routing converged to zero router violations. |
| [`6_finish.rpt`](6_finish.rpt), [`6_report.json`](6_report.json) | Finish timing and design metrics. Find `core_clock period_min`, `setup violation count`, and `max slew violation count` in the report. Read `finish__design__instance__area__stdcell` in the JSON for cell area. |

The larger physical outputs of this run — `6_final.def`, `6_final.gds`,
`6_final.spef`, `6_final.v`, `1_2_yosys.v`, and the finish-stage
placement and routing renders — are Git LFS object types in this
repository, but they were **not preserved** for this run. That is a
record-keeping gap, not a tooling limit: `git-lfs` is installed here and
carries the other designs' GDS. Regenerate them with
`bash tools/run_synth.sh --design warp2x4`; the committed text
artifacts above are the measured results.

## How the routing DRC reached zero

The detailed router (TritonRoute) runs iterative optimization passes and
re-counts violations each pass. The [`warp2x4_flow.log`](warp2x4_flow.log)
records the `DRT-0199` countdown for this run:

```
DRT-0199  Number of violations = 25181.   <- 1st optimization pass, mid-route
          Number of violations =  3239.
          Number of violations =  2310.
          Number of violations =    88.
          Number of violations =     8.
          Number of violations =     7.   (two guide/stubborn-tile passes)
          Number of violations =     0.   <- final, converged
```

The mid-route counts are transient: the router exposes each conflict,
then reroutes or spreads the offending nets. Only the final `0` is the
verdict, and [`5_route_drc.rpt`](5_route_drc.rpt) is empty to confirm it.
This is routing DRC (layout design-rule conflicts), which is separate
from the timing `wns`/`tns` check; both are zero here.

## Hard gates (vercore-style)

The flow log ends with every correctness gate satisfied:

```
[INFO ANT-0002] Found 0 net violations.
[INFO ANT-0001] Found 0 pin violations.
[INFO DRT-0199]   Number of violations = 0.
[INFO PSM-0040] All shapes on net VDD are connected.
[INFO PSM-0040] All shapes on net VSS are connected.
[INFO] No orphan cells in the final layout
```

## Verify

From the repository root, with the [pinned toolchain](../../../../../tools/README.md):

```bash
bash tools/run_synth.sh --design warp2x4
flow="${ORFS_ROOT:-$HOME/.local/share/rtl-toolchain/ORFS}/flow"
grep -E '^(wns max|tns max|setup violation count|hold violation count|max slew violation count)' \
  "$flow/reports/asap7/warp2x4/base/6_finish.rpt"
grep -E 'DRT-0199|ANT-000[12]|PSM-0040|No orphan' "$ORFS_ROOT/warp2x4_flow.log" | tail -7
```

Expect `wns max 0.00`, `core_clock period_min = 1839.81 fmax = 543.54`,
and the five hard-gate lines above with zero violations. The last
detailed-route query checks the router's own rules; the archived run has
no separate flat KLayout DRC result. The
[annotated VerCore reports](../../../../vercore/pnr/REPORTS.md) explain the
same finish-report sections with printed examples.