# Counter physical design

The [profile](../config.mk) maps `demo_counter` to ASAP7 with a
20 × 20 µm die, a 16 × 16 µm core, and a 1,000 ps clock target. The
[run archive](runs/README.md) contains the finished layout and
reports. From the repository root in WSL with the
[shared tools](../../../tools/README.md) installed:

```bash
bash tools/run_synth.sh --design counter
```

Expect a final GDS and an extracted timing report under the default
`/root/ORFS-may/flow/{results,reports}/asap7/counter/base/` directories.
See the [smoke-run notes](runs/smoke/README.md) for exact artifact paths,
recorded results, and how to repeat the separate KLayout check.

## Flow configuration: what the profile actually says

`run_synth.sh --design counter` hands [`config.mk`](../config.mk) to
OpenROAD Flow Scripts (ORFS) as `DESIGN_CONFIG`. Every value below is
copied from that file; the clock and I/O budgets come from
[`constraint.sdc`](../constraint.sdc):

| Setting | Value | Effect |
| --- | --- | --- |
| `DESIGN_NAME` | `demo_counter` | The hardware top module that synthesis and ORFS build. |
| `DESIGN_NICKNAME` | `counter` | The output directory name under `results/asap7/` and `reports/asap7/`. |
| `PLATFORM` | `asap7` | The predictive 7 nm PDK: cell libraries, rule decks, and flow tech files. |
| `VERILOG_FILES` | the lines of [`rtl.f`](../rtl.f), prefixed with the repository root | The single synthesizable source, `rtl/demo_counter.v`. The testbench is not in this list, so ORFS never sees it. |
| `SDC_FILE` | [`constraint.sdc`](../constraint.sdc) | The timing constraints analyzed by every stage and by the finish report. |
| `DIE_AREA` | `0 0 20 20` | A 20 × 20 µm die. |
| `CORE_AREA` | `2 2 18 18` | A 16 × 16 µm core inside it, leaving a 2 µm margin for pins and the power grid. |
| `PLACE_DENSITY` | `0.30` | Cells may occupy 30% of the core: headroom for the ASAP7 power straps and for routing. |

