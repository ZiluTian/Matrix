# `results/` — what is here, and how to read it

This directory holds every measured artifact of the reproduction, plus the
images that make the numbers visible. Each subsection below explains the
files, **what each section of each report means**, and how to regenerate it.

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
    ├── floorplan_stages.png   <- instances colored by pipeline stage
    ├── layers/metal_M*.png    <- one image per routed metal layer
    ├── layers/metal_all.png   <- 3x3 grid of all layers
    └── waveforms/             <- signal-timing images (t_mul run)
```

---

## 1. `paper_comparison.md` — the verdict

The single live document comparing every reproduction number against the
paper's claims (CoreMark score, CPI, frequency, area, GDS, verification
method). Sections: paper claims table → functional verification table →
CoreMark table (v1/v2 runs) → physical design tables (v1/v2) → per-metric
verdict with ✅/⚠️. Regenerate by re-running the measurements and editing;
it is deliberately hand-maintained because each row records *which run*
produced the number.

## 2. `pnr_v1/`, `pnr_v2/` — physical-design run artifacts

Each directory is one complete RTL-to-GDS run of the same ORFS flow
(`tools/run_synth.sh`). The committed files are the two *text* artifacts;
the GDS/DEF/netlist binaries are gitignored (25 MB each) but kept locally.

### 2.1 `vercore_flow_v*.log` — the flow log

One line per ORFS stage (`synth`, `floorplan`, `place`, `cts`, `route`,
`finish`), in order. Read it top to bottom as the story of the run:

- **Yosys/OpenROAD command banners** — which Liberty libs and RTL files were
  read (sanity: `vercore` top, not the cache model).
- **`Elapsed time: M:SS.ss[h:]min:sec` + summary table** after each tool
  invocation — per-step wall time; the final table's `Total` row is the
  whole-flow runtime (~33 min for both runs). Parse it with
  `tools/flow_stage_times.py <log>`.
- **Per-stage INFO/WARNING lines** — e.g. `GPL-0106 Timing-driven: worst
  slack` (place-stage slack, optimistic), `DRT-0199 Number of violations`
  (route DRC count — must be 0), `ANT-0001/0002` (antenna — must be 0),
  `PSM-0040 All shapes on net VDD are connected` (PDN sanity).

### 2.2 `6_finish.rpt` — the final report (the important one)

Written by the `finish` stage; each `finish report_*` block is one check:

| Block | Meaning | v2 value |
| --- | --- | --- |
| `report_tns` | total negative slack over all endpoints (µs-scale ps) | −17,117.59 ps |
| `report_wns` | worst single-endpoint slack (ps); **0 or positive = timing met** | −180.20 ps |
| `report_worst_slack` | same number, standalone | −180.20 ps |
| `report_clock_min_period` | smallest period the design survives = `period_min`; `fmax = 1e12/period_min` MHz | 856.20 ps → 1,167.95 MHz |
| `report_clock_skew` | setup skew across the clock tree (small = good CTS) | 17.60 ps |
| `report_checks -path_delay min` | hold-time checks (min delay); MET everywhere = no hold fix needed | all MET |
| `report_checks -path_delay max` | setup checks; the worst path is printed with a full delay annotation (clock tree → launch FF → data pins → capture FF) | worst = `u_mul.lv3_q[2][28] → u_mul.result_q[31]` |
| `report_checks -unconstrained` | paths the SDC does not constrain (should be none/empty) | — |
| `report_check_types -max_slew -max_cap -max_fanout` | electrical-rule checks; clean = signals not over-loaded | clean |
| `report_checks -path_delay max reg to reg` | worst *register-to-register* path only (excludes I/O ports) | same mul stage-2 path |
| cell-type report (`Fill/Tap/Tie/Clock buffer/Sequential/Combinational/Total`) | area accounting of the final layout; `Total` = core area | Total 3,766 µm² core, design 2,505 µm² |
| IR report (`Average/Worstcase IR drop`, `Percentage drop`) | static IR analysis on the PDN | 0.51–0.59 % |

**How to read a verdict:** `report_wns` ≥ 0 ⇒ the 676 ps SDC target is met;
`report_clock_min_period` converts whatever the design achieves into MHz.
v1: −521.63 ps (834.9 MHz). v2: −180.20 ps (1,167.9 MHz). Neither meets
676 ps; the residual is the multiplier stage-2 path (see book §8.5).

### 2.3 `6_final.gds` / `6_final.def` / `6_final.v` (gitignored)

- `6_final.def` — final placement + routing (the source for the layer and
  floorplan images in §4).
- `6_final.gds` — merged GDSII (KLayout merge of DEF + cell GDS; the log's
  `All LEF cells have matching GDS/OAS cells` / `No orphan cells` lines are
  its integrity check).
- `6_final.v` — final post-route netlist.

## 3. `images/*.webp.png` — ORFS finish-stage images

Rendered by OpenROAD during `finish` (v2 run), copied verbatim:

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

## 4. `images/floorplan_stages.png` and `images/layers/` — derived images

Generated from `6_final.def` by the repo's own scripts (not ORFS):

- **`floorplan_stages.png`** (`tools/floorplan_stages.py`): every placed
  instance (minus filler/decap/tap/tie) plotted at its coordinates and
  colored by pipeline stage, decoded from RTL naming:
  `pc_q` = IF; `*_id_r` = ID; `*_idex` = ID/EX pipe; `u_mul.*` = EX
  multiplier; `*_exmem` = EX/MEM pipe; `*_memwb` = MEM/WB pipe;
  `u_regfile.*` = register file; `clkbuf*` = clock tree; the rest
  (Yosys-named combinational cells) grey = unattributable. Centroid labels
  mark each category. Use it to see *where* each stage lives on the die.
- **`layers/metal_M1..M7.png` + `metal_all.png`**
  (`tools/def_layer_images.py`): one image per metal layer. DEF routing
  shapes are zero-thickness centerlines (`( x y ) ( x * )`); the script
  resolves `*` against the shape's first point and draws them as lines
  (true rectangles — via boxes, PDN straps — as filled patches). Colors:
  M1 cyan, M2 green, M3 orange, M4 red, M5 purple, M6 pink, M7 teal.
  Shape counts per layer confirm the stack usage (M2/M3 dominate; M8/M9
  unused).

Regenerate both with:
`python3 tools/floorplan_stages.py <6_final.def> results/images/floorplan_stages.png`
`python3 tools/def_layer_images.py <6_final.def> results/images/layers`

## 5. `images/waveforms/` — signal timing

- `t_mul_waveforms.png` (`tools/vcd_waveform.py` from a `+vcd=` run of
  `t_mul`): one lane per signal across the modules a multiply traverses —
  TB clock/reset, `global_stall`/`mul_stall`, ID (`id_mul_en`), ID/EX
  operands, the multiplier handshake (`mul_start` → `u_mul.v1_q` →
  `u_mul.valid_q` → `mul_out_valid/ready`), and writeback
  (`regfile.we3/wd3`). Bus lanes show hex values at transitions.
- GTKWave screenshots (real viewer captures) are added alongside when
  produced (see book Appendix D for the capture procedure).

Regenerate the waveform image with:
`vvp build/t_mul.vvp +hex=... +vcd=build/t_mul.vcd` then
`python3 tools/vcd_waveform.py build/t_mul.vcd results/images/waveforms/t_mul_waveforms.png`