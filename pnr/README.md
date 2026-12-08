# `pnr/` — place-and-route: the physical-design entry point

This folder is the documentation home for the physical flow. It contains
no binaries by design: the GDS/DEF/netlist are tens of MB and stay in the
ORFS results directory (`/root/ORFS-may/flow/results/asap7/vercore/base/`,
gitignored); the committed *text* artifacts of every run are
`../results/pnr_v1/` and `../results/pnr_v2/` (flow log + `6_finish.rpt`).

## The flow

```bash
tools/run_synth.sh                 # full flow, synth..finish, ~33 min
tools/run_synth.sh place cts route # resume from a stage
```

Inputs: the RTL (`../rtl/`) and the two config files (`../synth/`:
`orfs/vercore_config.mk` — 55 % util, square, 2 µm margin, flat synth;
`sdc/vercore.sdc` — 676 ps = 1.48 GHz target). `run_synth.sh` stages both
into ORFS on every run. Toolchain pairing (ORFS checkout ↔ OpenROAD
build) is documented in the header of `run_synth.sh`.

## Stage by stage — what happens, what must hold, what to look at

| Stage | What it does | Gates | Artifacts / images |
| --- | --- | --- | --- |
| `synth` | Yosys + abc against ASAP7 NLDM libs → flat netlist | cell count sane, no latches; post-synth area ≈ 2,260 µm² | `1_2_yosys.v` (gitignored); hierarchy-preserving twin via `tools/synth_hier.sh` → `../results/images/floorplan_modules.png` |
| `floorplan` | die/core from config.mk (55 % util → 68.2 × 68.2 µm die), PDN straps, tap/filler insertion | `PSM-0040 All shapes on net VDD are connected` | `../results/images/final_all.webp.png` (die + PDN overview) |
| `place` | global place, timing-driven | place DRC = 0; slack is *optimistic* here (ideal clocks) | `final_placement.webp.png`, `final_congestion.webp.png` |
| `cts` | clock-tree synthesis | skew small (v2: 17.60 ps) | `final_clocks.webp.png`, `cts_core_clock.webp.png`, `cts_default_core_clock_layout.webp.png` |
| `route` | detail route — first *real* timing verdict (wire + slew delays now in STA) | `DRT-0199 Number of violations = 0`, `ANT-0001/0002` antenna = 0 | `final_routing.webp.png`, `final_congestion.webp.png`; per-metal views `../results/images/layers/` |
| `finish` | final STA, power/IR, GDS merge | `report_wns`, GDS `No orphan cells`; cell-type area table sums to design area (2,505 µm² v2) | `6_finish.rpt` (committed), `6_final.gds/.def/.v` (gitignored); `final_worst_path.webp.png`, `final_ir_drop.webp.png`, `final_resizer.webp.png` |

## The floorplan, visually

The floorplan question ("where does each piece live?") has three views,
from cheapest to most physical:

1. **Module-level ("soft core") view** —
   `../results/images/floorplan_modules.png`: rectangles sized by real
   ASAP7 area from a *hierarchy-preserving* synthesis of `../rtl/`
   (`bash tools/synth_hier.sh /root/vercore_hier.v` then
   `python3 tools/floorplan_modules.py …`). Pre-P&R split: EX-MUL 40.9 %,
   regfile 33.0 %, top 14.3 %, EX-ALU 6.8 %, ID 3.9 % — the multiplier is
   the design.

   ![module-level floorplan](../results/images/floorplan_modules.png)

2. **Instance-level stage map** — `../results/images/floorplan_stages.png`:
   every placed instance of the routed DEF colored by pipeline stage
   (`python3 tools/floorplan_stages.py <6_final.def> …`): shows how the
   pipe regs, regfile and multiplier spread across the die.

   ![instance stage map](../results/images/floorplan_stages.png)

3. **Silicon truth** — `../results/images/layers/metal_M1..M7.png` +
   `metal_all.png` (`python3 tools/def_layer_images.py <6_final.def> …`):
   one image per routed metal layer; M2/M3 dominate (64k/70k wire
   segments), M8/M9 unused — matches the book §8.2 stack.

   ![metal layers M1-M7](../results/images/layers/metal_all.png)

## Silicon views from ORFS

The flow's own finish-stage renders (committed verbatim,
`results/images/`):

![whole layout: placement + routing + clock](../results/images/final_all.webp.png)

![−180 ps critical path over the layout](../results/images/final_worst_path.webp.png)

![IR-drop heatmap](../results/images/final_ir_drop.webp.png)

![routing congestion](../results/images/final_congestion.webp.png)

## Verification checklist (run order matters)

```bash
# 1. functional gates FIRST (cheap, catch bugs before 33 min of P&R)
tools/run_all.sh                    # directed suite 5/5 vs Spike
tools/run_coremark.sh 10            # CoreMark CRCs + CPI

# 2. physical flow
tools/run_synth.sh                  # v2 current tree; ~33 min

# 3. read the verdicts
python3 tools/flow_stage_times.py ../results/pnr_v2/vercore_flow_v2.log
#    then ../results/pnr_v2/6_finish.rpt: report_wns, clock_min_period,
#    DRC/antenna blocks, IR %, area table (guide: ../results/README.md §2.2)
```

Expected v2 numbers: WNS −180.20 ps (worst path `u_mul.lv3_q[2][28] →
u_mul.result_q[31]`), Fmax 1,167.9 MHz, area 2,505 µm², power 16.2 mW,
IR 0.5–0.6 %, DRC/antenna/hold 0. v1 (single-cycle mul): 834.9 MHz,
−521.63 ps — the timing failure that motivated the pipelined multiplier
(see book §8.5 and `../results/paper_comparison.md`).