# Design Conductor Reproduction: VerCore RISC-V CPU

Reproduction of the experiment in **"Design Conductor: An agent autonomously builds a
1.5 GHz Linux-capable RISC-V CPU"** (arXiv:2603.08716v1).

The paper's experiment: given a 219-word requirements document
(`spec/requirements.txt`, verbatim from paper §3.1), an autonomous agent builds
**VerCore** — an RV32I+ZMMUL, 5-stage in-order single-issue pipelined RISC-V CPU —
verifies it cycle-by-cycle against **Spike** (paper ref [3], `#bib.bib2`), runs
test programs including MD5 and **CoreMark** (paper result: score 3261, CPI ≤ 1.5),
and targets 1.6 GHz clock on the **ASAP7 7nm PDK** via OpenROAD (paper result:
1.48 GHz, 2809 µm² ex-cache).

This repo re-runs that experiment: same input spec, same methodology
(design proposal → per-module review/testbenches → RTL → Spike-based integration
verification → PPA closure), measuring how close we get to the paper's numbers.

**Full narrative of the reproduction — tools, flow, bugs found, results — is
in [`COMPANION_BOOK.md`](COMPANION_BOOK.md).**

## Layout

| Path | Contents |
| --- | --- |
| `spec/` | Requirements doc (verbatim input) + design proposal |
| `rtl/` | VerCore RTL (Verilog-2001) — `rtl/README.md`: file roles, verification, downstream pointers |
| `example/` | Worked example: tiny C program → RISC-V instructions → pipeline stage-by-stage tour — `example/README.md` |
| `tb/` | Integration testbench (Spike trace comparison) + unit testbenches |
| `sw/` | Bare-metal test programs (ALU/hazard/mul directed tests, MD5, CoreMark) |
| `tools/` | elf2hex, Spike commit-log → trace conversion, VCD analysis (paper Listing 1) |
| `build/` | Build/sim outputs (generated) |
| `results/` | Verdict table vs paper + waveform renders — `results/README.md`; P&R run artifacts and their reading guides: `pnr/README.md` |
| `pnr/` | Place-and-route: config inputs (ORFS config.mk + SDC), per-run artifacts (flow log + finish report), all layout images — `pnr/README.md` |
| `COMPANION_BOOK.md` | Companion book: what was done, how, and why |

**Git LFS:** generated artifacts are committed through LFS — sim images
and traces (`results/sim/`), waveform VCDs (`results/waveforms/`), and
the P&R binaries (DEF/GDS/SPEF/netlists under `pnr/runs/`). After
cloning run `git lfs install` (or `git lfs pull` if cloned without LFS);
without it those files come down as pointer stubs. The scratch source
dirs (`build/`, `sw/build/`) stay ignored.

## Method (mirrors paper §3.2)

1. **Design proposal** from the requirements doc (`spec/design_proposal.md`).
2. **Per-module design review** folded into the proposal (`spec/design_proposal.md`:
   stage-by-stage signal lists, hazard/stall/flush analysis, CPI strategy), with
   each module exercised by directed tests before integration.
3. **RTL implementation** with per-module testbenches passing before integration.
4. **Integration verification vs Spike**: every register write of the DUT is
   compared (PC, rd, value, in order) against Spike's commit log; memory-image
   and final-state checks; CPI measured from cycle counts vs committed instruction
   counts (paper §5.3).
5. **PPA closure**: measure CoreMark score and CPI; then synthesis/place-and-route
   on ASAP7 via OpenROAD flow scripts for timing/area/GDSII (stage-by-stage
   below).

## Physical design flow

Start with the worked example that ties the whole chain together — a
tiny C program ([`example/hello.c`](example/hello.c)), the RISC-V
instructions it compiles to, and what each pipeline stage does to
execute them (including the ZMMUL stall), down to the silicon block
that executes the `mul`: [`example/README.md`](example/README.md).

`bash tools/run_synth.sh [stage...]` runs the RTL-to-GDS chain on ORFS +
ASAP7 (~33 min total); naming stages resumes from there
(`run_synth.sh place cts route`). The chain, in order:

