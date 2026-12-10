# TPU initial ASAP7 run

The 4 × 4 tensor tile from `37f0ba2` completed the shared OpenROAD
flow through final GDS. The layout covers the signed INT8 array and
its RTL controller; the Transformer weights and software host are
outside the synthesized design.

| Metric | Recorded result |
| --- | --- |
| Clock constraint | 2,000 ps (500 MHz) |
| Extracted timing | Zero setup and hold violations; setup WNS and TNS both 0.00 ps |
| Estimated minimum clock period | 1,071.13 ps (933.59 MHz) |
| Reported standard-cell area | 1,429.01 µm² |
| OpenROAD detailed-route violations | 0 |

![Post-route TPU floorplan with real placement and named logic-group areas](../../../images/physical_floorplan.png)

The [figure guide](../../../images/README.md#physical-floorplan) explains
the named groups and exclusions. The sum plotted there omits physical
filler, tap, and endcap cells; use the JSON below for the tool's area
metric.

| Artifact | What to inspect |
| --- | --- |
| [`1_2_yosys.v`](1_2_yosys.v), [`synth_stat.txt`](synth_stat.txt) | Mapped netlist and cell statistics. |
| [`tpu_flow.log`](tpu_flow.log) | Full OpenROAD flow transcript. Per-stage `Report metrics` blocks give the design area and utilization after floorplan, global place, resizer, detailed place, CTS, global route, and finish; the CTS block records the clock-tree sink count and clustering. |
| [`2_floorplan_final.rpt`](2_floorplan_final.rpt) | Early timing before placement and routing. |
| [`6_final.def`](6_final.def), [`6_final.gds`](6_final.gds) | Actual placed and routed geometry and the streamed layout. |
| [`6_final.v`](6_final.v), [`6_final.sdc`](6_final.sdc), [`6_final.spef`](6_final.spef) | Finished netlist, applied timing constraints, and extracted parasitics. |
| [`6_finish.rpt`](6_finish.rpt), [`6_report.json`](6_report.json) | Extracted timing and area. Read `core_clock period_min` for the clock estimate and `finish__design__instance__area__stdcell` for the area above. |
| [`5_route_drc.rpt`](5_route_drc.rpt) | Empty because the detailed router found zero final violations. A separate final-GDS DRC is not part of this archive. |

From the repository root in WSL:

```bash
git lfs pull
bash tools/run_synth.sh --design tpu
flow="${ORFS_ROOT:-/root/ORFS-may}/flow"
grep -E '^(wns max|tns max|core_clock period_min|setup violation count|hold violation count)' \
  "$flow/reports/asap7/tpu/base/6_finish.rpt"
```

The flow writes `6_final.gds` and `6_final.def` to
`$flow/results/asap7/tpu/base/`. To recreate the area-labeled image
from `6_final.odb`, use the
[shared placement commands](../../../../../tools/README.md#color-placement-by-logic-block).
