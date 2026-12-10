# Warp4 physical design

The [initial run archive](runs/initial/README.md) contains the completed
ASAP7 layout, placement image, timing reports, and measured results.

The [ASAP7 profile](../config.mk) maps `gpu_warp_tile` from RTL. The
standard-cell netlist includes four VerCore register-file and ALU
instances, shared warp control, and the tile's scratchpad. The scratchpad
is described as an RTL array; this profile provides no SRAM macro.
The host and instruction ports become top-level I/O.

The [SDC](../constraint.sdc) sets a 2,000 ps target clock (500 MHz) and
200 ps input and output delays. The profile requests a square core at
45% initial utilization, a core margin of 4 µm, and placement density
of 0.55. These are flow inputs. Measure the achieved area and timing
from the generated reports. The [logical floorplan](../images/warp4_tile.svg)
does not constrain individual lane locations.

## Generate the layout

From the repository root in WSL, with the
[shared toolchain](../../../tools/README.md) configured:

```bash
bash tools/run_synth.sh --design warp4 synth
bash tools/run_synth.sh --design warp4
```

The second command continues through GDS export; it can also be run
directly. The full console log defaults to `/root/ORFS-may/warp4_flow.log`.
Look for the first failing tool or stage there if Make exits with an
error. The default working tree is `/root/ORFS-may/flow`; set
`ORFS_ROOT` if your installation is elsewhere.

| Stage | Outputs under the flow directory | What to check |
| --- | --- | --- |
| Synthesis | `results/asap7/warp4/base/1_2_yosys.v`, `reports/asap7/warp4/base/synth_stat.txt` | Find `gpu_warp_tile`, mapped cell count, and cell area. Flattening can remove module boundaries. |
| Floorplan | `results/asap7/warp4/base/2_floorplan.odb`, `reports/asap7/warp4/base/2_floorplan_final.rpt` | Inspect die/core sizing and the initial timing. |
| Placement and clock tree | `3_place.odb`, `4_cts.odb` in the results directory | Placement locates standard cells; CTS adds buffers and routes the clock tree in later stages. |
| Routing and finish | `5_route_drc.rpt` and `6_finish.rpt` in reports; `6_final.def`, `6_final.spef`, and `6_final.gds` in results | Review router violations, extracted timing, and the final layout. |

## Read the finished run

In `6_finish.rpt`, start with `wns max`, `tns max`, and the setup and
hold violation counts. Negative setup slack indicates a path that misses
the clock constraint. Compare timing at the same flow stage and
constraint set; the target frequency is not a measured Fmax. The
[annotated VerCore reports](../../vercore/pnr/REPORTS.md) explain the same
report sections with printed examples.

After the full run produces DEF and GDS, generate a routing view and run
the independent ASAP7 KLayout check:

```bash
results="${ORFS_ROOT:-/root/ORFS-may}/flow/results/asap7/warp4/base"
python3 tools/visualization/def_layer_images.py "$results/6_final.def" build/warp4-layers --title Warp4
bash tools/verification/run_gds_drc.sh "$results/6_final.gds" build/warp4-drc
```

The routing tool (which needs Matplotlib) writes per-metal PNGs and
`build/warp4-layers/metal_all.png`. Its colors identify metal layers,
while the dotted markers locate vias; neither identifies warp lanes.
The DRC runner writes `6_drc.lyrdb` and `6_drc_count.rpt` to
`build/warp4-drc/`. The marker count is a separate result from OpenROAD's
detailed-route check. The [archived run notes](runs/initial/README.md)
explain the measured timing and detailed-route results.