```
synth ──► floorplan ──► place ──► cts ──► route ──► finish
netlist   die + PDN    global    clock   detail    final STA
          straps       place     tree    route     + power + GDS
```

| Stage | What it does | Hard gate |
| --- | --- | --- |
| `synth` | Yosys + abc against the ASAP7 NLDM libs → flat gate-level netlist | cell count sane, no latches |
| `floorplan` | die/core from `pnr/config/vercore_config.mk` (55 % util, square, 2 µm margin), PDN straps, tap/filler insertion | `PSM-0040` PDN connected |
| `place` | global placement, timing-driven | place DRC = 0 (slack here is *optimistic*: ideal clocks) |
| `cts` | clock-tree synthesis | skew small (v2: 17.60 ps) |
| `route` | detail route — first *real* timing verdict (wire + slew delays enter STA) | `DRT-0199` violations = 0, antenna = 0 |
| `finish` | final STA vs the SDC, power/IR analysis, GDS merge | `wns` vs the 676 ps target; GDS `No orphan cells` |

Inputs are the RTL (`rtl/`) plus the two config files (`pnr/config/`:
`vercore_config.mk`, `vercore.sdc`); `run_synth.sh` stages both into ORFS
on every run. Committed per-run text artifacts: `pnr/runs/v1/`,
`pnr/runs/v2/` (flow log + `6_finish.rpt`); all layout images (ORFS
renders, floorplan views, per-metal layers): `pnr/images/`. The
stage-by-stage guide, image catalog and exact verification steps are in
[`pnr/README.md`](pnr/README.md). Functional gates run *before* P&R —
`tools/run_all_tests.sh` (directed suite vs Spike) and
`tools/run_coremark_test.sh` (EEMBC CRC check) — a functional bug caught
post-route costs the full ~33 min flow.

## Status

- [x] Environment: Icarus Verilog 12, RISC-V GNU toolchain 13.2, Spike 1.1.1-dev
      (WSL Ubuntu 24.04); ORFS (May 2026) + OpenROAD 26Q2 + Yosys 0.71 for phase 2
- [x] Design proposal from the requirements doc (`spec/design_proposal.md`)
- [x] RTL: full VerCore (5-stage in-order pipeline, radix-4 Booth ZMMUL
      multiplier, ID-stage forwarding, branch-in-ID) — compiles clean
- [x] Spike integration TB (`tb/vercore_tb.v`): 5/5 directed tests PASS with
      0 register-write mismatches (cycle-exact vs Spike commit log);
      CPI 1.10–1.46 (paper: ≤ 1.5)
- [x] MD5 test (`sw/tests/t_md5.c`): PASS — all 4 vectors match hashlib after
      fixing a C undefined-behavior bug (shifting a 32-bit length field by
      ≥ 32 bits; both x86 and RISC-V mask the count, duplicating low bytes)
- [x] CoreMark 2K performance run: PASS — EEMBC known-CRC validated on the DUT
      (0xe714/0x1fd7/0x8e3a); N=10 run (v1 RTL): 3,836,594 timed cycles,
      CPI 1.2199 → **CoreMark 3,858 iter/s @ 1.48 GHz** (paper: 3261, 1.18×);
      v2 re-measured below
- [x] OpenROAD + ASAP7 physical design, run v1 (single-cycle multiplier):
      full flow to GDS — **2,390 µm² ex-cache** (paper: 2,809), DRC-clean,
      power 49.8 mW; **timing miss**: 834.9 MHz Fmax, worst −521.63 ps,
      all on the multiplier path (artifacts: `pnr/runs/v1/`)
- [x] Run v2 (multiplier pipelined at Wallace level 3): RTL re-verified
      5/5 vs Spike; CoreMark 3,765 iter/s @ 1.48 GHz (1.15× paper);
      full P&R rerun done — **Fmax 1,168 MHz** (v1: 835), area 2,505 µm²,
      GDS clean; 676 ps target still missed (stage-2 path, −180 ps) —
      see `results/paper_comparison.md` and COMPANION_BOOK.md App. D

See `results/` for measured numbers as phases complete.
