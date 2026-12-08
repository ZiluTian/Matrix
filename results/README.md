# `results/` — what is here, how to read it, and how to regenerate it

This directory holds every measured artifact of the reproduction plus the
images that make the numbers visible. Every entry below carries the exact
command that produced it (or that consumes it).

**Environment convention:** all commands run from the repo root inside WSL
(`Ubuntu-24.04`, as root). Paths such as `/root/ORFS-may/...` are WSL-side;
the ORFS checkout is paired with the prebuilt OpenROAD binary
(see the header of `tools/run_synth.sh` for why that pair).

```
results/
├── README.md                  <- this file
├── paper_comparison.md        <- live verdict table: reproduction vs paper
├── pnr_v1/                    <- run v1 (single-cycle multiplier) P&R artifacts
│   ├── 6_finish.rpt           <- final STA/power/IR report (committed)
│   ├── vercore_flow_v1.log    <- full flow log (committed)
│   └── 6_final.gds/.def, 6_final.v   (gitignored binaries, kept locally)
├── pnr_v2/                    <- run v2 (pipelined multiplier) P&R artifacts
│   ├── 6_finish.rpt
│   ├── vercore_flow_v2.log
│   └── 6_final.gds/.def, 6_final.v   (gitignored binaries, kept locally)
└── images/
    ├── *.webp.png             <- ORFS finish-stage layout images (v2)
    ├── floorplan_stages.png   <- placed instances colored by pipeline stage
    ├── floorplan_modules.png  <- module-level ("soft core") floorplan
    ├── layers/metal_M*.png    <- one image per routed metal layer
    ├── layers/metal_all.png   <- grid of all layers
    └── waveforms/             <- real GTKWave renders of the t_mul run
        ├── gtkwave_t_mul_window.png    <- zero-product handshake window
        ├── gtkwave_t_mul_products.png  <- window with real products
        └── gtkwave_t_mul_full.png      <- whole-run overview
```

---

## 1. `paper_comparison.md` — the verdict

The single live document comparing every reproduction number against the
paper's claims (CoreMark score, CPI, frequency, area, GDS, verification
method): paper claims table → functional verification → CoreMark (v1/v2) →
physical design (v1/v2) → per-metric verdict with ✅/⚠️.

It is deliberately hand-maintained: each row records *which run* produced
the number, so there is no single command that regenerates it. The numbers
it quotes come from the artifacts below.

## 2. `pnr_v1/`, `pnr_v2/` — physical-design run artifacts

Each directory is one complete RTL-to-GDS run of the same ORFS flow:

```bash
tools/run_synth.sh                 # full flow (synth..finish), ~33 min total
tools/run_synth.sh synth           # logic synthesis only
tools/run_synth.sh place cts route # resume from a stage
```

Stages: `synth floorplan place cts route finish`. v1 used the pre-pipelined
(single-cycle) multiplier; v2 (current tree) uses the 2-stage pipelined
Wallace multiplier — see the git history of `rtl/riscv_zmmul_mul.v` for the
v1 source. Results land in
`/root/ORFS-may/flow/results/asap7/vercore/base/`; the committed text
artifacts are copies of the log and the finish report.

### 2.1 `vercore_flow_v*.log` — the flow log

One line per ORFS stage, in order. Read it top to bottom as the story of
the run:

- **Yosys/OpenROAD command banners** — which Liberty libs and RTL files were
  read (sanity: `vercore` top, not the cache model).
- **`Elapsed time: ...` + summary table** after each tool invocation.
  Per-stage wall time, extracted with:
  `python3 tools/flow_stage_times.py results/pnr_v2/vercore_flow_v2.log`
- **Per-stage INFO/WARNING lines** — e.g. `GPL-0106 Timing-driven: worst
  slack` (place-stage slack, optimistic), `DRT-0199 Number of violations`
  (route DRC count — must be 0), `ANT-0001/0002` (antenna — must be 0),
  `PSM-0040 All shapes on net VDD are connected` (PDN sanity).

### 2.2 `6_finish.rpt` — the final report (the important one)

Written by the `finish` stage; each `finish report_*` block is one check:

