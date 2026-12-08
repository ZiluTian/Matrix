# `synth/` — synthesis & P&R configuration inputs

These are the only two hand-written configuration inputs the physical flow
consumes. `tools/run_synth.sh` copies them into the ORFS checkout on every
run (lines that do it: `cp synth/orfs/vercore_config.mk …/config.mk` and
`cp synth/sdc/vercore.sdc …/constraint.sdc`), so a stale config can never
masquerade as a fresh result. The RTL itself (`../rtl/`) is the other
input; the runner is `tools/run_synth.sh`; the place-and-route story,
including the floorplan stage, is documented in `../pnr/README.md`.

## `orfs/vercore_config.mk` — ORFS design config

Modeled on `designs/asap7/gcd`. Key settings and why:

| Setting | Value | Why |
| --- | --- | --- |
| `DESIGN_NAME` | `vercore` | core only — `rtl/cache_model.v` stays TB-side, so the area number is the paper's "ex-cache" metric |
| `PLATFORM` | `asap7` | the paper's node |
| `CORE_UTILIZATION` | 55 % | small-to-medium core; headroom for the routing that detail-route needs |
| `CORE_ASPECT_RATIO` | 1 | square die |
| `CORE_MARGIN` | 2 µm | PDN/margin |
| `PLACE_DENSITY` | 0.60 | global-place target density |
| `SYNTH_HIERARCHICAL` | 0 | keep the design flat: small enough that hierarchy would only add interface-buffer overhead |

## `sdc/vercore.sdc` — timing constraints

- `clk_period = 676` ps = the paper's reported **1.48 GHz** target
  (ORFS/ASAP7 time unit is ps; default corner BC/fast).
- `clk_io_pct = 0.2` → 20 % of period as I/O delay; pre-CTS ideal clock
  latency ≈ 11.7 % of period (same ratio as the gcd reference design).
- This is the target every `report_wns` in `results/pnr_v*/6_finish.rpt`
  is judged against: ≥ 0 means the 676 ps target is met.

## What to do with these files

Edit a value here, then re-run the affected stages:

```bash
tools/run_synth.sh                 # full flow (synth..finish), ~33 min
tools/run_synth.sh floorplan place # resume from a stage after a config edit
```

## How to verify correctness

- **Flow log** (`results/pnr_v2/vercore_flow_v2.log`): one line per stage;
  sanity banners show the right Liberty libs and the `vercore` top;
  per-stage wall time via
  `python3 tools/flow_stage_times.py results/pnr_v2/vercore_flow_v2.log`.
- **Hard gates** that must hold after every run: route DRC violations = 0
  (`DRT-0199`), antenna = 0 (`ANT-0001/0002`), PDN connected
  (`PSM-0040`), GDS merge reports `No orphan cells`.
- **Timing verdict**: `report_wns` / `report_clock_min_period` in
  `6_finish.rpt` (block-by-block reading guide in `results/README.md` §2.2).
  v1 (single-cycle mul): −521.63 ps / 834.9 MHz; v2 (pipelined mul):
  −180.20 ps / 1,167.9 MHz — the residual is the multiplier stage-2 path.
- **Area cross-check**: the cell-type table in `6_finish.rpt` must sum to
  the reported design area (2,505 µm² v2), and the hierarchy-preserving
  estimate (`tools/synth_hier.sh` + `tools/floorplan_modules.py`, 2,463 µm²
  pre-P&R) must stay consistent with it.

## Pointers

- Artifacts: `../results/pnr_v1/`, `../results/pnr_v2/` (logs + finish
  reports committed; GDS/DEF/netlist gitignored, kept in the ORFS results
  dir).
- Images: `../results/images/final_*.webp.png` (layout, clocks, worst
  path, congestion, IR), `../results/images/layers/` (per-metal),
  `../results/images/floorplan_*.png`.
- Verdict table: `../results/paper_comparison.md`; book §8 + Appendix D.