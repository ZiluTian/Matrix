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

## What the initial run measured

The archived [`warp4_flow.log`](runs/initial/warp4_flow.log) prints a
`Report metrics` block after each stage. The design-area progression:

| Stage (flow log block) | Design area | Utilization | What changed |
| --- | --- | --- | --- |
| Stage 2, floorplan final | 5,059 µm² | 47% | Die and core sized at the 45% target utilization |
| Floorplan, after tap/endcap insertion | 5,104 µm² | 47% | 770 endcaps and 774 tapcells inserted (`TAP-0004`, `TAP-0005`) |
| Stage 3, global place | 4,956 µm² | 46% | Cells placed; the resizer's two timing-driven passes run inside this stage |
| Stage 3, resizer | 4,956 µm² | 46% | Slew and capacitance repair, see below |
| Stage 3, detailed place | 4,956 µm² | 46% | Legalized; 6,857 instances mirrored (`DPL-0020`) |
| Stage 4, cts final | 5,123 µm² | 47% | Clock tree added |
| Stage 5, global route | 5,123 µm² | 47% | Global routing; clock period estimate 1,651.42 ps (`FLW-0008`) |
| Stage 6, finish | 5,123 µm² | 47% | Signoff numbers; the JSON reports 5,123.44 µm² |

Two deltas have direct sources. The tap/endcap insertion adds 45 µm²
(5,104 − 5,059; the finish JSON counts 45.023 µm² of tap cells). The
clock tree adds about 167 µm² (5,123 − 4,956), matching the 423 clock
buffers (152.96 µm²) and 100 clock inverters (13.87 µm²) in
[`6_report.json`](runs/initial/6_report.json). TritonCTS generated an
H-tree (`CTS-0027`) for the 5,065-sink clock net (`CTS-0010`), clustered
them into 252 clusters (`CTS-0019`; max cluster size 25, `CTS-0206`), and
used `BUFx24_ASAP7_75t_R` as root and sink buffer (`CTS-0050`/`CTS-0051`).
Before CTS, the unbuffered clock net drew the flow's one fanout warning:
`GRT-0281`, clk with 5,066 terminals. The stage-to-stage differences elsewhere reflect which
inserted cells each stage counts; the finish value is the one to quote.

### Timing verdict: the 2,000 ps target is met

Read the verdict before the paths. From
[`6_finish.rpt`](runs/initial/6_finish.rpt):

| Check | Archived result |
| --- | --- |
| Setup | 0 violations; `wns max` and `tns max` both 0.00 ps; worst setup slack **+195.27 ps** (MET) |
| Hold | 0 violations; worst hold slack **+40.61 ps** (MET) |
| Reset removal (min check) | **+80.78 ps** (MET) |
| Reset recovery (max, asynchronous group) | **+1,190.21 ps** (MET) |
| Minimum period | **1,804.73 ps** → estimated Fmax **554.10 MHz** for `core_clock` |
| Clock skew | 23.23 ps setup, 25.08 ps hold |
| Max capacitance | 0 violations; worst slack +0.63 against the 23.04 check limit |
| Max fanout | 0 violations; the flow set no fanout limit (check limit 1e30) |

The worst setup path names the registers at both ends. Startpoint
`u_warp.instr_q[21]$_DFFE_PN0P_`, the latched instruction register;
endpoint `host_rdata_o[19]`, a tile output. The clock edge reaches the
launch flop 138.23 ps into the cycle through the `BUFx24` H-tree; data
then crosses the flattened writeback and scratchpad-read logic — a chain
of `BUFx3` buffers and `OR3`/`OA22`/`AO21`-class gates — and arrives at
1,604.73 ps against a required time of 1,800.00 ps (the 2,000 ps period
minus the 200 ps output delay): slack **+195.27 ps**. The report's
`finish critical path delay` and `finish critical path slack` entries
repeat 1,604.73 ps and 195.27 ps. The worst register-to-register path,
`instr_q[21]` to `lanes[3].u_regs.mem[27][16]`, carries +339.55 ps. The
worst hold path is a self-loop of `lanes[1].u_regs.mem[31][9]` through
one `AOI22x1` gate: +40.61 ps.

The early estimates were optimistic, as expected: the floorplan report
(`2_floorplan_final.rpt`) implies a 1,096.17 ps period (912.27 MHz) with
an ideal clock, and the global-route stage estimated 1,651.42 ps across
9,578 endpoint paths (`FLW-0011`). The routed number, 1,804.73 ps, is the
one that counts, and it still leaves 195.27 ps of margin. The report also contains a
`report_checks -unconstrained` view; it repeats the same two worst paths
(the asynchronous recovery path and the `core_clock` max path), and both
remain MET. The constrained checks above are the verdict.

Keep timing separate from geometry: router `DRT` counts and KLayout
markers are manufacturability flags, not timing. The archived
`5_route_drc.rpt` is empty because detailed routing converged to zero
violations (13,756 → 2,389 → 1,866 → 44 → 6 → 6 → 0 over the iterations),
with 267,532 µm of wire and 467,059 vias; this archive has no separate
flat KLayout DRC result.

