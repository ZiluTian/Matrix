# Counter ASAP7 smoke run

This archive records the post-restructure ORFS run for `demo_counter`.
It reached final GDS at the 1,000 ps clock target. The extracted timing
report shows `wns max 0.00`, `tns max 0.00`, zero setup violations, and
zero hold violations. OpenROAD detailed routing reported zero violations.
The separate flat KLayout ASAP7 deck reported **553 markers** on the
archived GDS. The [DRC triage lab](../../DRC_LAB.md) ranks those markers by
rule and explains why the router and the flat deck disagree.

![Counter final standard-cell placement in OpenROAD](final_placement.webp.png)

The image shows standard-cell placement in the die. Use the DEF or GDS
to inspect actual layout geometry, and the reports for timing and DRC.
For the annotated, grouped view with measured areas and the
regeneration commands, see the [figure guide](../../../images/README.md#physical-floorplan).

This run predates the flow-log archive: no `counter_flow.log` was kept
beside these files ([STATUS.md](../../../../STATUS.md) records this), so
per-stage wall times and transcript-only checks are unavailable and the
archived reports are the evidence.

| Artifact | How to read it |
| --- | --- |
| [`1_2_yosys.v`](1_2_yosys.v), [`synth_stat.txt`](synth_stat.txt) | Mapped synthesis netlist and cell counts. |
| [`2_floorplan_final.rpt`](2_floorplan_final.rpt) | Early timing after floorplanning. Compare with the finish report after routing and extraction. |
| [`6_final.v`](6_final.v), [`6_final.sdc`](6_final.sdc), [`6_final.spef`](6_final.spef) | Finished logical netlist, constraints, and extracted parasitics. |
| [`6_final.def`](6_final.def), [`6_final.gds`](6_final.gds) | Placed and routed interchange data and streamed mask geometry. |
| [`6_finish.rpt`](6_finish.rpt) | Search for `finish report_wns` and `finish report_tns`, then `setup violation count` and `hold violation count`. |
| [`5_route_drc.rpt`](5_route_drc.rpt) | Empty because the detailed router recorded no violations. |
| [`6_drc_count.rpt`](6_drc_count.rpt), [`6_drc.lyrdb`](6_drc.lyrdb) | The flat KLayout count and marker database. Load the GDS in KLayout and open the database in the marker browser to locate violations by rule. |

From the repository root in WSL:

```bash
git lfs pull
bash tools/run_synth.sh --design counter
flow="${ORFS_ROOT:-/root/ORFS-may}/flow"
grep -E '^(wns max|tns max|setup violation count|hold violation count)' \
  "$flow/reports/asap7/counter/base/6_finish.rpt"
archive=designs/counter/pnr/runs/smoke
python3 tools/visualization/def_layer_images.py "$archive/6_final.def" build/counter-layers --title Counter
bash tools/verification/run_gds_drc.sh "$archive/6_final.gds" build/counter-drc
```

Expect the timing summary above, layer PNGs (including `metal_all.png`),
and a fresh KLayout marker database and count in `build/counter-drc/`.
For comparison with the archived count, use the same ASAP7 deck and
KLayout version (0.28.16). The router and the flat deck check different
rules, so their counts should be read separately.