The SDC is three lines: `create_clock -name core_clock -period 1000` on
`clk`, a 100 ps `set_input_delay` on `reset` and `enable`, and a 100 ps
`set_output_delay` on every output. The 1,000 ps period is a deliberate
**smoke target** for the teaching flow, not a claimed operating
frequency; [why a 1,000 ps target](../results/README.md#why-a-1000-ps-smoke-target)
collects the sources that say so.

A full run writes its transcript to `$ORFS_ROOT/counter_flow.log` and
its reports to `$ORFS_ROOT/flow/reports/asap7/counter/base/`. The
archived smoke run below predates that transcript archive, so its
evidence is the report files themselves (see
[What the smoke run proves](#what-the-smoke-run-proves-and-what-it-does-not)).

## What the smoke run proves, and what it does not

Proven by the archived files in [`runs/smoke/`](runs/smoke/README.md):

- the whole chain RTL → synthesis → floorplan → place → CTS → route →
  finish completed and exported a GDS;
- synthesis mapped the design to 46 ASAP7 cells and 6.62 µm² of cells,
  eight of them the state flops ([`synth_stat.txt`](runs/smoke/synth_stat.txt));
- the detailed router recorded zero DRC violations
  ([`5_route_drc.rpt`](runs/smoke/5_route_drc.rpt) is empty, which is
  the result, not a missing file);
- extracted static timing met the 1,000 ps target with zero setup and
  zero hold violations ([`6_finish.rpt`](runs/smoke/6_finish.rpt),
  diagnosed [below](#timing-diagnosis));
- a separate flat KLayout check on the streamed GDS flagged 553 markers
  ([`6_drc_count.rpt`](runs/smoke/6_drc_count.rpt)), ranked by rule in
  [DRC_LAB.md](DRC_LAB.md).

Not proven by this run:

- **LVS**: not run for this profile, or for any profile in the repository
  ([STATUS.md](../../STATUS.md) records it as "not run").
- **Sign-off**: the flat deck is an educational ASAP7 deck, and the 553
  markers are geometry flags, not timing; read them with
  [DRC_LAB.md](DRC_LAB.md), never as a timing verdict.
- **IR drop**: not archived for this run; STATUS.md records it as
  "IR not archived".
- **Per-stage wall times and transcript-only checks**: this run predates
  the flow-log archive, so there is no `counter_flow.log` beside the
  reports. Checks that live only in a transcript (power-grid connectivity
  messages, orphan-cell export messages, per-stage `Report metrics`
  blocks) are unavailable here, and no document in this design claims
  them.

## Reading the archived reports

| File | What it is | What to check in it |
| --- | --- | --- |
| [`1_2_yosys.v`](runs/smoke/1_2_yosys.v) | The flat ASAP7 netlist straight out of the `synth` stage (Yosys 0.71+ header; `src` attributes point back to `rtl/demo_counter.v`). | Top module is `demo_counter`; eight `DFFHQx4_ASAP7_75t_R` instances named `count[0]` … `count[7]`, wired `.CLK/.D/.Q` only. Reset and hold live in the gates in front of `D`, which is why the flops need no reset pin. |
| [`synth_stat.txt`](runs/smoke/synth_stat.txt) | The synthesis statistics block: per-cell-type counts and areas. | 46 cells; `Chip area for module '\demo_counter': 6.619320` µm²; eight `DFFHQx4_ASAP7_75t_R` at 2.916 µm² each, i.e. 44.05% of the area is sequential; 4 ports / 11 port bits. |
| [`2_floorplan_final.rpt`](runs/smoke/2_floorplan_final.rpt) | The first timing report, right after floorplan, under ideal clocks and wire-load estimates. | Worst slack +812.56 ps and minimum period 187.44 ps: optimistic bookends that catch a hopeless design early. Its `report_power` clock group is 0 W because no clock tree exists yet. Compare with the finish report after routing and extraction. |
| [`5_route_drc.rpt`](runs/smoke/5_route_drc.rpt) | The detailed router's own DRC report. | Empty (0 bytes) because the router recorded zero violations of the rules it enforces while routing. A non-empty file would list them. |
| [`6_finish.rpt`](runs/smoke/6_finish.rpt) | The verdict: extracted STA against the SDC, electrical checks, violation counts, and vectorless power. | Read it through [Timing diagnosis](#timing-diagnosis) below. |
| [`6_drc_count.rpt`](runs/smoke/6_drc_count.rpt), [`6_drc.lyrdb`](runs/smoke/6_drc.lyrdb) | The flat KLayout marker count (`553`) and its machine-readable marker database. | Rank the markers by rule with the summarizer command in [DRC_LAB.md](DRC_LAB.md); load the GDS in KLayout with the database open to locate them. |
| [`6_final.v`](runs/smoke/6_final.v) | The post-route netlist: the same eight flops, now clocked by clock-tree leaves (`clknet_1_0__leaf_clk`, `clknet_1_1__leaf_clk`). | Diff against `1_2_yosys.v` to see what placement, CTS, and routing changed. |
| [`6_final.sdc`](runs/smoke/6_final.sdc) | The constraints as the flow rewrote them (`write_sdc`), with a propagated clock and per-bit output delays. | Confirms the 1,000 ps period and 100 ps I/O budgets survived to the finish stage. |
| [`6_final.spef`](runs/smoke/6_final.spef) | The extracted wire resistance and capacitance. | Its presence is why `6_finish.rpt` is an *extracted* verdict, not a placement estimate. |
| [`6_final.def`](runs/smoke/6_final.def), [`6_final.gds`](runs/smoke/6_final.gds) | The placed-and-routed geometry and the streamed mask geometry. | The DEF opens in KLayout and feeds the per-layer images; the GDS is what the flat KLayout check ran on. |
| [`final_placement.webp.png`](runs/smoke/final_placement.webp.png) | OpenROAD's finish-stage render of the placed cells. | A raw view. The annotated, grouped version with measured areas is [images/physical_floorplan.png](../images/physical_floorplan.png); see the [figure guide](../images/README.md). |

## Timing diagnosis

The first step of any timing review is to read the verdict before the
path. From [`6_finish.rpt`](runs/smoke/6_finish.rpt):

```bash
grep -E '^(tns max|wns max|worst slack|core_clock period_min|setup violation count|hold violation count|max (slew|fanout|cap) violation count)' \
  designs/counter/pnr/runs/smoke/6_finish.rpt
```

which prints:

```text
tns max 0.00
wns max 0.00
worst slack max 798.59
core_clock period_min = 201.41 fmax = 4964.95
max slew violation count 0
max fanout violation count 0
max cap violation count 0
setup violation count 0
hold violation count 0
```

| Reading | Value | How to read it |
| --- | --- | --- |
| `wns max` / `tns max` | 0.00 / 0.00 | Worst negative slack and its sum over violating endpoints. Both zero: no endpoint misses its deadline. When timing is met, `report_wns` prints 0.00; the real worst margin is the next row. |
| `worst slack max` | +798.59 ps | The true worst margin, on the worst printed path (below). |
| setup / hold violations | 0 / 0 | Nothing missed either check, so there is nothing to classify as localized or widespread, and no setup-versus-hold trade to make. |
| `core_clock period_min` / `fmax` | 201.41 ps / 4,964.95 MHz | The shortest period the routed layout meets: about five times faster than the 1,000 ps target (1,000 / 201.41 ≈ 4.97). [STATUS.md](../../STATUS.md) rounds the frequency to 4,965 MHz. |
| slew / fanout / cap violations | 0 / 0 / 0 | Signal-quality flags, separate from setup/hold. The worst slew slack is 273.97 ps against a 320 ps limit and the worst cap slack 19.83 against 23.04; the fanout slack near 1e30 is a placeholder for "no effective finite limit", not an enormous margin. |
| setup clock skew | 1.16 ps | The clock tree delivers the edge to nearly every flop at the same instant (34.58 ps source latency at `count[0]` versus −33.13 ps target latency at `count[3]`, −0.29 ps CRPR). |

**Follow the worst paths.** The report prints one path per group:

- Worst **setup** path (`report_checks -path_delay max`): launch
  `count[4]$_SDFFE_PP0P_` (state bit 4 of `demo_counter`), capture the
  `count[4]` **output port** — this design's worst path ends at its own
  output, not at another register. Data arrives at 101.41 ps and is
  required at 900.00 ps (the 1,000 ps period minus the 100 ps output
  delay), so slack is `900.00 − 101.41 = 798.59 ps (MET)`. The delay is
  dominated by the flop's clock-to-Q (52.59 ps) and one output buffer
  (`BUFx2`, 14.15 ps) plus wires; there is no long internal path because
  the whole design is one module.
- Worst **register-to-register** setup path: `count[0]` → `count[6]`,
  arrival 164.78 ps against required 1,033.10 ps, slack +868.32 ps. The
  gates on it are the incrementer carry chain and the next-state mux
  (`HAxp5`, `INVx1`, `AND5x1`, `OAI21x1`): the same logic the [worked
  example](../example/README.md) traces edge by edge.
- Worst **hold** path (`report_checks -path_delay min`): `count[6]` →
  `count[6]`, arrival 96.00 ps against required 42.16 ps. Hold checks
  invert the subtraction (slack = arrival − required):
  `96.00 − 42.16 ≈ 53.83 ps (MET)`. Arrival already includes
  launch-clock travel, so never compare it to the 1,000 ps period
  directly.

**Check constraints before blaming hardware.**
[`constraint.sdc`](../constraint.sdc) matches the design's intent: one
clock, flat logic, no false or multicycle paths to miss, and I/O budgets
that match the 100 ps the report applies. The finish report computes its
required times from that SDC (900.00 = 1000.00 − 100.00 on the output
path), so the endpoints are constrained. The report's
`report_checks -unconstrained` block repeats that same constrained
output path; as the [VerCore report guide](../../vercore/pnr/REPORTS.md#check-that-the-numbers-cover-the-right-paths)
explains, a nonempty block alone does not mean constraints are missing.

**Verdict.** Timing is met at the 1,000 ps smoke target: 0 setup and 0
hold violations, worst margin +798.59 ps, estimated minimum period
201.41 ps. There is nothing to fix. The only residual this run flags is
the 553-marker flat DRC count, which is geometry rather than timing and
is documented and triaged in [DRC_LAB.md](DRC_LAB.md). If a future re-run
misses the target, start again from the five summary lines above, follow
the worst path as above, and fix in cost order: back end first (sizing,
useful skew, density), then constraints, then RTL.

**Re-read it yourself.** The grep above plus opening
[`6_finish.rpt`](runs/smoke/6_finish.rpt) at its section banners
(`finish report_wns`, `finish report_checks -path_delay max`,
`finish setup_violation_count`, …) reproduces every number in this
section. The same banners exist in every ORFS finish report, so the
procedure transfers to the other designs.

## Labs and further reading

- [Gate-level equivalence lab](../example/gate-level.md): prove synthesis
  preserved the logic before trusting any layout built from it.
- [DRC triage lab](DRC_LAB.md): rank the 553 flat-deck markers by rule
  and classify the top one instead of treating the count as pass/fail.
- [Annotated finish-report walkthrough for VerCore](../../vercore/pnr/REPORTS.md):
  the same reading order applied to a design that *misses* its target,
  as a contrast.
- [Figure guide](../images/README.md): what the placement images show
  and how to regenerate them.
