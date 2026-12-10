# TPU physical design

The [initial run archive](runs/initial/README.md) contains the routed
layout and measured timing.

[`config.mk`](../config.mk) selects `tpu_tile` as the ASAP7 top. Its
multiply-accumulate cells and input delay registers map to standard
cells. [`constraint.sdc`](../constraint.sdc) sets a 2,000 ps clock
target and 200 ps input/output delays.

## Flow configuration

The values `run_synth.sh --design tpu` hands to ORFS, all from
[`config.mk`](../config.mk) and [`constraint.sdc`](../constraint.sdc):

| Setting | Value | Effect |
| --- | --- | --- |
| `DESIGN_NAME` / `DESIGN_NICKNAME` | `tpu_tile` / `tpu` | hardware top module and output folder name |
| `PLATFORM` | `asap7` | the 7 nm predictive PDK used for every stage |
| `CORE_UTILIZATION` | 45 | the core is sized so cells fill 45% of it |
| `CORE_ASPECT_RATIO` / `CORE_MARGIN` | 1 / 4 | a square core with a 4 µm margin to the die |
| `PLACE_DENSITY` | 0.55 | the placer's target density inside the core |
| clock | 2,000 ps on `clk` | the 500 MHz target; the routed estimate is 933.59 MHz |
| I/O delays | 200 ps in and out | budgets for whatever neighbors the tile |

## Timing diagnosis of the initial run

Read the verdict before the path. From
[`6_finish.rpt`](runs/initial/6_finish.rpt): `wns max 0.00`,
`tns max 0.00`, `setup violation count 0`, `hold violation count 0`,
and `report_clock_min_period` giving `core_clock period_min = 1071.13
fmax = 933.59`. Classification: there is nothing to classify as a
violation — the run is clean, not localized-bad or widespread-bad.

The worst setup path (`report_checks -path_delay max`) launches at the
`reset` input port and captures at
`rows[0].columns[0].u_mac.sum_o[29]`: data arrival 1,139.48 ps against
required 2,068.35 ps, slack **+928.87 ps** (MET). The path is the
reset/clear logic feeding the MAC operand and sum registers, and its
delay is dominated by the ripple-carry chain of full- and half-adder
cells (`FAx1`, `HAxp5`, `OR2x2`…`OR4x1`) that synthesis mapped the
32-bit accumulator onto. The worst hold path is a self-loop inside
`rows[2].columns[1].u_mac.sum_o[31]` at +50.96 ps, and the electrical
checks report `max slew violation count 0`, `max fanout violation
count 0`, `max cap violation count 0` against limits of 320 ps slew,
with `max_slew_check_slack 97.39` of margin left under that limit. The
`report_checks -unconstrained` block repeats the same constrained
reset path; the applied SDC
([`6_final.sdc`](runs/initial/6_final.sdc)) constrains every input
port, including `reset`, and every output port at 200 ps, so the
nonempty block is not evidence of a missing constraint (the
[VerCore report guide](../../vercore/pnr/REPORTS.md) explains how to
read this block on any design).

Verdict: the design meets its 2,000 ps target with large margin; the
implied fastest clock is a 1,071.13 ps period (933.59 MHz), about 1.9×
the target frequency. To re-read the verdict yourself:

```bash
grep -E '^(wns max|tns max|core_clock period_min|setup violation count|hold violation count)' \
  designs/tpu/pnr/runs/initial/6_finish.rpt
```

Keep timing separate from DRC: the empty
[`5_route_drc.rpt`](runs/initial/5_route_drc.rpt) answers only the
geometry question (zero detailed-router violations), and a clean DRC
is never proof that timing is met.

## Area, utilization, and slack as the flow progressed

The per-stage `Report metrics` blocks in
[`tpu_flow.log`](runs/initial/tpu_flow.log) record area and
utilization; the archived timing reports bracket the run. The book's
"early floorplan slack +1,023.81 ps" is in
[`2_floorplan_final.rpt`](runs/initial/2_floorplan_final.rpt) — the
floorplan-stage timing report under ideal clocks — not in the flow log
itself.

