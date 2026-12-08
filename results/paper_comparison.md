# VerCore Reproduction — Results vs Paper (arXiv:2603.08716v1)

Status: **in progress** — numbers filled in as runs complete.

## Paper claims (from §5 / abstract)

| Metric | Paper |
| --- | --- |
| CoreMark score (iterations/s, seeds 0,0,0x66, size 2000) | **3261** |
| CPI | ≤ 1.5 |
| Clock frequency | **1.48 GHz** (target 1.6 GHz) |
| Area (ex-cache, ASAP7) | **2809 µm²** |
| Flow | OpenROAD + ASAP7 7nm PDK → GDSII |
| Verification | cycle-by-cycle vs Spike |

Scoring convention (CoreMark README): the reported number N is
**iterations per second** with seeds 0,0,0x66, size=2000;
CoreMark/MHz = N / clock_MHz. Paper: 3261 / 1480 MHz = **2.20 CoreMark/MHz**.

## Reproduction results

### Functional verification (DUT vs Spike commit log)

| Test | Result | Cycles | Insns | CPI | Mismatches |
| --- | --- | --- | --- | --- | --- |
| t_alu (ALU + shifts) | PASS | 96 | 76 | 1.2632 | 0 |
| t_mul (ZMMUL Booth) | PASS | 7954 | 6365 | 1.2496 | 0 |
| t_mem (load/store) | PASS | 90 | 67 | 1.3433 | 0 |
| t_branch | PASS | 138 | 119 | 1.1597 | 0 |
| t_md5 (4 vectors vs hashlib) | PASS | 63794 | 58166 | 1.0968 | 0 |

All directed tests are cycle-exact against Spike (every committed register
write compared, in order). CPI range 1.10–1.34 satisfies the ≤ 1.5 requirement.

Notes:
- RTL bug found & fixed during integration: R-type vs OP-IMM shift-amount
  mux in `ex_stage.v` (shift count must come from imm for OP-IMM, rs2 for OP).
- Software bug found & fixed: MD5 length-field padding shifted a 32-bit value
  by ≥ 32 bits (UB; x86/RISC-V both mask the count, duplicating low bytes).
  Host harness + RFC 1321 reference confirmed the fix; DUT now matches hashlib.

### CoreMark (2K performance run)

| Item | Value |
| --- | --- |
| Config | seeds 0/0/0x66, TOTAL_DATA_SIZE=2000, all 3 algorithms, unmodified EEMBC kernels |
| EEMBC known-CRC check (known_id=3) | crclist=0xe714 ✓ crcmatrix=0x1fd7 ✓ crcstate=0x8e3a ✓ (verified on DUT and Spike) |
| Iterations simulated (DUT) | 10 (calibration run with N=1 agrees) |
| Timed-region insns / iteration | 314,513 (Spike commit count = DUT count, exact) |
| Timed-region cycles / iteration (DUT) | 383,659 (3,836,594 / 10; N=1 gave 383,650 → no cold-start effect, rate is steady-state) |
| CPI (timed region) | 1.2199 (requirement ≤ 1.5 ✓) |
| **CoreMark score @ 1.48 GHz** | **3,858 iter/s** (10 × 1.48e9 / 3,836,594) — paper: 3261, ratio **1.18×** |
| CoreMark/MHz | 2.61 (paper: 2.20) |

### Physical design (OpenROAD + ASAP7)

| Metric | Paper | Reproduction |
| --- | --- | --- |
| Flow | OpenROAD + ASAP7 | ORFS b23706a6 (May 2026, asap7 RVT) + Yosys 0.71 + OpenROAD 26Q2 |
| Clock target | 1.48 GHz achieved | SDC target 676 ps (= 1.479 GHz); achieved freq _pending_ final STA |
| Area (ex-cache), post-synth cell area | — | 2,082 µm² |
| Area (ex-cache), final P&R | 2809 µm² | _pending_ (floorplan→finish running) |
| GDSII | produced | _pending_ |

Note: VerCore's cache/memory model is testbench-side by construction
(`rtl/cache_model.v` is outside the `vercore` module), so synthesizing
`vercore` yields the paper's ex-cache area metric directly.

## Reproduction notes (deltas vs paper)

- The paper's agent ran ~12 h autonomously; this reproduction is scripted and
  interactive but follows the same pipeline: verbatim spec → design proposal →
  RTL → Spike-cycle-exact verification → MD5/CoreMark → PPA.
- One RTL bug (shift-amount mux) and one C UB bug (MD5 length padding) were
  found and fixed by the verification harness — the same class of issues the
  paper reports the agent catching via its review/test loop.
- Physical-design toolchain pairing (deliberate, for paper fidelity):
  the paper (arXiv 2603.08716, March 2026) used early-2026 OpenROAD. The
  reproduction uses **ORFS @ b23706a6 (2026-05-19)** — a worktree of the
  master clone at `/root/ORFS-may` — paired with the **prebuilt OpenROAD
  26Q2-1164-g08f67ee5ec** (VaultLink deb, built 2026-05-14). This is a
  CI-tested pair contemporary with the paper's tooling era. Yosys is built
  from master (0.71+) because May-ORFS uses `read_verilog -defer -sv`,
  newer than apt's 0.33; ORFS needs no yosys beyond that.
- First attempt used ORFS *master* (Dec 2026) with the same prebuilt
  OpenROAD and was abandoned: master targets the Nov-2026 OpenROAD (Bazel-
  only build system; CMake removed 2026-11-01) and produced a chain of API
  skews (`write_liberty_binary`, `repair_timing -phases PARALLEL_EVAL`,
  `check_placement -fixed/-placeable`, required `estimate_parasitics
  -placement|-global_routing` flags, missing `grt::design_is_placed` /
  `est::parasitics_source`). A data-driven compat scan
  (`tools/scan_openroad_compat.sh`, `tools/chk_or_cmds.sh`) quantified the
  gaps; switching to the contemporary ORFS commit removed the need for any
  flow patching. The May-2026 run needs **zero modifications** to ORFS.
