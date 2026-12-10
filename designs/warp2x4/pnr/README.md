# Warp2x4 physical design

This page maps the two-warp tile from RTL to an ASAP7 layout and
explains the archived [initial run](runs/initial/README.md): what the
flow was configured to do, what each archived report shows, and the
timing verdict. The [runs index](runs/README.md) lists the archived
artifacts.

## Flow configuration

[`config.mk`](../config.mk) is the entry point for
`bash tools/run_synth.sh --design warp2x4`. Its actual values:

| Setting | Value | What it selects |
| --- | --- | --- |
| `DESIGN_NAME` | `dual_warp_tile` | The synthesis and simulation hardware top, from [`rtl.f`](../rtl.f): VerCore's `regfile` and `rv32_alu`, Warp4's `warp_decode` and `warp_core`, and this tile's `dual_warp_tile.v`. |
| `DESIGN_NICKNAME` | `warp2x4` | The output directory name under the flow tree. |
| `PLATFORM` | `asap7` | The 7 nm predictive PDK: library, tracking, and routing rules. |
| `VERILOG_INCLUDE_DIRS` | `designs/warp4/rtl`, `designs/vercore/rtl` | Header search paths for the reused sources. |
| `SDC_FILE` | [`constraint.sdc`](../constraint.sdc) | A 2,000 ps `core_clock` period and 200 ps input/output delays. |
| `CORE_UTILIZATION` | 45 | Target cell-area fraction for the core. |
| `CORE_ASPECT_RATIO` | 1 | A square core. |
| `CORE_MARGIN` | 4 | µm between core and die edge. |
| `PLACE_DENSITY` | 0.55 | Placement density target. |

The scratchpad is an RTL flop array, like [Warp4](../../warp4/pnr/README.md);
this profile provides no SRAM macro, and the host and instruction ports
become top-level I/O. The [logical floorplan](../images/warp2x4_tile.svg)
does not constrain where the placer puts the two warps.

## Generate the layout

From the repository root in WSL, with the
[shared toolchain](../../../tools/README.md) configured:

```bash
bash tools/run_synth.sh --design warp2x4 synth   # stop after synthesis
bash tools/run_synth.sh --design warp2x4         # continue through GDS
```

The full console log defaults to `/root/ORFS-may/warp2x4_flow.log`; the
working tree is `/root/ORFS-may/flow`. Set `ORFS_ROOT` if your
installation is elsewhere. The stage outputs and checks:

| Stage | Outputs under the flow directory | What to check |
| --- | --- | --- |
| Synthesis | `results/asap7/warp2x4/base/1_2_yosys.v`, `reports/asap7/warp2x4/base/synth_stat.txt` | `dual_warp_tile` cell count and area; flattening removes module boundaries. |
| Floorplan | `2_floorplan.odb`, `2_floorplan_final.rpt` | Die/core sizing (45% target, aspect 1, margin 4) and pre-route timing under wire-load models. |
| Place and CTS | `3_place.odb`, `4_cts.odb` | Placement violations, hold repair, clock-tree sinks. |
| Route and finish | `5_route_drc.rpt`, `6_finish.rpt`, `6_final.def`, `6_final.spef`, `6_final.gds` | Router violations, extracted timing, power/IR, final geometry. |

## What the archive holds, and what it does not

[`runs/initial/`](runs/initial/README.md) is a **text-only archive**:
the synthesis statistics and check, the floorplan report, the (empty)
routing-DRC report, the finish report, the machine-readable finish
metrics, and the full flow transcript. The original run also produced
`1_2_yosys.v`, `6_final.def`, `6_final.spef`, `6_final.gds`, `6_final.v`,
and the finish-stage placement/routing renders; **those binaries were not
preserved**. This is a record-keeping gap, not a tooling limit:
`git-lfs` is installed in this repository and carries the committed GDS
files of the other designs, and [`.gitattributes`](../../../.gitattributes)
routes `*.gds`, `*.def`, `*.spef`, and `*.vcd` through LFS. The binaries
of this run were simply never committed. Regenerate them with
`bash tools/run_synth.sh --design warp2x4` and compare against the
archived text reports; until then the reports below are the measured
evidence.

## Per-stage area, utilization, and slack

The flow transcript's `Report metrics` blocks and the archived reports
record the progression (area excludes filler, tap, and endcap cells):

| Stage | Cell area (µm²) | Utilization | Timing reading at that stage |
| --- | --- | --- | --- |
| Synthesis netlist (floorplan input) | 9,054.53 (62,789 instances) | 45.1% effective | `RSZ-0098` repair reports no setup violations. |
| Floorplan final | 9,415 (ties inserted) | 47% | Worst slack **+933.10 ps**; min period 1,066.90 ps (937.29 MHz), a wire-load-model estimate. |
| Tap/endcap insertion | 9,484 (1,050 endcaps, 1,317 taps) | 47% | Not re-timed. |
| Global place | 9,240 | 46% | Timing-driven placement; worst slack 335.77 ps (`GPL-0106`). |
| Hold repair after place | +169 hold buffers | ~47.6% after legalization | 71 hold-violation endpoints, worst **−36.89 ps**, repaired to **+0.02 ps** (`RSZ` iteration table). |
| CTS final | 9,559 | 48% | 9,257 clock sinks, 460 clusters, 271.28 µm average sink wire length. |
| Global route | 9,560 | 48% | Estimated min period 1,725.226 ps, slack 183.973 ps (`FLW-0008/0009`). |
| Finish (extracted SPEF) | 9,559.65 (`6_report.json`) | 47.6% | Worst slack **+160.19 ps**; min period 1,839.81 ps; **543.54 MHz**; 0 violations. |