| Block | Meaning | v2 value |
| --- | --- | --- |
| `report_tns` | total negative slack over all endpoints | −17,117.59 ps |
| `report_wns` | worst single-endpoint slack (ps); **0 or positive = timing met** | −180.20 ps |
| `report_worst_slack` | same number, standalone | −180.20 ps |
| `report_clock_min_period` | smallest period the design survives; `fmax = 1e12/period_min` | 856.20 ps → 1,167.95 MHz |
| `report_clock_skew` | setup skew across the clock tree (small = good CTS) | 17.60 ps |
| `report_checks -path_delay min` | hold-time checks; MET everywhere = no hold fix needed | all MET |
| `report_checks -path_delay max` | setup checks; worst path printed with full delay annotation | worst = `u_mul.lv3_q[2][28] → u_mul.result_q[31]` |
| `report_checks -unconstrained` | paths the SDC does not constrain (should be none/empty) | — |
| `report_check_types -max_slew -max_cap -max_fanout` | electrical-rule checks; clean = signals not over-loaded | clean |
| `report_checks -path_delay max reg to reg` | worst *register-to-register* path only | same mul stage-2 path |
| cell-type report (`Fill/Tap/Tie/Clock buffer/Sequential/Combinational/Total`) | area accounting of the final layout; `Total` = core area | Total 3,766 µm² core, design 2,505 µm² |
| IR report (`Average/Worstcase IR drop`, `Percentage drop`) | static IR analysis on the PDN | 0.51–0.59 % |

**How to read a verdict:** `report_wns` ≥ 0 ⇒ the 676 ps SDC target is met;
`report_clock_min_period` converts whatever the design achieves into MHz.
v1: −521.63 ps (834.9 MHz). v2: −180.20 ps (1,167.9 MHz). Neither meets
676 ps; the residual is the multiplier stage-2 path (book §8.5).

Regenerate the report itself by re-running the flow's finish stage:
`tools/run_synth.sh finish`, then
`cp /root/ORFS-may/flow/reports/asap7/vercore/base/6_finish.rpt results/pnr_v2/`.

### 2.3 `6_final.gds` / `6_final.def` / `6_final.v` (gitignored)

- `6_final.def` — final placement + routing (source for §4's layer and
  floorplan images).