## The 90 max-slew violations

### What the report says

`finish report_check_types -max_slew -max_cap -max_fanout -violators`
lists **90 pins** against a uniform **320.00 ps** limit. The worst is
`_55260_/A2` at **376.95 ps** (slack −56.95); `finish
max_slew_check_slack` reports −56.945. The violators span 320.02 to
376.95 ps, so the margin question is real but narrow: the mildest
violator is only 0.02 ps over the limit.

The limit is not a design constraint. `6_final.sdc` contains no
`set_max_transition`, and the [constraint.sdc](../constraint.sdc) sets
only the clock and I/O delays; the 320.00 ps figure is the check default
the flow applies to every pin. Slew measures how long an input
transition takes. Exceeding the limit degrades delay and signal-integrity
margins; it is not a setup or hold failure. Every setup and hold check
METs with 195.27 ps of margin, so this is an electrical residual, not a
timing miss.

### What the 90 consist of

Counted from the violator table in `6_finish.rpt`:

| Group | Count | Notes |
| --- | --- | --- |
| Anonymous flattened cells (`_NNNN_/...`) | 51 | Synthesis removed the hierarchy, so these carry no lane name. They hold the worst violations: the 16 worst pins (376.95 down to 356.67 ps) are all anonymous. The worst, `_55260_`, is an `OA22x2_ASAP7_75t_R` complex gate. |
| Register-file `RESETN` pins | 33 | 16 in `u_warp.lanes[2].u_regs` and 17 in `u_warp.lanes[3].u_regs`; **zero** in lanes 0 and 1. These are async-reset pins of the `DFFASRHQNx1` flops on the global `reset_n` net (fanout 4,043 at the floorplan stage). |
| `placeNNNN/A` cells | 6 | `place7301`, `place7304`, `place7298`, `place7293`, `place7274`, `place7326`: placer-renamed buffers. `place7326/A` (320.91 ps) sits in the `BUFx3` reset buffer chain the recovery path also traverses. |

### What the flow already tried

The pre-route resizer did find and repair slew violations
(`warp4_flow.log`). Timing-driven iteration 1 found **222 slew** and 173
capacitance violations (`RSZ-0034`/`RSZ-0036`), resized 128 instances,
inserted 856 buffers in 242 nets, and reported 0 remaining. Iteration 2
found 1 slew and 4 capacitance violations and inserted 8 more buffers,
again 0 remaining. A post-CTS `repair_design` pass found 1 capacitance
violation and inserted 1 buffer. None of those repairs saw the final
electrical environment: CTS added the clock tree afterward, and routing
added the SPEF parasitics the finish STA measures. The 90 are what
remains when every pin is re-measured against the routed database.

### Where to start a diagnosis

The root cause of the residual is not established; these are the
measured facts and the starting points they suggest.

- **The reset cluster is the most specific signature.** 33 of the 90 are
  async-reset pins, and they split by lane: 16 in lanes[2], 17 in
  lanes[3], none in lanes[0] or lanes[1]. All four lanes instantiate the
  same `regfile`, so a lane split points at placement and reset-net
  loading rather than at RTL. Start by probing the `reset_n` net: its
  4,043-fanout load, the daisy-chained buffers (`place7348` down to
  `place7320`, ending in a `BUFx6f`) that the recovery path traverses,
  and the distance from the reset driver to each lane's flops.
- **The anonymous cells need tracing, not guessing.** Trace them through
  [`6_final.v`](runs/initial/6_final.v) instance connections. The worst
  pin's instance is an `OA22x2_ASAP7_75t_R` whose four inputs come from
  the nets `_00426_`, `net6856`, `net6828`, and `_00239_`.
- **Decide whether the limit itself is right.** With no
  `set_max_transition` in the SDC, the 320.00 ps default is applied
  uniformly; the first decision is whether that bar matches the design's
  intent, and an explicit constraint in
  [`constraint.sdc`](../constraint.sdc) makes the answer part of the
  design record.

### Fix levers, in cost order

1. Re-run the slew-driven resize against the routed database — the same
   resizer that cleared 222 violations pre-route — or set the transition
   limit explicitly and re-check.
2. Rebuild the reset distribution. The daisy-chained buffers of the
   reset chain (`place7348` down to `place7320`) are visible in the
   recovery path; higher-drive or tree-style reset buffering would lower
   the `RESETN` pin slews.
3. For the anonymous cluster, after tracing a few instances in
   `6_final.v`: upsize the driving stage, swap input pins, or promote the
   critical net to a higher metal layer.

Cost and benefit matter here. The run meets its timing target with
195.27 ps of margin, and the worst residual transition (376.95 ps) is
against a 320 ps flow default, not a design constraint. The archived run
ships with this residual documented rather than re-spun; any fix must
pass the design's functional gate chain (the simulation `PASS` line)
before P&R is re-run.
