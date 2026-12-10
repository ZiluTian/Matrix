# Warp4 initial ASAP7 run

The initial four-lane tile (`6e0c865`) completed the OpenROAD Flow
Scripts flow through final GDS. This run implements one resident Warp4
warp with its shared scratchpad. Warp2x4 has a separate profile.

| Metric | Recorded result |
| --- | --- |
| Clock target | 2,000 ps (500 MHz) |
| Extracted setup and hold | 0 setup and 0 hold violations; setup WNS/TNS both 0.00 ps |
| Timing estimate | Minimum period 1,804.73 ps; estimated Fmax 554.10 MHz |
| Standard-cell area | 5,123.44 µm² |
| Die | 112.162 × 112.162 µm |
| Maximum slew | 90 violations in the finish report |
| OpenROAD detailed routing | 0 final routing violations |

![Finished Warp4 standard-cell placement on ASAP7](final_placement.webp.png)

The image shows placed cells and die geometry. For the partition into
shared control, four lanes, and scratchpad, see the
[logical floorplan](../../../images/warp4_tile.svg). No placement regions
were reserved for individual lanes.

## Read the artifacts

| Artifact | What to inspect |
| --- | --- |
| [`1_2_yosys.v`](1_2_yosys.v), [`synth_stat.txt`](synth_stat.txt) | The technology-mapped netlist and Yosys cell statistics. |
| [`warp4_flow.log`](warp4_flow.log) | Full OpenROAD flow transcript. Per-stage `Report metrics` blocks give the design area and utilization after floorplan, global place, resizer, detailed place, CTS, global route, and finish; the CTS block records the clock-tree sink count and clustering. |
| [`2_floorplan_final.rpt`](2_floorplan_final.rpt) | Early timing before clock-tree synthesis and routing. |
| [`6_final.def`](6_final.def), [`6_final.gds`](6_final.gds) | Placed and routed geometry and the streamed layout. |
| [`6_final.v`](6_final.v), [`6_final.sdc`](6_final.sdc), [`6_final.spef`](6_final.spef) | Finished netlist, constraints, and extracted parasitics. |
| [`6_finish.rpt`](6_finish.rpt), [`6_report.json`](6_report.json) | Finish timing and design metrics. Find `core_clock period_min`, `setup violation count`, and `max slew violation count` in the report. Read `finish__design__instance__area__stdcell` in the JSON for cell area. |
| [`5_route_drc.rpt`](5_route_drc.rpt) | Empty after detailed routing converged to zero router violations. KLayout exported the GDS; this archive has no separate flat KLayout DRC result. |

The clock target was met in this run. The slew violations are a separate
electrical check and remain visible in the archived report; their
composition and diagnosis starting points are in the
[physical-design guide](../../README.md#the-90-max-slew-violations).

## Reproduce and inspect

From the repository root in WSL:

```bash
git lfs pull
bash tools/run_synth.sh --design warp4
flow="${ORFS_ROOT:-/root/ORFS-may}/flow"
grep -E '^(wns max|tns max|core_clock period_min|max slew violation count|setup violation count|hold violation count)' \
  "$flow/reports/asap7/warp4/base/6_finish.rpt"
python3 tools/visualization/def_layer_images.py designs/warp4/pnr/runs/initial/6_final.def \
  build/warp4-initial-layers --title Warp4
```

The shared runner produces `6_final.gds`, `6_final.def`, and a finish
report in the ORFS workspace. To reproduce the archived configuration,
use the corresponding source revision and the
[pinned toolchain](../../../../../tools/README.md). Later RTL or tool
changes can change timing and layout. The render command reads the
archived DEF and writes metal-layer views including `metal_all.png`.
