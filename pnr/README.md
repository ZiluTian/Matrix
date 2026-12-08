# `pnr/` — place-and-route: config, runs, images

The physical-implementation home of the repo. Everything about RTL-to-GDS
lives here: the two config inputs, the committed text artifacts of each
run, and every layout image. The GDS/DEF/netlist binaries are gitignored
(kept locally and in the ORFS results dir); the runner is
`tools/run_synth.sh`; the RTL is `../rtl/`.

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
    ├── floorplan_modules.png <- module-level ("soft core") floorplan
    ├── floorplan_stages.png  <- instance-level stage map
    └── layers/             <- per-metal-layer views + grid
```

## 1. Config inputs (`config/`)

`tools/run_synth.sh` copies these into the ORFS checkout on **every** run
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
  (ORFS/ASAP7 time unit ps; default corner BC/fast).
- `clk_io_pct = 0.2` → 20 % of period as I/O delay; pre-CTS ideal clock
  latency ≈ 11.7 % of period (same ratio as the gcd reference design).
- Every `wns` in `runs/*/6_finish.rpt` is judged against this target:
  ≥ 0 means met.

## 2. The flow

```bash
bash tools/run_synth.sh                 # full flow (synth..finish), ~33 min
bash tools/run_synth.sh place cts route # resume from a stage
```

| Stage | What it does | Gates | Artifacts / images |
| --- | --- | --- | --- |
| `synth` | Yosys + abc vs ASAP7 NLDM libs → flat netlist | cell count sane, no latches; post-synth area ≈ 2,260 µm² | `1_2_yosys.v` (gitignored); hierarchy-preserving twin via `tools/synth_hier.sh` → `images/floorplan_modules.png` |
| `floorplan` | die/core from config.mk (55 % util → 68.2 × 68.2 µm die), PDN straps, tap/filler | `PSM-0040 … VDD … connected` | `images/final_all.webp.png` |
| `place` | global place, timing-driven | place DRC = 0; slack *optimistic* here | `images/final_placement.webp.png`, `final_congestion.webp.png` |
| `cts` | clock-tree synthesis | skew small (v2: 17.60 ps) | `images/final_clocks.webp.png`, `cts_core_clock.webp.png`, `cts_default_core_clock_layout.webp.png` |
| `route` | detail route — first *real* timing verdict | `DRT-0199 … = 0`, `ANT-0001/0002 … 0` | `images/final_routing.webp.png`; per-metal `images/layers/` |
| `finish` | final STA, power/IR, GDS merge | `wns`, GDS `No orphan cells`; area table sums to design area | `runs/v*/6_finish.rpt` (committed), `6_final.gds/.def/.v` (gitignored); `images/final_worst_path.webp.png`, `final_ir_drop.webp.png`, `final_resizer.webp.png` |

After a run, copy the committed artifacts in (same layout as v1/v2):

```bash
cp /root/ORFS-may/vercore_flow.log                     pnr/runs/v3/vercore_flow_v3.log
cp /root/ORFS-may/flow/reports/asap7/vercore/base/6_finish.rpt  pnr/runs/v3/
cp /root/ORFS-may/flow/reports/asap7/vercore/base/*.webp.png    pnr/images/
```

## 3. The floorplan, visually

The floorplan question ("where does each piece live?") has three views,
from cheapest to most physical:

1. **Module-level ("soft core") view** — rectangles sized by real ASAP7
   area from a *hierarchy-preserving* synthesis of `../rtl/`
   (`bash tools/synth_hier.sh /root/vercore_hier.v` then
   `python3 tools/floorplan_modules.py …`). Pre-P&R split: EX-MUL 40.9 %,
   regfile 33.0 %, top 14.3 %, EX-ALU 6.8 %, ID 3.9 % — the multiplier is
   the design.

   ![module-level floorplan](images/floorplan_modules.png)

2. **Instance-level stage map** — every placed instance of the routed DEF
   colored by pipeline stage (`python3 tools/floorplan_stages.py
   <6_final.def> …`): how pipe regs, regfile and multiplier spread across
   the die.

   ![instance stage map](images/floorplan_stages.png)

3. **Silicon truth** — one image per routed metal layer
   (`python3 tools/def_layer_images.py <6_final.def> images/layers`):
   M2/M3 dominate (64k/70k wire segments), M8/M9 unused — matches book
   §8.2.

   ![metal layers M1-M7](images/layers/metal_all.png)

## 4. How to verify correctness — exact reproducible steps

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
[TB] timed region: cycles=3930554 insns=3146762 CPI=1.2497
[TB] results: crc_list=0000e714 crc_matrix=00001fd7 crc_state=00008e3a crc=…
```

The three CRCs are EEMBC's published known-good constants for the 2K
performance run — the benchmark's own self-check; CPI ≤ 1.5 is the paper's
target. Score:

```bash
python3 tools/cm_score.py 3930554 10 --freq 1.48e9   # -> 3765 (v2)
```

### Step 2 — run the flow

```bash
bash tools/run_synth.sh        # ~33 min; full log: /root/ORFS-may/vercore_flow.log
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
python3 tools/flow_stage_times.py pnr/runs/v2/vercore_flow_v2.log
```

Route is the long pole (~25 min, ~75 % of flow time). Area cross-check:
the cell-type table in `6_finish.rpt` must sum to the reported design area
(2,505 µm² v2), and the independent hierarchy-preserving estimate
(Step: `tools/synth_hier.sh` + `tools/floorplan_modules.py`, 2,463 µm²
pre-P&R) must stay consistent with it.

## 5. Pointers

- Verdict table vs the paper: `../results/paper_comparison.md`.
- Reading guide for `6_finish.rpt` block by block: `../results/README.md`
  §2 (mirrored here in §4 steps 3–4).
- Narrative: `../COMPANION_BOOK.md` §8 + Appendices D–E.