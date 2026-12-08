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
| `tb/` | Integration testbench (Spike trace comparison) + unit testbenches |
| `sw/` | Bare-metal test programs (ALU/hazard/mul directed tests, MD5, CoreMark) |
| `tools/` | elf2hex, Spike commit-log → trace conversion, VCD analysis (paper Listing 1) |
| `build/` | Build/sim outputs (generated) |
| `results/` | Run logs, measured CPI / CoreMark score / area / timing — `results/README.md`: per-artifact reading guide + generation commands |
| `synth/` | Synthesis/P&R config inputs (ORFS config.mk + SDC) — `synth/README.md` |
| `pnr/` | Place-and-route documentation entry point: stages, gates, floorplan views — `pnr/README.md` |
| `COMPANION_BOOK.md` | Companion book: what was done, how, and why |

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
   on ASAP7 via OpenROAD flow scripts for timing/area/GDSII.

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
      all on the multiplier path (artifacts: `results/pnr_v1/`)
- [x] Run v2 (multiplier pipelined at Wallace level 3): RTL re-verified
      5/5 vs Spike; CoreMark 3,765 iter/s @ 1.48 GHz (1.15× paper);
      full P&R rerun done — **Fmax 1,168 MHz** (v1: 835), area 2,505 µm²,
      GDS clean; 676 ps target still missed (stage-2 path, −180 ps) —
      see `results/paper_comparison.md` and COMPANION_BOOK.md App. D

See `results/` for measured numbers as phases complete.
