# RNG initial ASAP7 run

The xorshift32 generator at source revision `77d73f6` ran through
OpenROAD Flow Scripts to final GDS. The build used the [shared flow
configuration](../../../../../tools/README.md) with the timing and
floorplan inputs from the [RNG profile](../../../config.mk).

| Metric | Recorded result |
| --- | --- |
| Clock constraint | 2,000 ps (500 MHz) |
| Extracted timing | Zero setup and hold violations; setup WNS and TNS both 0.00 ps |
| Estimated minimum clock period | 387.70 ps (2,579.33 MHz) |
| Standard-cell area | 54.14 µm² |
| Die dimensions | 40 × 40 µm |
| OpenROAD detailed-route violations | 0 |
| Flat KLayout ASAP7 DRC | 2,870 markers |

The 500 MHz constraint was met. The minimum period is the timing
tool's estimate for this particular routed layout.

![Finished RNG standard-cell placement](final_placement.webp.png)

This placement image shows where the tool placed the cells inside the
die. To identify the state register and the shift-and-XOR stages, use
the [logical datapath](../../../images/README.md).

| Artifact | What to inspect |
| --- | --- |
| [`1_2_yosys.v`](1_2_yosys.v), [`synth_stat.txt`](synth_stat.txt) | Mapped hardware and synthesis cell statistics. |
| [`2_floorplan_final.rpt`](2_floorplan_final.rpt) | Early timing before clock-tree synthesis and routing. |
| [`6_final.def`](6_final.def), [`6_final.gds`](6_final.gds) | Placed and routed geometry and its streamed layout. |
| [`6_final.v`](6_final.v), [`6_final.sdc`](6_final.sdc), [`6_final.spef`](6_final.spef) | Finished logical netlist, applied constraints, and extracted parasitics. |
| [`6_finish.rpt`](6_finish.rpt), [`6_report.json`](6_report.json) | Final timing, area, power, and power-grid metrics. Look for `setup violation count`, `hold violation count`, `core_clock period_min`, `finish__design__instance__area__stdcell`, and the `power`/`powergrid` keys. |
| [`5_route_drc.rpt`](5_route_drc.rpt) | The detailed-router report is empty because the final router violation count was zero. |
| [`6_drc_count.rpt`](6_drc_count.rpt), [`6_drc.lyrdb`](6_drc.lyrdb) | KLayout 0.28.16 ran the ASAP7 deck in flat mode on the archived GDS. Open the database in KLayout's marker browser to see the rules and locations. |
| [`rng_flow.log`](rng_flow.log) | Full OpenROAD flow transcript. Per-stage `Report metrics` blocks give the design area and utilization after floorplan, global place, resizer, detailed place, CTS, global route, and finish; the CTS block records the clock-tree sink count (32) and clustering. The finish block also carries the flow's vectorless power and static IR reports. |

OpenROAD's router and the independent KLayout deck check different
rules. The zero router count and 2,870 KLayout markers describe
different checks on this layout.

From the repository root in WSL:

```bash
git lfs pull
bash tools/run_synth.sh --design rng
flow="${ORFS_ROOT:-/root/ORFS-may}/flow"
grep -E '^(wns max|tns max|core_clock period_min|setup violation count|hold violation count)' \
  "$flow/reports/asap7/rng/base/6_finish.rpt"
archive=designs/rng/pnr/runs/initial
python3 tools/visualization/def_layer_images.py "$archive/6_final.def" build/rng-layers --title RNG
bash tools/verification/run_gds_drc.sh "$archive/6_final.gds" build/rng-drc
```

The flow writes the final GDS and DEF to `results/asap7/rng/base/`
under the ORFS flow directory. The image command reads the archived
DEF and writes `metal_all.png` and individual layer PNGs under
`build/rng-layers/`. The DRC command checks the archived GDS and
writes a fresh marker database and count under `build/rng-drc/`.