The design never accumulated a setup violation at any stage. The only
negative slack in the run was the post-place **hold** miss above, which
the flow's own hold repair closed with 169 buffers; the finish report
confirms 0 hold violations and a +37.24 ps hold worst slack. The
floorplan-stage numbers are estimates from wire-load models; only the
finish row uses extracted parasitics and is the real timing verdict.

## Tour of the archived reports

| Artifact | What it shows |
| --- | --- |
| [`synth_stat.txt`](runs/initial/synth_stat.txt) | Yosys cell statistics for `dual_warp_tile`: 62,789 cells, chip area **9,054.53 µm²**, sequential elements 3,494.21 µm² (38.59%), 8,233 async-reset flops (`DFFASRHQNx1`) and 1,024 plain flops (`DFFHQx4`, the scratchpad). |
| [`synth_check.txt`](runs/initial/synth_check.txt) | The post-synthesis `CHECK` pass: "Found and reported 0 problems." |
| [`2_floorplan_final.rpt`](runs/initial/2_floorplan_final.rpt) | Pre-route STA and power under wire-load models: 0 violations, worst slack +933.10 ps, min period 1,066.90 ps, and a 47.9 mW vectorless power estimate before the clock tree exists. |
| [`5_route_drc.rpt`](runs/initial/5_route_drc.rpt) | Empty: the detailed router converged to zero violations. See the [DRT countdown](runs/initial/README.md#how-the-routing-drc-reached-zero) in the run notes. |
| [`warp2x4_flow.log`](runs/initial/warp2x4_flow.log) | The full transcript: `Report metrics` blocks (the table above), the CTS sink counts, the antenna and PDN gates, the IR reports, and the finish stage. |
| [`6_finish.rpt`](runs/initial/6_finish.rpt) | The extracted STA, DRV checks, clock skew, and vectorless power at finish; the worst-path printout used below. |
| [`6_report.json`](runs/initial/6_report.json) | Machine-readable finish metrics: stdcell area 9,559.65 µm², utilization 0.4758, Fmax 5.43536e8 Hz, power 0.0679336 W, die area 22,454.7 µm², 0 flow errors. |

## Timing diagnosis

Read the verdict before the path, per the repository standard. From
[`6_finish.rpt`](runs/initial/6_finish.rpt):

| Quantity | Value |
| --- | --- |
| `wns max` / `tns max` | 0.00 / 0.00 (no violating endpoint to report) |
| Worst slack (`report_worst_slack`) | **+160.19 ps, slack (MET)** |
| Setup violation count | **0** |
| Hold violation count | **0** |
| `report_clock_min_period` | `core_clock period_min = 1839.81 fmax = 543.54` |
| Max slew violations | **0** (tightest slew check finished 14.19 ps inside the 320 ps limit) |
| Max cap / fanout violations | 0 / 0 (max fanout has no limit set in this flow) |
| Setup / hold clock skew | 23.52 ps / 26.38 ps |

Classification: there is **no violation to classify**. With zero setup
and zero hold endpoints, neither a localized nor a widespread problem
exists; the finish worst path still meets the 2,000 ps target with
+160.19 ps to spare. The worst path in the report's `max` group for
`core_clock` runs from `warps[1].u_warp.instr_q[23]` (warp 1's
instruction register, bit 23) to the `host_rdata_o[19]` output port:
data arrival **1,639.81 ps** against a required **1,800.00 ps**
(2,000 ps clock minus the 200 ps output delay), slack +160.19 ps. It is
a host-readback path through the warp-1 instruction decode, exactly the
structure that needed the banked readback fix in
[BankedWarp](../../bankedwarp/README.md); here it closes with margin.

The verdict matches the [status ledger](../../STATUS.md): **0 setup/hold
violations @ 2,000 ps, 543.54 MHz estimate, 0 slew violations**. Keep
timing and DRC separate: the empty `5_route_drc.rpt` is a geometry
result (router 0), and the flat KLayout DRC was not run on this design;
neither proves nor disproves timing.

## Power and IR

The finish report's vectorless estimate totals **67.9 mW**
(`6.79e-02` W): combinational 53.8 mW (79.2%), sequential 7.13 mW
(10.5%), clock 7.02 mW (10.3%); leakage is 6.5 µW. The split is 44.6%
internal / 55.4% switching. The flow log's static IR reports at the
0.77 V nominal supply:

| Rail | Worst-case IR drop | Percentage |
| --- | --- | --- |
| VDD | 9.43e-03 V | 1.22% |
| VSS | 1.06e-02 V | 1.38% |

The worst static IR across rails is therefore **1.4%** (rounded from
1.38%), the figure the status ledger records. Both numbers are
estimates under modeled switching activity, not measurements; see the
ledger's [column glossary](../../STATUS.md#what-the-columns-mean-and-what-they-do-not-prove).

## Hard gates

The flow log ends with every correctness gate satisfied:

```
[INFO ANT-0002] Found 0 net violations.
[INFO ANT-0001] Found 0 pin violations.
[INFO DRT-0199]   Number of violations = 0.
[INFO PSM-0040] All shapes on net VDD are connected.
[INFO PSM-0040] All shapes on net VSS are connected.
[INFO] No orphan cells in the final layout
```

For how to read the finish report line by line, the
[annotated VerCore reports](../../vercore/pnr/REPORTS.md) explain the
same sections with printed examples.