| Stage | Design area (µm²) | Utilization | Timing evidence |
| --- | --- | --- | --- |
| floorplan final | 1,411 | 45% | worst slack +1,023.81 ps; period_min 976.19 (ideal clocks) |
| + tapcell and PDN | 1,430 | 46% | 414 endcaps, 209 taps, and the power grid added; netlist unchanged |
| global place | 1,399 | 45% | the timing-driven placer reports worst slack 860.59 ps, then 858.73 ps (`GPL-0106`, logged in seconds as `8.6059104e-10` / `8.5873436e-10`) |
| resizer, detailed place | 1,399 | 45% | `repair_timing` finds no setup or hold violations to fix |
| cts final | 1,429 | 46% | clock tree built: 814 sinks, 47 clusters, 52 buffers |
| global route | 1,429 | 46% | the flow log reports `Clock core_clock slack 911.776` |
| finish | 1,429 | 46% | worst slack +928.87 ps; period_min 1,071.13; 0 violations |

The area tracks the 1,411 µm² of synthesized logic through floorplan,
rises to 1,430 µm² when tapcell and PDN insertion add their cells
(mostly the 18.17 µm² of taps), dips to 1,399 µm² after the
placement-stage optimizations (the archived log does not isolate which
pass removes the logic, so read the dip as observed, not as a
mechanism), and returns to 1,429 µm² at CTS when the clock tree adds
its 52 buffers, holding through route and finish.
Slack moves from the ideal-clock floorplan estimate (+1,023.81 ps)
down to the placement engine's wire-load estimate (858.73 ps), then
back up to the routed verdict (+928.87 ps) as extracted parasitics
and the balanced clock replace the optimistic models.

## Tour of the archived reports

| Artifact | What it answers |
| --- | --- |
| [`1_2_yosys.v`](runs/initial/1_2_yosys.v) | the mapped gate-level netlist the flow consumes |
| [`synth_stat.txt`](runs/initial/synth_stat.txt) | cell counts and the 1,411.46 µm² synthesized area |
| [`2_floorplan_final.rpt`](runs/initial/2_floorplan_final.rpt) | early timing under ideal clocks, before placement |
| [`tpu_flow.log`](runs/initial/tpu_flow.log) | the full transcript: per-stage areas, the CTS sink count, and the IR reports |
| [`5_route_drc.rpt`](runs/initial/5_route_drc.rpt) | empty: the detailed router found zero violations |
| [`6_finish.rpt`](runs/initial/6_finish.rpt) | the extracted timing verdict, clock skew (12.15 ps setup), and power breakdown |
| [`6_report.json`](runs/initial/6_report.json) | machine-readable area, power, IR, and violation counts |
| [`6_final.def`](runs/initial/6_final.def), [`6_final.gds`](runs/initial/6_final.gds) | placed-and-routed geometry on the 64.005 µm square die |
| [`6_final.v`](runs/initial/6_final.v), [`6_final.sdc`](runs/initial/6_final.sdc), [`6_final.spef`](runs/initial/6_final.spef) | finished netlist, applied constraints, extracted parasitics |

## Layout images

- The [measured post-route floorplan](../images/README.md#physical-floorplan)
  colors the named MAC rows, skew registers, controller, and clock
  tree with measured areas; the figure guide gives the regeneration
  commands.
- The [uncolored pre-route placement](../images/physical_placement.png)
  shows the earlier `3_place.odb` stage.
- The flow log also lists OpenROAD's own webp renders
  (`final_placement.webp.png` and friends); those images were not
  archived with the run, so the two PNGs above are the visual record.

## Rerunning the flow

From the repository root in WSL with the
[shared toolchain](../../../tools/README.md):

```bash
bash tools/run_synth.sh --design tpu synth
bash tools/run_synth.sh --design tpu
```

The synthesis run writes `1_2_yosys.v` under
`/root/ORFS-may/flow/results/asap7/tpu/base/` by default. The full
flow continues to `6_final.def` and `6_final.gds`. Inspect the
corresponding `reports/asap7/tpu/base/6_finish.rpt` for achieved
timing and `5_route_drc.rpt` for detailed-routing violations. The
500 MHz frequency is the profile's target.

This flow maps the RTL array, not the software that runs the
Transformer or holds its weights. The
[logical array diagram](../images/README.md) explains the topology;
it does not reserve physical regions for individual cells.
