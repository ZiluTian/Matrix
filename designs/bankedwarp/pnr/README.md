# BankedWarp physical design

[`config.mk`](../config.mk) uses the shared ASAP7 flow with
`banked_warp_tile` as the synthesis top. The four banks are described
in synthesizable RTL; this profile does not supply SRAM macros.
[`constraint.sdc`](../constraint.sdc) sets a 2,000 ps clock target
and 200 ps input/output delays.

## Flow configuration

| Setting | Value | Where it is set |
| --- | --- | --- |
| Synthesis / hardware top | `banked_warp_tile` | `config.mk` (`DESIGN_NAME`) |
| Simulation top | `banked_warp_tb` | `sim.top` |
| RTL list | VerCore regfile and ALU, Warp4 decode and core, `coalesce_line`, `banked_warp_tile` | `rtl.f` |
| Platform | ASAP7, `default` corner | `config.mk`, flow logs |
| Floorplan | 45 % target utilization, aspect ratio 1, 4 µm core margin, place density 0.55 | `config.mk` |
| Timing target | `create_clock -name core_clock -period 2000`; 200 ps input and output delay | `constraint.sdc` |

The I/O budget matters when reading the reports: every output path's
data-required time is 2,000 − 200 = 1,800 ps, which is why the finish
report prints `-200.00 output external delay` and `1800.00 data required
time` under each output endpoint.

## Archived runs: v1 missed, v2 met the target

Two runs are archived under [`runs/`](runs/README.md):

- [`runs/v1/`](runs/v1/README.md) — the initial run. It completed the
  full flow but **missed the target**: 17 setup violations (WNS
  −66.26 ps, Fmax 483.97 MHz), all localized to the unregistered
  `host_rdata_o` readback, which was routed through the warp load-address
  mux. The core itself met timing; the README root-causes the miss and
  proves the violating leg was functionally idle.
- [`runs/v2/`](runs/v2/README.md) — the run for the current RTL. The
  host readback was given its own direct read of `words[host_row]`
  (function-preserving; testbench PASS before the re-run), and the
  result is **0 setup and 0 hold violations** with worst slack
  +223.23 ps and Fmax **562.82 MHz** against the 2,000 ps target.

The 2,000 ps clock target is therefore both a constraint and a
measured, archived result for this design: v2 meets it with
**223.23 ps** of worst-path margin (minimum period 1,776.77 ps).

## The archives are text-only

