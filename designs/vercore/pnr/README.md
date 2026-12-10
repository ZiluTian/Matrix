# `pnr/` — place-and-route: config, runs, images

The physical-implementation home of the repo. Everything about RTL-to-GDS
lives here: the two config inputs, the committed text artifacts of each
run, and every layout image — including the reading guides for them
(§3–4). The GDS/DEF/SPEF/netlist binaries are committed through Git
LFS (§3.3); the runner is `../../tools/run_synth.sh`; the RTL is `../rtl/`.

See the [beginner's guide's physical-design chapter](../../../BEGINNERS_GUIDE.md#5-turn-rtl-into-a-layout)
for synthesis, metal layers, timing files, and sign-off terminology.

```
pnr/
├── README.md          <- this file
├── config/
│   ├── vercore_config.mk   <- ORFS design config (die/util/flat synth)
│   └── vercore.sdc         <- timing constraints (676 ps = 1.48 GHz)
├── runs/
│   ├── v1/            <- run 1 (single-cycle multiplier): log + finish rpt
│   └── v2/            <- run 2 (pipelined multiplier): log + finish rpt
└── images/
    ├── final_*.webp.png    <- ORFS finish-stage renders
    ├── floorplan_stages.png  <- instance-level stage map
    └── layers/             <- per-metal-layer views + grid
```

(The logical/soft-core module floorplan lives at the repo top level,
`../images/floorplan_modules.png` — it is a design-level figure, not a
P&R artifact.)

## 1. Config inputs (`config/`)

`../../tools/run_synth.sh` copies these into the ORFS checkout on **every** run
(`cp pnr/config/vercore_config.mk …/config.mk`,
`cp pnr/config/vercore.sdc …/constraint.sdc`), so a stale config can never
masquerade as a fresh result. Edit a value here, re-run the affected
stages, and the change is guaranteed to be live.

### `config/vercore_config.mk` — ORFS design config

Modeled on ORFS's `designs/asap7/gcd`. Key settings and why:

| Setting | Value | Why |
| --- | --- | --- |
| `DESIGN_NAME` | `vercore` | core only — `rtl/cache_model.v` stays TB-side, so the area number is the paper's "ex-cache" metric |
| `PLATFORM` | `asap7` | the paper's node |
| `CORE_UTILIZATION` | 55 % | small-to-medium core; headroom for detail-route |
| `CORE_ASPECT_RATIO` | 1 | square die |
| `CORE_MARGIN` | 2 µm | PDN/margin |
| `PLACE_DENSITY` | 0.60 | global-place target density |
| `SYNTH_HIERARCHICAL` | 0 | keep the design flat: small enough that hierarchy would only add interface-buffer overhead |

### `config/vercore.sdc` — timing constraints

- `clk_period = 676` ps = the paper's reported **1.48 GHz** target
  (ORFS/ASAP7 time unit is ps; default corner BC/fast).
- `clk_io_pct = 0.2` → 20 % of period as I/O delay; pre-CTS ideal clock
  latency ≈ 11.7 % of period (same ratio as the gcd reference design).
- Every `wns` in `runs/*/6_finish.rpt` is judged against this target:
  ≥ 0 means met.

## 2. The flow

```bash
bash ../../tools/run_synth.sh --design vercore                 # full flow (synth..finish), ~33 min
bash ../../tools/run_synth.sh --design vercore place cts route # resume from a stage
```

| Stage | What it does | Gates | Artifacts / images |
| --- | --- | --- | --- |
| `synth` | Yosys + abc vs ASAP7 NLDM libs → flat netlist | cell count sane, no latches; post-synth area ≈ 2,260 µm² | `1_2_yosys.v` (Git LFS, §3.3); hierarchy-preserving twin via `tools/synth_hier.sh` → `../images/floorplan_modules.png` |
| `floorplan` | die/core from config.mk (55 % util → 68.2 × 68.2 µm die), PDN straps, tap/filler | `PSM-0040 … VDD … connected` | `images/final_all.webp.png` |
| `place` | global place, timing-driven | place DRC = 0; slack *optimistic* here | `images/final_placement.webp.png`, `final_congestion.webp.png` |
| `cts` | clock-tree synthesis | skew small (v2: 17.60 ps) | `images/final_clocks.webp.png`, `cts_core_clock.webp.png`, `cts_default_core_clock_layout.webp.png` |
| `route` | detail route — first *real* timing verdict | `DRT-0199 … = 0`, `ANT-0001/0002 … 0` | `images/final_routing.webp.png`; per-metal `images/layers/` |
| `finish` | final STA, power/IR, GDS merge | `wns`, GDS `No orphan cells`; area table sums to design area | `runs/v*/6_finish.rpt` (committed), `6_final.gds/.def/.v` (Git LFS, §3.3); `images/final_worst_path.webp.png`, `final_ir_drop.webp.png`, `final_resizer.webp.png` |
| GDS DRC | KLayout checks the archived v2 GDS with the ASAP7 deck in flat mode (`bash ../../tools/verification/run_gds_drc.sh pnr/runs/v2/6_final.gds`) | 24,363 markers; see [post-route GDS DRC](#post-route-gds-drc) | [`6_drc_count.rpt`](runs/v2/6_drc_count.rpt) and [`6_drc.lyrdb`](runs/v2/6_drc.lyrdb) (Git LFS) |

After a run, copy the committed artifacts in (same layout as v1/v2):

```bash
cp /root/ORFS-may/vercore_flow.log                     pnr/runs/v3/vercore_flow_v3.log
cp /root/ORFS-may/flow/reports/asap7/vercore/base/6_finish.rpt  pnr/runs/v3/
cp /root/ORFS-may/flow/reports/asap7/vercore/base/*.webp.png    pnr/images/
cp /root/ORFS-may/flow/results/asap7/vercore/base/6_final.def \
   /root/ORFS-may/flow/results/asap7/vercore/base/6_final.gds \
   /root/ORFS-may/flow/results/asap7/vercore/base/6_final.v \
   /root/ORFS-may/flow/results/asap7/vercore/base/6_final.spef  pnr/runs/v3/
cp /root/ORFS-may/flow/results/asap7/vercore/base/1_2_yosys.v   pnr/runs/v3/
```

### What the flow consumes from `../rtl/`

The [VerCore profile](../PROFILE.md) lists the same
synthesizable RTL for simulation and ORFS. `run_synth.sh` points ORFS
at the repository files directly. The `rtl/` include path lets
`vercore_defs.vh` resolve. Synthesis top is `vercore`; the testbench
and RAM model are listed separately for simulation, so the area remains
comparable to the paper's “ex-cache” metric. To add another design,
see the [profile guide](../../README.md).

| `rtl/` file | In the synthesized design | Where it shows up downstream |
| --- | --- | --- |
| `vercore.v` | top: PC, pipe regs, stall/forward control | `TOP` block, 352 µm² (14.3 %) in `../images/floorplan_modules.png` |
| `riscv_zmmul_mul.v` | `u_mul`: 2-stage Wallace + handshake | `EX-MUL`, 1,008 µm² (40.9 %); worst path `u_mul.lv3_q[2][28] → u_mul.result_q[31]` (`runs/v2/6_finish.rpt`) |
| `regfile.v` | `u_regfile`: 32×32 flop file | `REGFILE`, 813 µm² (33.0 %) |
| `ex_stage.v`, `id_stage.v`, `if_stage.v`, `mem_stage.v`, `wb_stage.v` | pipeline stages (ALU+mul-select in EX; decode/forwarding in ID; branch compare in ID) | `EX-ALU` 6.8 %, `ID` 3.9 %, `IF`/`MEM`/`WB` small |
| `vercore_defs.vh` | shared encodings (ALU ops, opcodes) | include file, no cells of its own |
| `cache_model.v` | **excluded** (TB-side only) | absent from the netlist → "ex-cache" area metric |

The other half of the chain: the same files go to iverilog with
`tb/vercore_tb.v` for Spike cycle-exact verification (`tools/
run_all_tests.sh`), so a timing/area number in `runs/v*/` always
describes exactly the RTL that passed the directed suite.

## 3. Reading the run artifacts (`runs/v1/`, `runs/v2/`)

Each directory is one complete RTL-to-GDS run's committed text artifacts.

### 3.1 `vercore_flow_v*.log` — the flow log

One line per ORFS stage, in order. Read it top to bottom as the story of
the run:

- **Yosys/OpenROAD command banners** — which Liberty libs and RTL files were
  read (sanity: `vercore` top, not the cache model).
- **`Elapsed time: ...` + summary table** after each tool invocation.
  Per-stage wall time, extracted with:
  `python3 ../../tools/benchmarks/flow_stage_times.py pnr/runs/v2/vercore_flow_v2.log`
- **Per-stage INFO/WARNING lines** — e.g. `GPL-0106 Timing-driven: worst
  slack` (place-stage slack, optimistic), `DRT-0199 Number of violations`
  (route DRC count — must be 0), `ANT-0001/0002` (antenna — must be 0),
  `PSM-0040 All shapes on net VDD are connected` (PDN sanity),
  `No orphan cells in the final layout` (GDS merge integrity).

### 3.2 `6_finish.rpt` — the final report (the important one)

Start with the [annotated report walkthrough](REPORTS.md). It explains
which summary lines to read first, follows the v2 multiplier path
from launch through capture, and shows where to find the power, area,
and rail results.

New to the terminology? [What the timing and power numbers mean](../README.md#what-the-timing-and-power-numbers-mean)
explains why slack, clock skew, electrical limits, and IR drop matter.

In brief, the [v2 report](runs/v2/6_finish.rpt) shows setup WNS
**−180.20 ps at a 676 ps target**, with **152 setup violations** and
**zero hold violations**. The estimated Fmax comes from `core_clock`,
not the virtual I/O clock. The **16.2 mW** power estimate is in
`report_power`; design area and rail drop are in the
[flow log](runs/v2/vercore_flow_v2.log).

From the VerCore design directory in WSL, run `bash ../../tools/run_synth.sh --design vercore finish`
to regenerate the report at
`/root/ORFS-may/flow/reports/asap7/vercore/base/6_finish.rpt`.
ORFS may rebuild missing prerequisites. Compare the new report with
the archived run before replacing it.

### 3.3 The physical artifacts (Git LFS)

The larger outputs of each run are committed through Git LFS
(`.gitattributes` tracks `*.def *.gds *.spef *.vcd *.elf *.hex` plus the
selected netlists and KLayout report database under `runs/`):

| Run | Files | Sizes |
| --- | --- | --- |
| v1 | `6_final.def`, `6_final.gds`, `6_final.v` | 21.5 / 26.1 / 2.2 MB |
| v2 | same, plus `6_final.spef`, `1_2_yosys.v` | 21.8 / 26.3 / 2.3 / 30.6 / 3.0 MB |
| v2 GDS DRC | `6_drc.lyrdb` | 7.5 MB |

What each is for:

- `6_final.def` — the routed DEF: source for `images/layers/` and
  `images/floorplan_stages.png` (§4.2–4.3); opens in KLayout.
- `6_final.gds` — the final GDSII, the mask-layout artifact of the run.
- `6_final.v` — post-route netlist (what place/CTS/route left behind;
  compare against `1_2_yosys.v` to see the tool's changes).
- `6_final.spef` — extracted parasitics, the input the `6_finish.rpt`
  STA annotated (v2 only; v1's spef was not kept when v2 overwrote the
  ORFS results dir).
- `1_2_yosys.v` — the flat Yosys netlist straight out of the `synth`
  stage, before any placement.

Regenerate by re-running `../../tools/run_synth.sh` and copying from
`/root/ORFS-may/flow/results/asap7/vercore/base/` (the cp block in §2).
Regenerate the marker database separately with the
[GDS DRC command](#post-route-gds-drc).
The per-stage `.odb` databases (9–36 MB each) are deliberately *not*
committed: OpenROAD-internal binary format, fully regenerable, and not
human-readable.

## 4. The layout images (`images/`)

See the [visual reading guide](images/README.md) for what the symbols,
colors, and axes mean in each render.

### 4.1 ORFS finish-stage renders

Rendered by OpenROAD during the `finish` stage into
`/root/ORFS-may/flow/reports/asap7/vercore/base/` and copied verbatim:

```bash
cp /root/ORFS-may/flow/reports/asap7/vercore/base/*.webp.png pnr/images/
```

| File | Shows |
| --- | --- |
| `final_all.webp.png` | whole layout: placement + routing + clock, overview |
| `final_placement.webp.png` | placed instances (before routing) |
| `final_routing.webp.png` | final metal routing |
| `final_clocks.webp.png`, `cts_core_clock.webp.png`, `cts_default_core_clock_layout.webp.png` | clock tree buffers and clock nets |
| `final_worst_path.webp.png` | the −180 ps critical path drawn over the layout |
| `final_congestion.webp.png` | routing-congestion map |
| `final_ir_drop.webp.png` | IR-drop heatmap |
| `final_resizer.webp.png` | cells resized by timing repair |

![whole layout: placement + routing + clock](images/final_all.webp.png)

![−180 ps critical path over the layout](images/final_worst_path.webp.png)

![IR-drop heatmap](images/final_ir_drop.webp.png)

![routing congestion](images/final_congestion.webp.png)

### 4.2 Floorplan views

The floorplan question ("where does each piece live?") has two
derived views, from cheapest to most physical:

1. **Module-level ("soft core") view** — rectangles sized by real ASAP7
   area from a *hierarchy-preserving* synthesis of `../rtl/`:

   ```bash
   bash tools/synth_hier.sh /root/vercore_hier.v
   python3 tools/floorplan_modules.py /root/vercore_hier.v \
     /root/ORFS-may/flow/platforms/asap7/lef images/floorplan_modules.png
   ```

   Pre-P&R split (18,713 cells, 2,462.6 µm² — compare the flat flow's
   2,505 µm² post-route): EX-MUL 8,438 cells / 1,008.3 µm² (40.9 %),
   REGFILE 5,149 / 812.8 (33.0 %), top level 2,444 / 352.0 (14.3 %),
   EX-ALU 1,566 / 166.9 (6.8 %), ID 888 / 96.7 (3.9 %), MEM 159 / 17.1,
   IF 66 / 8.6, WB 3 / 0.3 — the multiplier is the dominant block by a
   factor of six over the ALU.

   ![module-level floorplan](../images/floorplan_modules.png)

2. **Instance-level stage map** — every placed instance of the routed DEF
   colored by pipeline stage:

   ```bash
   python3 tools/floorplan_stages.py \
     /root/ORFS-may/flow/results/asap7/vercore/base/6_final.def \
     pnr/images/floorplan_stages.png
   ```

   Shows how pipe regs, regfile and multiplier spread across the die.

   ![instance stage map](images/floorplan_stages.png)

### 4.3 Per-metal-layer views

```bash
python3 ../../tools/visualization/def_layer_images.py \
  /root/ORFS-may/flow/results/asap7/vercore/base/6_final.def \
  pnr/images/layers
```

DEF routing shapes are zero-thickness centerlines (`( x y ) ( x * )`);
the script resolves `*` against the shape's own first point and draws
them per-segment. Placed vias appear as `NEW M1 ( x y ) VIA12` (signal
nets, `VIA12`…`VIA67`) or `NEW M5 0 + SHAPE STRIPE ( x y ) via5_6_…`
(PDN); the span is parsed from the via name and each via is drawn on
both metals it spans — 215,617 via instances in total. Via density is
physical (171,919 landings on M2 alone, ~37/µm²), so full-die views
show them as faint dots — any individually-visible marker would mask
the wires — while each per-layer image carries an 8 × 8 µm zoom inset
where individual via squares and their wire stubs are readable. The
overview grid repeats the counts (wires / rects / vias) in every panel
title.

#### Why the nine panels look so different

The layers are not nine copies of the same picture: each has a fixed
role in the ASAP7 stack and in this flow's configuration
(`MIN_ROUTING_LAYER M2`, `MIN_CLK_ROUTING_LAYER M4`,
`MAX_ROUTING_LAYER M7`, `IR_DROP_LAYER M1` in
`platforms/asap7/config.mk`), and the measured shape counts say exactly
that:

| Layer | Role in v2 | wires / rects / via landings |
| --- | --- | --- |
| M1 | power rails following the pin rows (`FOLLOWPIN`) + pin access; the router may not start signal routes here | 238 / 0 / 62,943 |
| M2 | primary signal layer — short cell-to-cell hops | 64,395 / 23,297 / 171,919 |
| M3 | primary signal layer + density-fill (`DRCFILL`) shapes | 70,493 / 7,224 / 135,835 |
| M4 | clock trunk (clocks may not start below M4) + stacked via arrays stitching the PDN mesh | 15,578 / 3,833 / 36,130 |
| M5 | vertical PDN straps (0.12 µm wide, 5.4 µm pitch, full die) + long wires | 5,353 / 1,949 / 13,729 |
| M6 | horizontal PDN straps (0.288 µm wide, full die) + long wires | 3,725 / 723 / 7,568 |
| M7 | sparse top signal layer — the routing range ends here | 1,537 / 283 / 3,110 |
| M8 / M9 | defined by the tech LEF (9-metal stack, book §8.2) but unused | 0 / 0 / 0 |

Read together, the nine panels are the router's layer strategy made
visible: wire density falls off layer by layer as longer wires are
pushed upward; the two full-die straight-line families on M5/M6 are
power, not signals; M1's speckle is pure via density (the lower ends of
the VIA12 hops); M8/M9 stay empty because a ~2,500 µm² die never needs
them. That asymmetry is also why a single combined "all layers at once"
picture would be unreadable — the views are per-layer on purpose.

![metal layers M1–M9 overview](images/layers/metal_all.png)

### Post-route GDS DRC

The bundled ORFS target (`bash ../../tools/run_synth.sh --design vercore drc`) did not
produce a report: the first attempt timed out before KLayout started;
the second exited during `ACTIVE.LUP.1`. A separate run used the same
rule expressions on the **archived v2 GDS**, with KLayout 0.28.16 in
flat, untiled, single-threaded mode. It reported **24,363 markers**.

Use `bash ../../tools/verification/run_gds_drc.sh pnr/runs/v2/6_final.gds` to regenerate the flat-mode result.
The [local DRC report notes](runs/v2/README.md#read-the-final-gds-drc-report)
explain how to open the marker database and interpret the count.
OpenROAD's final detailed-route check reported zero violations
(`DRT-0199`); it covers the router's rules, not the same set as KLayout.

## 5. How to verify correctness — exact reproducible steps

Run these in order; each step states the exact expected output.

### Step 1 — functional gates first (cheap; catch bugs before 33 min of P&R)

```bash
bash tools/run_all_tests.sh
```

Expected: five test blocks, each ending

```
[TB] RESULT: PASS
[TB] cycles=… insns=… writes=… CPI=…
[TB] mismatches=0
```

and the final line `SUMMARY: 5 passed, 0 failed`. Any
`[TB] ERROR: write #N mismatch …` line is a failure (the TB `$fatal`s on
mismatch, so a failing run exits non-zero). Single test with full log:
`bash tools/run_test.sh t_mul`, then
`grep -E 'RESULT|mismatches=' sw/build/t_mul.run.log`.

System-level (CoreMark, N=10):

```bash
bash tools/run_coremark_test.sh 10 6000000 2>&1 | tee /tmp/cm_v2.log
grep -E 'timed region|results: crc' /tmp/cm_v2.log
```

Expected (v2 RTL):

```
[TB] timed region: cycles=3930554 insns=3145131 CPI=1.2497
[TB] results: crc_list=0000e714 crc_matrix=00001fd7 crc_state=00008e3a crc=0000fcaf
```

The three CRCs are EEMBC's published known-good constants for the 2K
performance run — the benchmark's own self-check; CPI ≤ 1.5 is the paper's
target. Score:

```bash
python3 tools/cm_score.py 3930554 10 --freq 1.48e9   # -> 3765 (v2)
```

### Step 2 — run the flow

```bash
bash ../../tools/run_synth.sh --design vercore        # ~33 min; full log: /root/ORFS-may/vercore_flow.log
```

### Step 3 — hard gates in the flow log

```bash
L=pnr/runs/v2/vercore_flow_v2.log     # or your new run's log
grep -E 'DRT-0199|ANT-000[12]|PSM-0040|No orphan' "$L" | tail -7
```

Expected:

```
[INFO ANT-0002] Found 0 net violations.
[INFO ANT-0001] Found 0 pin violations.
[INFO DRT-0199]   Number of violations = 0.        <- final route iteration
[INFO PSM-0040] All shapes on net VDD are connected.
[INFO PSM-0040] All shapes on net VSS are connected.
[INFO] No orphan cells in the final layout
```

(The earlier `DRT-0199` lines count down 6131 → 1145 → 898 → 16 → 1 → 0
across route iterations; only the final 0 matters.)

### Step 4 — timing verdict in the finish report

```bash
grep -A2 'report_wns'                pnr/runs/v2/6_finish.rpt
grep -A3 'report_clock_min_period'   pnr/runs/v2/6_finish.rpt
```

Expected (v2):

```
wns max -180.20
core_clock period_min = 856.20 fmax = 1167.95
```

`wns max -180.20` = the 676 ps target is missed by 180 ps on the
multiplier stage-2 path (`u_mul.lv3_q[2][28] → u_mul.result_q[31]`);
`fmax = 1167.95` MHz. v1 (`runs/v1/`): `wns max -521.63`, fmax 834.9.

### Step 5 — stage runtimes and area cross-check

```bash
python3 ../../tools/benchmarks/flow_stage_times.py pnr/runs/v2/vercore_flow_v2.log
```

Route is the long pole (~25 min, ~75 % of flow time). Area cross-check:
the cell-type table in `6_finish.rpt` must sum to the reported design area
(2,505 µm² v2), and the independent hierarchy-preserving estimate
(`tools/synth_hier.sh` + `tools/floorplan_modules.py`, 2,463 µm² pre-P&R)
must stay consistent with it.

## 6. Pointers

- Verdict table vs the paper: `../results/paper_comparison.md`.
- Waveform renders (t_mul run): `../results/README.md` §2.
- Narrative: [`../VERCORE_REPRODUCTION.md`](../VERCORE_REPRODUCTION.md) §7 + Appendices D–E.