- `6_final.gds` — merged GDSII (the log's `All LEF cells have matching
  GDS/OAS cells` / `No orphan cells` lines are its integrity check).
- `6_final.v` — final post-route netlist.

## 3. `images/*.webp.png` — ORFS finish-stage images

Rendered by OpenROAD during the v2 `finish` stage into
`/root/ORFS-may/flow/reports/asap7/vercore/base/` and copied verbatim:

```bash
cp /root/ORFS-may/flow/reports/asap7/vercore/base/*.webp.png results/images/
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

## 4. `images/floorplan_stages.png`, `floorplan_modules.png`, `layers/`

Derived images generated from the v2 artifacts by the repo's own scripts.

### 4.1 `floorplan_stages.png` — where each stage lives on the die

Every placed instance (minus filler/decap/tap/tie) plotted at its DEF
coordinates, colored by pipeline stage decoded from RTL naming (`pc_q` = IF;
`*_id_r` = ID; `*_idex` = ID/EX pipe; `u_mul.*` = EX multiplier;
`*_exmem` = EX/MEM; `*_memwb` = MEM/WB; `u_regfile.*` = register file;
`clkbuf*` = clock tree; grey = unattributable combinational cells).

```bash
python3 tools/floorplan_stages.py \
  /root/ORFS-may/flow/results/asap7/vercore/base/6_final.def \
  results/images/floorplan_stages.png
```

### 4.2 `floorplan_modules.png` — module-level ("soft core") floorplan

Modules as rectangles sized by real silicon area, in pipeline order, with
the register file below and the top-level frame around them. This is a
*hierarchy-preserving* synthesis (same ASAP7 libs and abc script as the
flow, but without `flatten`), so every cell stays inside its RTL module —
no name-based attribution guessing:

```bash
bash tools/synth_hier.sh /root/vercore_hier.v        # hier netlist, ~60 s
python3 tools/floorplan_modules.py /root/vercore_hier.v \
  /root/ORFS-may/flow/platforms/asap7/lef \
  results/images/floorplan_modules.png
```

Cell/area split printed by the script (hierarchy synth, 18,713 cells,
2,462.6 µm² pre-P&R — compare the flat flow's 2,505 µm² post-route):
EX-MUL 8,438 cells / 1,008.3 µm² (40.9 %), REGFILE 5,149 / 812.8 (33.0 %),
top level 2,444 / 352.0 (14.3 %), EX-ALU 1,566 / 166.9 (6.8 %), ID 888 /
96.7 (3.9 %), MEM 159 / 17.1, IF 66 / 8.6, WB 3 / 0.3. The multiplier is
the dominant block by a factor of six over the ALU, as the paper's
multiplier-centric design implies.

### 4.3 `layers/metal_M1..M7.png` + `metal_all.png` — per-metal-layer views

One image per routed metal layer. DEF routing shapes are zero-thickness
centerlines (`( x y ) ( x * )`); the script resolves `*` against the shape's
own first point and draws them per-segment (wire structure, not scribble);
via boxes and PDN straps as filled rectangles. Colors: M1 cyan, M2 green,
M3 orange, M4 red, M5 purple, M6 pink, M7 teal.

```bash
python3 tools/def_layer_images.py \
  /root/ORFS-may/flow/results/asap7/vercore/base/6_final.def \
  results/images/layers
```

Shape counts per layer (script stdout) confirm the stack usage of book
§8.2: signals route on M1–M7, concentrated on M2/M3 (M2 64,395 segments +
23,297 rects; M3 70,493 + 7,224; M4–M7 thin out); M8/M9 have no shapes.

## 5. `images/waveforms/` — real GTKWave renders of the t_mul run

These are **not** redrawn plots: they are GTKWave's own PostScript renderer
driven headless (Xvfb + GTKWave's Tcl API), converted to PNG. What you see
is what GTKWave draws.

### 5.1 The source VCD

```bash
vvp build/t_mul.vvp +hex=sw/build/t_mul.hex \
    +trace=sw/build/t_mul.trace +max=5000000 +vcd=build/t_mul.vcd
```

(`build/t_mul.vvp` comes from `tools/run_test.sh t_mul`, which also builds
the ELF, the Spike reference trace and the hex image; 21 MB VCD, 9,295
cycles at the 10 ns TB clock.)

Probe signal transitions anywhere with:

```bash
python3 tools/vcd_changes.py build/t_mul.vcd result_q 940000 1200000
```

### 5.2 Time windows (readable zooms)

The full run is too dense to read, so two windows are sliced out. The
slicer carries over each signal's last pre-window value so signals show
their true held value at the window start instead of `x`:

```bash
python3 tools/vcd_slice.py build/t_mul.vcd build/w_gtkwave_t_mul_window.vcd \
    940000 1200000     # case {0,0}: four zero-product muls
python3 tools/vcd_slice.py build/t_mul.vcd build/w_gtkwave_t_mul_products.vcd \
    2000000 2300000    # directed cases with real products
```

### 5.3 The renders

`tools/waveform_shots.sh` runs the whole chain (slice → GTKWave Tcl PS
export → ImageMagick rotate/trim) for all three images:

```bash
bash tools/waveform_shots.sh
```

| File | Shows |
| --- | --- |
| `gtkwave_t_mul_window.png` | directed case {0,0}: `mul_start` → `v1_q` → `valid_q` → `mul_out_valid/ready` handshake, `global_stall`/`mul_stall` pulses; `result_q` correctly holds `00000000` (0×0) |
| `gtkwave_t_mul_products.png` | real products landing in `result_q` (`00000001`, then `FFFE0001` = 0xFFFF², the reference schoolbook partial product) with operand buses `mul_a`/`mul_b` (`FFFFFFFF`, `0000FFFF`, …) |
| `gtkwave_t_mul_full.png` | whole-run overview: all 9,295 cycles, all 16 signals — density shows the stall-heavy multiply phases |

Single manual render (same pipeline, one window):

```bash
xvfb-run -a env PS_OUT=$PWD/build/out.ps \
  gtkwave build/w_gtkwave_t_mul_products.vcd --script tools/t_mul_export.tcl
convert -density 150 -background white -rotate 90 -trim +repage \
  build/out.ps results/images/waveforms/gtkwave_t_mul_products.png
```

(`-rotate 90` undoes GTKWave's portrait-page rotation of the landscape
waveform drawing; `tools/t_mul_export.tcl` holds the 16-signal list.)

## 6. End-to-end reproduction checklist

```bash
tools/run_all.sh                      # all directed tests vs Spike (5/5 PASS)
tools/run_test.sh t_mul               # one test: build + Spike trace + sim
tools/run_coremark.sh 10              # CoreMark 2K run, N=10 (EEMBC CRC check)
tools/run_synth.sh                    # RTL-to-GDS (v2 current tree)
bash tools/synth_hier.sh /root/vercore_hier.v          # for module floorplan
bash tools/waveform_shots.sh          # for the waveform images
```