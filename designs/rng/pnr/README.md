# RNG physical design

The [initial run archive](runs/initial/README.md) contains the finished
layout and measured timing. This page explains what the flow does, where
each artifact lives, and how to read the archived reports without
re-running anything.

[`config.mk`](../config.mk) selects `xorshift32_rng` as the synthesis
top on ASAP7. The profile sets a 40 × 40 µm die and a 36 × 36 µm core
area. [`constraint.sdc`](../constraint.sdc) asks for a 2,000 ps clock
period and 200 ps input/output delays.

From the repository root in WSL with the
[shared toolchain](../../../tools/README.md):

```bash
bash tools/run_synth.sh --design rng synth
bash tools/run_synth.sh --design rng
```

The first command maps RTL into a standard-cell netlist. The second
continues through floorplanning, placement, clock-tree synthesis,
routing, and GDS export. Under `${ORFS_ROOT:-/root/ORFS-may}/flow`, a
fresh run writes:

| Path | What to inspect |
| --- | --- |
| `results/asap7/rng/base/1_2_yosys.v` | The mapped hardware for `xorshift32_rng`. |
| `results/asap7/rng/base/6_final.def` and `6_final.gds` | The routed geometry and final GDS. |
| `reports/asap7/rng/base/6_finish.rpt` | The achieved timing. Compare setup and hold violation counts against the constraint. |
| `reports/asap7/rng/base/5_route_drc.rpt` | Results from OpenROAD's detailed-router rule check. |

## The archived run, stage by stage

The full OpenROAD transcript is
[`runs/initial/rng_flow.log`](runs/initial/rng_flow.log). Its per-stage
`Report metrics` blocks record the design area and utilization after
each stage:

| Stage | Report block in the log | Design area | Utilization |
| --- | --- | --- | --- |
| floorplan | `stage 2, floorplan final` | 41 µm² | 3% |
| place | `stage 3, global place` | 53 µm² | 4% |
| cts | `stage 4, cts final` | 54 µm² | 4% |
| route | `stage 5, global route` | 54 µm² | 4% |
| finish | `stage 6, finish` | 54 µm² | 4% |

Synthesis maps the logic to 40.68 µm²
([`synth_stat.txt`](runs/initial/synth_stat.txt)), the figure the
floorplan block rounds to 41 µm². As the flow places the design it
inserts buffering — the log records 35 input and 32 output `BUFx2`
buffers at the ports (`RSZ-0027`/`RSZ-0028`) — and the reported area
grows to 53 µm². The clock tree adds the last increment (8 clock
buffers, 1.14 µm² in [`6_report.json`](runs/initial/6_report.json)), and
the area settles at 54 µm² through route and finish. At finish the
routed standard-cell area is 54.14 µm²
(`finish__design__instance__area__stdcell`), the figure the
[results table](../README.md#results-at-a-glance) headlines. Utilization
stays near 4% because 32 flops and a few dozen gates barely fill the
36 × 36 µm core.

The clock tree itself is small: TritonCTS built an H-tree over the 32
state-register sinks with 5 clock buffers and a 28.16 µm average sink
wire length (the `CTS-*` blocks in the log), and the finish report puts
setup clock skew at 1.42 ps.

## Timing diagnosis

Read the verdict before the path. From
[`runs/initial/6_finish.rpt`](runs/initial/6_finish.rpt):

| Quantity | Value | Report line |
| --- | --- | --- |
| Worst negative slack (WNS) | 0.00 ps | `wns max 0.00` |
| Total negative slack (TNS) | 0.00 ps | `tns max 0.00` |
| Setup violation count | 0 | `setup violation count 0` |
| Hold violation count | 0 | `hold violation count 0` |
| Minimum clock period | 387.70 ps | `core_clock period_min = 387.70` |
| Estimated Fmax | 2,579.33 MHz | `fmax = 2579.33` |

**Classification.** There are no setup and no hold violations, so there
is nothing to sort into localized or widespread — the design simply meets
timing. The tightest setup path is the input-to-register path
`seed_load → random_word[0]`, which still finishes with **+1,612.30 ps**
of slack (`worst slack max 1612.30`); the tightest register-to-register
path, `random_word[6] → random_word[24]`, has **+1,828.72 ps**. Hold is
likewise clean: the worst hold check is the `random_word[19]` self-hold
path at **+58.16 ps** (`Path Type: min`, `slack (MET)`).

**Verdict.** The 2,000 ps (500 MHz) constraint is met with a wide
margin. The routed layout's estimated minimum period is 387.70 ps, so
the same logic could run at roughly 2,579 MHz on this layout — about
five times the target. No timing fix is needed.

**Constraints.** [`constraint.sdc`](../constraint.sdc) sets the 2,000 ps
clock and 200 ps I/O delays, and every reported path is judged against
them. The worst path clears its deadline by more than 1.6 ns, so no
constraint or path change is needed for timing.

**Timing is not DRC.** The 2,870 flat KLayout markers and the router's
geometry checks are manufacturability flags, not timing. A clean DRC
would not prove timing, and these markers do not indicate a timing
problem. The [run archive](runs/initial/README.md) explains why the
router count (0) and the KLayout count (2,870) describe different
checks.

**Re-read it yourself.** From the repository root in WSL:

```bash
grep -E '^(wns max|tns max|core_clock period_min|setup violation count|hold violation count)' \
  designs/rng/pnr/runs/initial/6_finish.rpt
```

Expected:

```text
tns max 0.00
wns max 0.00
core_clock period_min = 387.70 fmax = 2579.33
setup violation count 0
hold violation count 0
```

## A tour of the archived reports

The [initial run archive](runs/initial/README.md) keeps the text
artifacts of one complete run at source revision `77d73f6`. Open them in
this order to answer the usual questions:

| Question | Open | What to look for |
| --- | --- | --- |
| Did it simulate? | [`../results/simulation.log.txt`](../results/simulation.log.txt) | the 13 check lines and `rng: PASS` |
| What did synthesis map? | [`synth_stat.txt`](runs/initial/synth_stat.txt), [`1_2_yosys.v`](runs/initial/1_2_yosys.v) | 261 cells, 40.68 µm²; the flat netlist |
| How big is the routed core? | [`6_report.json`](runs/initial/6_report.json) | `finish__design__instance__area__stdcell` = 54.14 µm² |
| Does it meet timing? | [`6_finish.rpt`](runs/initial/6_finish.rpt) | the [timing diagnosis](#timing-diagnosis) numbers above |
| Is the geometry clean? | [`5_route_drc.rpt`](runs/initial/5_route_drc.rpt), [`6_drc_count.rpt`](runs/initial/6_drc_count.rpt) | router report empty (0); 2,870 KLayout markers |
| Power and rails? | [`6_finish.rpt`](runs/initial/6_finish.rpt), [`rng_flow.log`](runs/initial/rng_flow.log) | `report_power` total 0.125 mW; the `IR report` blocks |
| Where are the cells? | [`final_placement.webp.png`](runs/initial/final_placement.webp.png), [`6_final.def`](runs/initial/6_final.def) | the placement render and routed geometry |

The [timing-report guide](../../vercore/pnr/REPORTS.md) explains how to
read slack in general. The 500 MHz frequency implied by the 2,000 ps
period is the design target; the archived run exceeds it by a wide
margin.
