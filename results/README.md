# `results/` — what is here, how to read it, and how to regenerate it

`results/` holds the measured *reports* and the waveform renders. All
physical-design artifacts moved under `../pnr/` in the folder restructure:
per-run logs and finish reports in `../pnr/runs/v1|v2/`, config inputs in
`../pnr/config/`, and every layout image in `../pnr/images/` (the flow's
own ORFS renders, the floorplan views, and the per-metal-layer images).
`../pnr/README.md` is the operational entry point; this file stays the
central "how to read each number" guide.

**Environment convention:** all commands run from the repo root inside WSL
(`Ubuntu-24.04`, as root). Paths such as `/root/ORFS-may/...` are WSL-side;
the ORFS checkout is paired with the prebuilt OpenROAD binary
(see the header of `tools/run_synth.sh` for why that pair).

```
results/
├── README.md                  <- this file
├── paper_comparison.md        <- live verdict table: reproduction vs paper
└── waveforms/                 <- real GTKWave renders of the t_mul run
    ├── gtkwave_t_mul_window.png    <- zero-product handshake window
    ├── gtkwave_t_mul_products.png  <- window with real products
    └── gtkwave_t_mul_full.png      <- whole-run overview

../pnr/                        <- physical design (see ../pnr/README.md)
├── config/                    <- ORFS config.mk + SDC (the only inputs)
├── runs/v1/, runs/v2/         <- flow log + 6_finish.rpt per run
└── images/                    <- ORFS renders, floorplans, metal layers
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

## 2. P&R run artifacts — `../pnr/runs/v1/`, `../pnr/runs/v2/`

Each directory is one complete RTL-to-GDS run's committed text artifacts
(the GDS/DEF/netlist binaries are gitignored, kept in the ORFS results
dir). Regenerate with `tools/run_synth.sh` (stages:
`synth floorplan place cts route finish`; ~33 min total; see
`../pnr/README.md` §2 for the stage-by-stage gates).

### 2.1 `vercore_flow_v*.log` — the flow log

One line per ORFS stage, in order. Read it top to bottom as the story of
the run:

- **Yosys/OpenROAD command banners** — which Liberty libs and RTL files were
  read (sanity: `vercore` top, not the cache model).
- **`Elapsed time: ...` + summary table** after each tool invocation.
  Per-stage wall time, extracted with:
  `python3 tools/flow_stage_times.py ../pnr/runs/v2/vercore_flow_v2.log`
- **Per-stage INFO/WARNING lines** — e.g. `GPL-0106 Timing-driven: worst
  slack` (place-stage slack, optimistic), `DRT-0199 Number of violations`
  (route DRC count — must be 0), `ANT-0001/0002` (antenna — must be 0),
  `PSM-0040 All shapes on net VDD are connected` (PDN sanity),
  `No orphan cells in the final layout` (GDS merge integrity).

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
`cp /root/ORFS-may/flow/reports/asap7/vercore/base/6_finish.rpt ../pnr/runs/v2/`.

## 3. Layout images — `../pnr/images/`

Three families, all generated from the v2 artifacts (commands in
`../pnr/README.md` §3; regeneration sources listed here for reference):

### 3.1 `final_*.webp.png` — ORFS finish-stage renders

Rendered by OpenROAD during the `finish` stage into
`/root/ORFS-may/flow/reports/asap7/vercore/base/` and copied verbatim:

```bash
cp /root/ORFS-may/flow/reports/asap7/vercore/base/*.webp.png ../pnr/images/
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

### 3.2 Floorplan views

```bash
# instance-level stage map (placed instances colored by pipeline stage)
python3 tools/floorplan_stages.py \
  /root/ORFS-may/flow/results/asap7/vercore/base/6_final.def \
  ../pnr/images/floorplan_stages.png

# module-level ("soft core") view: hierarchy-preserving synth × LEF areas
bash tools/synth_hier.sh /root/vercore_hier.v
python3 tools/floorplan_modules.py /root/vercore_hier.v \
  /root/ORFS-may/flow/platforms/asap7/lef \
  ../pnr/images/floorplan_modules.png
```

The module split (hierarchy synth, 18,713 cells, 2,462.6 µm² pre-P&R —
compare the flat flow's 2,505 µm² post-route): EX-MUL 8,438 cells /
1,008.3 µm² (40.9 %), REGFILE 5,149 / 812.8 (33.0 %), top level 2,444 /
352.0 (14.3 %), EX-ALU 1,566 / 166.9 (6.8 %), ID 888 / 96.7 (3.9 %),
MEM 159 / 17.1, IF 66 / 8.6, WB 3 / 0.3. The multiplier is the dominant
block by a factor of six over the ALU.

### 3.3 `layers/` — per-metal-layer views

```bash
python3 tools/def_layer_images.py \
  /root/ORFS-may/flow/results/asap7/vercore/base/6_final.def \
  ../pnr/images/layers
```

DEF routing shapes are zero-thickness centerlines (`( x y ) ( x * )`); the
script resolves `*` against the shape's own first point and draws them
per-segment; via boxes and PDN straps as filled rectangles. Shape counts
per layer confirm the stack usage of book §8.2: signals route on M1–M7,
concentrated on M2/M3 (M2 64,395 segments + 23,297 rects; M3 70,493 +
7,224; M4–M7 thin out); M8/M9 have no shapes.

## 4. `waveforms/` — real GTKWave renders of the t_mul run

These are **not** redrawn plots: they are GTKWave's own PostScript renderer
driven headless (Xvfb + GTKWave's Tcl API), converted to PNG. What you see
is what GTKWave draws.

### 4.1 The source VCD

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

### 4.2 Time windows (readable zooms)

The full run is too dense to read, so two windows are sliced out. The
slicer carries over each signal's last pre-window value so signals show
their true held value at the window start instead of `x`:

```bash
python3 tools/vcd_slice.py build/t_mul.vcd build/w_gtkwave_t_mul_window.vcd \
    940000 1200000     # case {0,0}: four zero-product muls
python3 tools/vcd_slice.py build/t_mul.vcd build/w_gtkwave_t_mul_products.vcd \
    2000000 2300000    # directed cases with real products
```

### 4.3 The renders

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
  build/out.ps results/waveforms/gtkwave_t_mul_products.png
```

(`-rotate 90` undoes GTKWave's portrait-page rotation of the landscape
waveform drawing; `tools/t_mul_export.tcl` holds the 16-signal list.)

## 5. End-to-end reproduction checklist

```bash
tools/run_all_tests.sh                      # all directed tests vs Spike (5/5 PASS)
tools/run_test.sh t_mul               # one test: build + Spike trace + sim
tools/run_coremark_test.sh 10              # CoreMark 2K run, N=10 (EEMBC CRC check)
tools/run_synth.sh                    # RTL-to-GDS (v2 current tree)
bash tools/synth_hier.sh /root/vercore_hier.v          # for module floorplan
bash tools/waveform_shots.sh          # for the waveform images
```