Each run folder holds eight text files: `2_floorplan_final.rpt`,
`5_route_drc.rpt`, `6_finish.rpt`, `6_report.json`,
`bankedwarp_flow.log`, `synth_check.txt`, `synth_stat.txt`, and the run
README. The runs also produced DEF, GDS, SPEF, and mapped netlists, but
those binaries were not preserved here — a record-keeping gap stated in
[`../../STATUS.md`](../../STATUS.md), not a tooling limit (`git-lfs` is
installed and carries the other designs' GDS files). Regenerate the
binaries with `bash tools/run_synth.sh --design bankedwarp` from the
repository root. Every number quoted in this guide comes from the text
files, never from the missing binaries.

## Stage-by-stage progression (both flow logs)

The `Report metrics stage N` blocks in each
`bankedwarp_flow.log` record the design area and utilization after every
stage, plus the CTS clock-tree sink count:

| Stage | v1 area / utilization | v2 area / utilization |
| --- | --- | --- |
| floorplan final | 9,863 µm² / 47 % | 10,069 µm² / 47 % |
| global place | 9,691 µm² / 46 % | 9,877 µm² / 46 % |
| resizer | 9,692 µm² / 46 % | 9,877 µm² / 46 % |
| detailed place | 9,692 µm² / 46 % | 9,877 µm² / 46 % |
| cts final | 10,011 µm² / 47 % | 10,210 µm² / 47 % |
| global route | 10,012 µm² / 47 % | 10,210 µm² / 47 % |
| finish | 10,012 µm² / 47 % | 10,210 µm² / 47 % |

Reading the progression: global placement compacts the design (area
drops below the floorplan number), CTS adds the clock tree and pushes
the area back up, and route/finish freeze it. Both runs carry **9,263
clock-tree sinks** — exactly the sequential-cell count — because every
flip-flop is a clock sink (v1: 469 sinks covered after clustering; v2:
470). The post-global-route STA preview already separates the runs:
v1 estimated a 1,859.03 ps minimum period with +43.13 ps slack, v2
1,638.44 ps with +275.33 ps. Congestion stayed trivial in both (total
routing overflow 0.0084 over two tiles in v1, 0.0000 in v2; top-0.5 %
congestion 0.85 and 0.84), which is why the v1 miss was logic depth,
not placement pressure.

## Report tour

| Artifact | What it answers |
| --- | --- |
| [`synth_stat.txt`](runs/v2/synth_stat.txt), [`synth_check.txt`](runs/v2/synth_check.txt) | What synthesis produced: v2 maps to 9,708.57 µm² of chip area, 36.01 % of it sequential (9,263 flip-flops: 8,239 `DFFASRHQNx1` plus 1,024 `DFFHQx4` = the 4 banks × 8 rows × 32 bits); the Yosys CHECK pass reports 0 problems. |
| [`bankedwarp_flow.log`](runs/v2/bankedwarp_flow.log) | The full transcript: per-stage metrics above, CTS sinks, congestion, the IR report, the `DRT-0199` routing-DRC countdown, the antenna/PDN/orphan gates, and the `IFP-0100 Die BBox` die-sizing lines (153.314 µm in v1, 154.882 µm in v2; `6_report.json` gives the finish-stage die areas 23,505.2 µm² and 23,988.4 µm²). |
| [`2_floorplan_final.rpt`](runs/v2/2_floorplan_final.rpt) | Timing before CTS and routing: worst slack +903.28 ps (v1) and +898.64 ps (v2), with `wns max 0.00` because nothing violates there yet. |
| [`5_route_drc.rpt`](runs/v2/5_route_drc.rpt) | Empty in both runs: the detailed router converged to zero routing-DRC violations. |
| [`6_finish.rpt`](runs/v2/6_finish.rpt) | The timing verdict: `tns`/`wns`/`worst slack`, `report_clock_min_period`, clock skew, per-path-group checks, the slew/cap/fanout violator list, and the violation counts. |
| [`6_report.json`](runs/v2/6_report.json) | The same verdict as machine-readable metrics: `finish__timing__setup__ws`, `finish__timing__drv__*`, power, area, utilization, and the power-grid voltages behind the IR figure. |

The [annotated VerCore reports](../../vercore/pnr/REPORTS.md) explain
each section of `6_finish.rpt` with printed examples; the v1 and v2 run
READMEs walk their own numbers line by line.

## Timing diagnosis of v2 (skill steps 1-4)

**Verdict before path.** [`v2/6_finish.rpt`](runs/v2/6_finish.rpt)
reports `setup violation count 0`, `hold violation count 0`, `tns max
0.00`, `wns max 0.00` (OpenROAD clips WNS at zero when nothing
violates), and `worst slack max 223.23`. `report_clock_min_period`
gives `core_clock period_min = 1776.77 fmax = 562.82`. There is
**nothing to fix**: the classification step finds zero violating
endpoints, so the run is a clean pass against the 2,000 ps target.

**The new critical path.** With the readback fixed, the worst path is
no longer an output mux but the warp load-grant output:
`warps[0].u_warp.instr_q[21] → load_banks_o[3]`, data arrival
1,576.77 ps against 1,800.00 ps required, slack **+223.23 ps (MET)**.
Hold is met by +37.72 ps and the asynchronous recovery group by
+1,397.94 ps.

**Constraints check.** The SDC is correct for the interface: a 2,000 ps
clock with 200 ps input and output delays, so output endpoints require
their data by 1,800 ps. No false or multicycle path is needed — the v1
miss was removed by restructuring the RTL instead of masking it with a
`set_false_path`, and the v2 report confirms no unconstrained endpoint
carries real slack risk beyond the paths shown.

**Residual: max slew.** v2 keeps **262 max-slew DRV violations**
(worst 396.01 ps against the 320 ps limit, `_098774_/A2`) as a
documented signal-quality residual: none of the violators is a
readback net, and with 0 setup/hold violations every path's delay —
including the delay slew adds — is already inside the target. The
[count and fix lever](runs/v2/README.md#residual-max-slew-honest-accounting)
are accounted for in the v2 README; [`../../STATUS.md`](../../STATUS.md)
records the same residual.

## How to run and verify

From the repository root in WSL with the
[shared toolchain](../../../tools/README.md):

```bash
bash tools/run_synth.sh --design bankedwarp synth
bash tools/run_synth.sh --design bankedwarp
```

The first command produces `1_2_yosys.v` under
`$ORFS_ROOT/flow/results/asap7/bankedwarp/base/`, where `$ORFS_ROOT` is
your ORFS checkout (see `tools/run_synth.sh` for the resolution order;
on the pinned server it is
`~/.local/share/rtl-toolchain/ORFS`). The second runs through placement
and routing to `6_final.def` and `6_final.gds`, with reports under
`$ORFS_ROOT/flow/reports/asap7/bankedwarp/base/` and the flow transcript
at `$ORFS_ROOT/bankedwarp_flow.log`.

To verify a fresh run the same way the archive was verified:

```bash
flow="$ORFS_ROOT/flow"
grep -E '^(worst slack max|setup violation count|hold violation count|max slew violation count)' \
  "$flow/reports/asap7/bankedwarp/base/6_finish.rpt"
grep -E 'DRT-0199|ANT-000[12]|PSM-0040|No orphan' "$ORFS_ROOT/bankedwarp_flow.log" | tail -7
```

Expect `worst slack max 223.23`, zero setup and hold violations, zero
antenna and power-grid violations, and a final `DRT-0199 ... = 0`
routing-DRC count. The [report guide](../../vercore/pnr/REPORTS.md)
explains slack, timing paths, and violation counts.

The [figure guide](../images/README.md#physical-floorplan) shows the
pre-route database with measured group areas (`9,537.54 µm²` total,
[`images/placement_areas.csv`](../images/placement_areas.csv)); its die
is annotated on the image at 152.89 × 152.89 µm because the plot came
from a placement-only export of this RTL. The archived full-flow runs
place on 153.314 µm (v1) and 154.882 µm (v2) dies and report
place-stage areas of 9,691 µm² (v1) and 9,877 µm² (v2) at 46 %
utilization in their flow logs.
