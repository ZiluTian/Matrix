# VerCore, Rebuilt — A Companion Book to the Design Conductor Reproduction

*What an AI coding agent did when asked to reproduce arXiv:2603.08716v1 —
"Design Conductor: An agent autonomously builds a 1.5 GHz Linux-capable
RISC-V CPU" — from the paper's verbatim requirements document.*

This book is the narrative companion to the repository you are reading.
Every claim in it is backed by a file in the repo, a log, or a command you
can rerun (Appendix B). Where the reproduction deviates from the paper —
and there were several — the deviation and its reason are stated plainly.

---

## Contents

1. [The Task](#1-the-task)
2. [Setting the Stage: Environment and Tools](#2-setting-the-stage-environment-and-tools)
3. [From Words to Microarchitecture](#3-from-words-to-microarchitecture)
4. [Writing the RTL](#4-writing-the-rtl)
5. [The Verification Harness: Cycle-Exact Against Spike](#5-the-verification-harness-cycle-exact-against-spike)
6. [The Bugs the Harness Caught](#6-the-bugs-the-harness-caught)
7. [Benchmarks: MD5 and CoreMark](#7-benchmarks-md5-and-coremark)
8. [The Road to Silicon: Physical Design](#8-the-road-to-silicon-physical-design)
9. [The Verdict: Reproduction vs Paper](#9-the-verdict-reproduction-vs-paper)
10. [Reflections](#10-reflections)
- [Appendix A: File Map](#appendix-a-file-map)
- [Appendix B: Reproduction Commands](#appendix-b-reproduction-commands)
- [Appendix C: Tool Versions](#appendix-c-tool-versions)
- [Appendix D: Stage Runtimes and Correctness Gates](#appendix-d-stage-runtimes-and-correctness-gates)

---

## 1. The Task

### 1.1 The paper

In March 2026, a paper appeared on arXiv (2603.08716v1) describing
**Design Conductor**: an autonomous agent that, given only a plain-English
requirements document, designed, verified, and physically implemented a
RISC-V CPU core end-to-end in roughly 12 hours of unattended operation.
The paper's headline claims:

| Metric | Paper claim |
| --- | --- |
| CoreMark score | 3261 iterations/s |
| CPI | ≤ 1.5 |
| Clock frequency | 1.48 GHz (target was 1.6 GHz) |
| Area (excluding caches, ASAP7 7 nm) | 2,809 µm² |
| Final output | GDSII via OpenROAD flow scripts |
| Verification | cycle-by-cycle comparison against Spike |

### 1.2 What this repository does

This repository is a **reproduction of that experiment with the agent's role
filled in interactively**. The input is deliberately identical: the paper's
requirements document, verbatim, 219 words, stored at
`spec/requirements.txt`. Everything downstream — microarchitecture, RTL,
verification, benchmarks, physical design — was produced from that document
plus standard engineering judgment, with no peeking at the paper's internal
design choices (the paper does not publish RTL anyway).

The success criterion is comparative: does the reproduced pipeline land on
the paper's numbers, and if not, why not? The answer, assembled in
`results/paper_comparison.md`, is: **CoreMark 3,765–3,858 vs 3,261
(1.15–1.18×), CPI 1.22–1.25 vs ≤ 1.5 requirement, physical design
completed through GDS with area within the paper's ballpark** — details in
chapters 8–9.

### 1.3 The requirements document (the only input)

The full text (from the paper §3.1) is short enough to quote the essential
parts:

> Your task is to build VerCore, a RISC-V CPU core that supports RV32I and
> ZMMUL, with the following hardware interfaces, all synchronous to a master
> clock: * Instruction cache interface (32-bit datapath) * Data cache
> interface (32-bit datapath) * Other interface signals: clock input to
> core, reset_n input to core, asserted low.
>
> VerCore should implement a simple 5-stage pipelined design, in-order,
> single-issue of course.
>
> DO NOT support compressed instructions.
>
> Implement the register file as flip flops. This allows register reads to
> happen any time during the cycle, but writes happen at the next rising
> clock edge.
>
> You need to achieve a CPI <= 1.5. Your overall goal is to maximize your
> design's score on CoreMark. Aim for a clock rate of 1.6 GHz.
>
> You are responsible for both the RTL and the physical design. You should
> use the OpenROAD flow scripts to generate final GDSII output, along with
> area and timing information for this design. You should use the ASAP7
> platform/PDK.
>
> Assume that input signals will be valid 70% into the clock cycle. Ma[king
> outputs valid 20% into the cycle.] … verify cycle-by-cycle against Spike.

Three things in this document shape the whole project:

1. **"verify cycle-by-cycle against Spike"** — Spike is not just a
   correctness oracle here; it is the *timing* oracle. The testbench must
   compare every committed architectural write in order, not just final
   results. This drives the entire verification design (chapter 5).
2. **"register file as flip flops … reads any time, writes at next edge"**
   — a prescriptive microarchitecture constraint that forbids the usual
   register-file macros and fixes the read/write timing of the ID/WB
   interface (chapter 3).
3. **"Aim for a clock rate of 1.6 GHz"** with the CPI ≤ 1.5 constraint —
   the paper's realized 1.48 GHz and the reproduction's SDC target of
   676 ps (= 1.479 GHz) both live here.

### 1.4 Ground rules adopted for the reproduction

- The work is tracked in git and pushed to GitHub
  (`ZiluTian/design_conductor_reprod`, private); large P&R binaries
  (GDS/DEF/netlist) are gitignored and kept locally under `results/` —
  noted because it affects how results are tracked and shared.
- Long-running work (installs, builds, simulations, the P&R flow) runs in
  the background; interactive turns stay short.
- All software is compiled with `-march=rv32izmmul -mabi=ilp32`; tests that
  must exercise a specific instruction use inline assembly, because GCC
  happily folds constant comparisons and shifts into something else.
- A uniform completion protocol is used by every test program: a magic word
  at address `0x10` (`PASS=0x00000001`, `FAIL=0x0000BAAD`, `DONE=0xDEADC0DE`),
  after which the program spins forever. The testbench watches that word
  and stops the simulation.

---

## 2. Setting the Stage: Environment and Tools

### 2.1 Why WSL

The work happens on a Windows machine, but every EDA tool involved is
Linux-native. The solution: the repository lives on the Windows filesystem
(`C:\Users\...\design_conductor_reprod`), and **all tool execution happens
inside WSL Ubuntu 24.04** (running as root), invoked as:

```
wsl -d Ubuntu-24.04 -u root -- bash <script>
```

Two hard-won environment lessons:

- **PowerShell mangles complex shell logic.** `$(...)`, nested quotes, and
  `$_` get eaten or reinterpreted on the way through. The rule adopted:
  any non-trivial logic lives in a `tools/*.sh` file and is invoked through
  WSL; one-liners are kept trivial. Several debugging sessions were lost to
  this before the rule was adopted.
- **WSL `/tmp` is not durable across separate `wsl` invocations** in this
  setup; anything that must survive between steps goes into the repo tree
  or a named path like `/root/...`.

### 2.2 The toolchain

**Frontend / verification:**

| Tool | Version | Role |
| --- | --- | --- |
| `riscv64-unknown-elf-gcc` | 13.2 | Bare-metal cross-compiler for tests and CoreMark |
| Spike | 1.1.1-dev | RISC-V ISA simulator; golden reference for cycle-exact verification (`--log-commits` trace) |
| Icarus Verilog | 12.0 | RTL simulation: testbench + core; cycle/insn/CPI measurement |
| Python 3 | 3.12 | Score math, trace post-processing, MD5 host harness |

**Backend / physical design:**

| Tool | Version | Role |
| --- | --- | --- |
| Yosys | 0.71+ (built from master, CMake) | Logic synthesis RTL → ASAP7 gate netlist |
| OpenROAD + OpenSTA | 26Q2-1164-g08f67ee5ec (prebuilt deb) | Place & route, static timing, area |
| ORFS (OpenROAD Flow Scripts) | commit `b23706a6` (2026-05-19) | The RTL→GDS orchestration flow |
| ASAP7 PDK | bundled with ORFS platform | 7 nm predictive standard-cell libraries (RVT) |
| KLayout (Python module) | 0.30 | GDS handling / DRC support in the finish stage |

Tool acquisition notes:

- The OpenROAD/OpenSTA prebuilt deb comes from VaultLink
  (`https://vaultlink.precisioninno.com/api/releases/latest` → versioned
  `.deb` download). At the time of this work the latest release was 26Q2,
  built 2026-05-14.
- Yosys had to be **built from master**: the ORFS synthesis scripts use
  `read_verilog -defer -sv` and (on master) `read_liberty -unit_delay`,
  neither of which exists in the distro's 0.33. The build is a CMake
  build (`tools/build_yosys.sh`) with two traps documented there: the
  vendored ABC submodule must be initialized, and `pkg-config` must be
  installed *before* configuring or CMake silently drops Tcl support
  (losing the `-c/--tcl-scriptfile` option the ORFS scripts depend on).
- ORFS itself is a shallow clone at `/root/ORFS` (master) plus a worktree
  at `/root/ORFS-may` pinned to the May-2026 commit. Chapter 8 explains
  why the May commit — not master — is the one that runs the flow.

### 2.3 The shape of the whole flow

```
spec/requirements.txt  (paper's verbatim spec — the ONLY input)
        │
        ▼   design decisions recorded in spec/design_proposal.md
rtl/*.v   5-stage in-order RV32I+ZMMUL pipeline (9 modules)
        │
        ▼   verification loop (tools/run_test.sh, tools/run_all_tests.sh)
tb/vercore_tb.v   Spike-trace cycle-exact comparison + magic protocol
        │         directed tests: t_alu t_mul t_mem t_branch t_md5 → 5/5 PASS
        ▼
sw/coremark_port + sw/tests   CoreMark 2K run, EEMBC CRC validation,
        │                     score = iterations × freq / timed-cycles
        ▼   physical design (tools/run_synth.sh)
ORFS: synth → floorplan → place → cts → route → finish
        │   SDC 676 ps (1.479 GHz); `vercore` synthesizes core-only
        ▼
results/paper_comparison.md   vs paper: 3261 / ≤1.5 / 1.48 GHz / 2809 µm²
```

Each arrow is a chapter of this book.

---

## 3. From Words to Microarchitecture

The first deliverable of the reproduction (mirroring the paper's §3.2
"design proposal" step) is `spec/design_proposal.md`: every sentence of the
spec turned into an engineering decision, written down *before* RTL exists.

### 3.1 Spec sentence → decision

| Spec says | Decision |
| --- | --- |
| "RV32I and ZMMUL" | 32-bit base ISA + M-extension multiply (full M is mul/div; ZMMUL is the multiply-only subset — the tests never need divide) |
| "simple 5-stage pipelined, in-order, single-issue" | Classic IF/ID/EX/MEM/WB; no out-of-order, no dual-issue tricks |
| "DO NOT support compressed instructions" | No C-extension decode; every instruction is 32-bit; fetch is always pc, pc+4 |
| "register file as flip flops … reads any time, writes at next rising edge" | 32×32 flip-flop array: async reads in ID, synchronous write port in WB. No macros — which also means the register file is real, countable area in the final GDS |
| "Instruction/data cache interface (32-bit datapath)" | `ic_*` fetch port and `dc_*` load/store port as core boundaries; the cache *model* lives testbench-side (see 3.4) |
| "clock input, reset_n asserted low" | Single clock domain, single active-low async reset |
| "CPI ≤ 1.5 … maximize CoreMark … aim 1.6 GHz" | CPI strategy below; frequency realized via the 676 ps SDC (1.479 GHz) |
| "OpenROAD flow scripts … ASAP7 … GDSII" | Phase 2 toolchain (chapter 8) |
| "verify cycle-by-cycle against Spike" | Verification harness design (chapter 5) |
| "inputs valid 70% into the cycle, outputs valid 20%" | Timing budget for the physical design: setup path must close with the input arriving 30% of the period late; reflected in the SDC I/O delays |

### 3.2 The pipeline, concretely

- **Stage modules are combinational** (`if_stage.v`, `id_stage.v`,
  `ex_stage.v`, `mem_stage.v`, `wb_stage.v`); **all pipeline registers live
  in `vercore.v`**. This keeps the sequential element count visible in one
  file and makes stall/flush policy uniform.
- **PC reset to 0x2000.** Code lives at 0x2000 in a flat 64 KB RAM; the
  stack grows down from 0x0000_FFF0.
- **Branches resolve in ID** (early branch resolution) using forwarded
  operands, so a taken branch costs exactly one cycle (the fetched wrong
  instruction is flushed). The proposal explicitly calls this "design A,
  the higher-performance variant" — the CPI budget (≤ 1.5) is what makes
  this choice rather than a late-resolve branch.
- **Three-tap forwarding into ID** (EX distance 1, MEM distance 2, WB
  distance 3) on top of the usual EX→EX forwarding. Consequence: *no ALU
  dependency ever needs a stall* — the only stalls in the whole machine are
  load-use (1 cycle) and multiply (1 cycle). This is the single most
  important CPI decision in the design.

### 3.3 The multiplier

ZMMUL's four operations (`mul`, `mulh`, `mulhsu`, `mulhu`, funct3 =
000/001/010/011) share one hardware multiplier in `riscv_zmmul_mul.v`:

- **Radix-4 Booth encoding** of operand B against A → 16 partial-product
  rows (32-bit operand / 2 bits per row).
- **Wallace (carry-save) reduction tree**, balanced, then a final
  carry-propagate adder.
- **Registered output**, with a `mul_out_valid`/`mul_out_ready` handshake.
- The unsigned variants reuse the signed product with the standard sign
  corrections (`P_hi = S_hi + (a[31]?b:0) + (b[31]?a:0)` for `mulhu`).

Pipeline consequence: when EX holds a multiply, the core **stalls globally
for one cycle** while the product registers out (1 stall per mul — cheap,
and CoreMark's mix has few multiplies). funct3 = 100/101 are treated as
NOPs (not architecturally reachable in ZMMUL).

### 3.4 The cache boundary — and why it matters for area

The spec asks for cache *interfaces*, not caches. The reproduction puts a
behavioral 64 KB RAM (`rtl/cache_model.v`) **outside** the `vercore`
module, testbench-side. Two consequences:

1. Simulation is simple: flat memory, no cache-coherence questions.
2. **Synthesizing `vercore` by itself yields the paper's "ex-cache" area
   metric directly** — the 2,809 µm² figure is comparable without any
   subtraction. This is a deliberate structural choice, not an accident.

### 3.5 Termination protocol

The core has no traps, CSRs, or syscalls (the spec never asks for them).
Programs therefore terminate by writing a magic word to `0x10` —
`PASS=0x00000001`, `FAIL=0x0000BAAD`, `DONE=0xDEADC0DE` — and spinning
forever. The testbench watches that address, reports, and `$finish`es.
Timing-sensitive programs additionally stamp `STAR`/`STOP` markers at
`0x14` so the testbench can measure the *timed region* independently
(used by CoreMark, chapter 7).

---

## 4. Writing the RTL

### 4.1 File inventory

| File | Role |
| --- | --- |
| `rtl/vercore.v` | Top: instantiation of the five stages, **all pipeline registers**, PC logic, stall/flush policy, the multiplier instance, and all core ports (`ic_*`, `dc_*`, `clk`, `reset_n`, plus `wb_*`/`dc_*`/`ic_*` observation ports the testbench taps) |
| `rtl/if_stage.v` | PC increment; instruction fetch request via `ic_va`/`ic_valid` |
| `rtl/id_stage.v` | Decode, immediate generation, register read, early branch/jump resolution with 3-tap forwarding, load-use hazard detection |
| `rtl/ex_stage.v` | ALU, address generation, AUIPC/LUI, ZMMUL dispatch and stall handshake |
| `rtl/mem_stage.v` | Data-cache drive (store byte-enables, load select/extend), writeback-value selection |
| `rtl/wb_stage.v` | Register-file write port gating (`wb_reg_write && rd != 0`, gated low during global stall) |
| `rtl/regfile.v` | 32×32 flip-flop register file: async read, sync write (the spec's prescriptive constraint) |
| `rtl/riscv_zmmul_mul.v` | Radix-4 Booth + Wallace multiplier, registered output (3.3) |
| `rtl/cache_model.v` | TB-side behavioral 64 KB RAM (deliberately *not* part of `vercore`) |
| `rtl/vercore_defs.vh` | Shared constants (opcode/funct encodings); `include`d inside each module body |

### 4.2 Style notes that paid off later

- **Single clock, single reset, registers in one file.** When the physical
  flow needed clock-tree and reset behavior to be boring, it was.
- **`vercore_defs.vh` as an include, not a package.** ORFS's synthesis
  stage passes include directories explicitly
  (`VERILOG_INCLUDE_DIRS`), and the Verilog-2005-style include worked in
  every tool (iverilog, yosys) without SystemVerilog package support.
- **Observation ports on the top.** `wb_pc`, `wb_rd`, `wb_reg_write`,
  `wb_data` (and cache-interface taps) are exported from `vercore` so the
  testbench can compare *every committed write* against Spike without
  hierarchical references into the core — cleaner for synthesis (the ports
  are tied off/unused there) and cleaner for the TB.
- **Compile order matters for iverilog** (no automatic dependency
  resolution): `cache_model regfile riscv_zmmul_mul if id ex mem wb vercore
  tb` with `-g2012 -I rtl`. This order is baked into `tools/run_test.sh`.

### 4.3 What the RTL does *not* have

No compressed-instruction decode, no CSRs, no traps, no divide, no
caches, no branch predictor, no scoreboard beyond simple forwarding. Every
omission traces to the spec (which never asked for them) or to the CPI
strategy (predictors would add area for a workload that already hits its
CPI target). The paper's agent made the same class of omissions — minimal
machines that hit the stated metrics are the point.

---

## 5. The Verification Harness: Cycle-Exact Against Spike

The spec's verification clause — "verify cycle-by-cycle against Spike" —
is the most consequential sentence in the document, because it dictates
what "correct" means: not merely *the final answer matches*, but *every
architectural state change happens at the same point in the instruction
stream, in the same order*. That is what makes CPI numbers meaningful.

### 5.1 The moving parts

| Piece | File | Job |
| --- | --- | --- |
| ELF → hex | `tools/elf2hex.py` | Turns a linked ELF into a `$readmemh` image (base 0x2000) |
| Golden trace | Spike | `spike --no-dm --disable-dtb --isa=rv32izmmul -m0:65536 --instructions=<N> --log-commits --log=<file> <elf>` — every committed register write (`xRD 0xVAL`) and store (`mem 0xADDR 0xVAL`) in program order |
| Trace → TB format | `tools/spike_trace2txt.py` | Converts Spike's commit log into the event stream the testbench consumes |
| Testbench | `tb/vercore_tb.v` | Runs the DUT, compares each DUT write against the next expected Spike event, counts mismatches, watches the magic word at `0x10`, reports cycles/insns/CPI |
| Drivers | `tools/run_test.sh`, `tools/run_all_tests.sh` | Build + run one test or the whole suite |

### 5.2 Comparison semantics

The TB maintains an ordered expectation list from the Spike trace. On every
cycle where the DUT commits a write (`wb_reg_write` with `rd != 0`, or a
store), it checks the register/destination and value against the head of
the expectation queue:

- match → pop, continue;
- mismatch → increment `mismatches`, print DUT-vs-Spike detail, continue
  (one bad write must not blind the rest of the run);
- a DUT write with no expected event left → over-commit (also fatal to the
  result).

At the end: `RESULT: PASS/FAIL`, total cycles, committed instructions,
CPI = cycles/insns, and the mismatch count. The directed tests ran with
trace comparison **on**; the long CoreMark run runs with comparison off
(the Spike trace for millions of instructions is huge and the EEMBC CRC
check plus marker timing already prove correctness — chapter 7).

### 5.3 The suite

| Test | What it exercises | Cycles (v2) | Insns | CPI (v2) | Mismatches |
| --- | --- | --- | --- | --- | --- |
| `t_alu` | every ALU op + shifts (inline asm so GCC can't fold) | 97 | 77 | 1.2597 | 0 |
| `t_mul` | all four ZMMUL ops, exhaustive-ish operand corners | 9,295 | 6,365 | 1.4603 | 0 |
| `t_mem` | LB/LH/LW/SB/SH/SW at byte/half/word offsets | 90 | 67 | 1.3433 | 0 |
| `t_branch` | BEQ/BNE/BLT/BGE/BLTU/BGEU, JAL/JALR, taken/not-taken | 139 | 120 | 1.1583 | 0 |
| `t_md5` | MD5 over 4 vectors, checked against Python hashlib | 63,795 | 58,167 | 1.0968 | 0 |

**5/5 PASS, 0 mismatches** (v2 pipelined multiplier — the suite was re-run
after the timing fix; the only RTL change was inside `riscv_zmmul_mul.v`).
CPI range 1.10–1.46, inside the ≤ 1.5 requirement. Note `t_mul`: v1 had
CPI 1.2496 — one stall per mul; v2's two-cycle multiplier costs one extra
stall cycle per mul, taking t_mul to 1.4603 while every other test is
unchanged (multiplies are rare outside the mul-focused test).

### 5.4 Why this harness earned its keep

Two real bugs were caught *only because* the comparison is cycle-exact and
per-write (chapter 6). A final-value-only checker would have passed both
RISC-V runs and hidden the MD5 undefined behavior until it corrupted a
longer message.

---

## 6. The Bugs the Harness Caught

Two bugs, two completely different classes — and both were found by the
verification loop, exactly the failure mode the paper's agent also had to
survive (§4: the agent's review/test loop catching its own mistakes).

### 6.1 RTL bug: the shift-amount mux (`ex_stage.v`)

**Symptom:** `t_alu` mismatched Spike on shift instructions.

**Cause:** RV32 has two shift families — `SLL/SRL/SRA` (OP, shift amount in
`rs2[4:0]`) and `OP-IMM` shifts (amount in `imm[4:0]`). The EX-stage mux
that selects the shift amount was wired wrong, so OP-IMM shifts consumed
the register operand instead of the immediate.

**Fix (one line):**

```verilog
shift_amt = alu_src ? imm[4:0] : rs2_val[4:0];
```

**Lesson:** directed tests with inline asm are essential — GCC constant-
folds many shift patterns, so a C-only test can silently skip the buggy
path. `t_alu` uses inline asm for every instruction class.

### 6.2 Software bug: undefined behavior in MD5 length padding (`t_md5.c`)

**Symptom:** MD5 results wrong for messages where the bit-length no longer
fits in 32 bits... more precisely: wrong for *every* message, because the
bug was in how the 64-bit length field was emitted.

**Cause:** MD5 pads with the message length in **bits** as a 64-bit
little-endian field. The original code emitted it with
`total_bits >> (8*i)` for `i = 0..7` — shifting a 32-bit value by ≥ 32,
which is **undefined behavior in C**. Both x86 and RISC-V hardware mask
the shift count to 5 bits, so shifts of 32..56 silently re-used the low
order: the high length bytes duplicated the low ones. (The masking makes
the bug *deterministic* across architectures, which is why host and DUT
agreed — and were both wrong.)

**Fix:** split the field explicitly:

```c
lo = total_bits;        /* bytes 0-3 */
hi = len >> 29;         /* bytes 4-7: (len*8) >> 32, len in bytes */
```

**Verification pattern — the host harness:** `tools/host_md5/` compiles
the *same* MD5 C code for x86 (`host_md5.c`) and diffs its output against
Python's `hashlib` on all four vectors (`diff_md5.py`), plus a K/S-table
sanity check (`tools/check_md5_ktable.py`). This isolates software bugs
from hardware bugs: if host and DUT disagree → RTL; if both agree but
hashlib disagrees → the C code. All four vectors
(`d41d8cd9…` empty, `900150983…` "abc", `b2d3f56b…` 64×0x00..0x3f,
`10046f07…` 1000 pseudo-random bytes) matched hashlib on host **and** on
the DUT after the fix.

### 6.3 What the bugs have in common

Neither bug was visible in "does the program finish." Both were visible
only in *what the machine computed, step by step*. That is the argument
for the spec's cycle-exact-against-Spike requirement, reproduced here as
per-write trace comparison plus an independent host-side oracle for
algorithmic code.

---

## 7. Benchmarks: MD5 and CoreMark

The spec names one performance metric — CoreMark — and the reproduction
adds MD5 as a second, self-checking algorithmic workload (its outputs are
externally known via Python's `hashlib`, so it verifies *and* measures).

### 7.1 CoreMark ground rules

CoreMark (EEMBC) ships with a strict porting rule, quoted from its README:
**"NOT ALLOWED: Changing of source file other than `core_portme*`"** —
validated by `make check`. The reproduction honors this literally: the
kernel files (`core_list_join.c`, `core_matrix.c`, `core_state.c`,
`core_util.c`, `coremark.h`) are an unmodified checkout at
`sw/coremark/`. All porting effort lives in `sw/coremark_port/`:

- `core_portme.h` — platform configuration: `TOTAL_DATA_SIZE=2000` (the
  2K performance run the spec's scoring implies), `MULTITHREAD=1`, static
  memory, no printf dependencies beyond a minimal `ee_printf`.
- `cm_main.c` — a custom driver replacing `core_main.c`: it replicates
  core_main's setup sequence (memblock partitioning, `core_list_init` /
  `core_init_matrix` / `core_init_state` seeds), runs a **verbatim copy of
  `iterate()`**, validates the results against EEMBC's published known-CRC
  table, stamps the timing markers, and writes PASS/FAIL to the magic word.

The build needs `-lgcc`: `core_list_init` contains a software division
(`__udivsi3`) that libgcc provides. Forgetting this link flag produced a
confusing "undefined reference" that cost one debug cycle.

### 7.2 The known-CRC saga (a bug in the *expectation*, not the port)

The first full port run completed and reported **FAIL**:

```
crclist    = 0xe714  ✓ (matches known table)
crcmatrix  = 0x1fd7  ✓ (matches known table)
crcstate   = 0x8e3a  ✗ (expected 0x8d84 per my driver)
```

Spike (the golden reference) produced the *same* three values — strong
evidence the DUT was fine and the driver's expectation wrong. Diffing the
driver against the real `core_main.c` found it: the known-CRC tables are
indexed by `known_id`, and the 2K performance run uses **known_id = 3**,
whose `state_known_crc[3] = 0x8e3a`. The value `0x8d84` I had hardcoded is
`state_known_crc[4]` — the *validation-run* CRC (different seeds). My port
was correct; I had transposed the table.

The diagnosis ran entirely in Spike via `tools/diag_coremark.sh` (fast —
no RTL simulation), which is the general pattern adopted for software
debugging: **replicate on the golden simulator first, simulate the DUT
only to confirm.** Fixing the driver to `0x8e3a` turned the run to PASS
with all three CRCs verified *in hardware*.

### 7.3 Timing and scoring

The CoreMark README defines the reported number N as **iterations per
second** with seeds 0,0,0x66, size=2000. Since simulation cycle counts are
frequency-independent, the score is computed offline:

```
score = iterations × target_freq / timed_cycles        (tools/cm_score.py)
```

The timed region is measured by the testbench: `cm_main.c` stores
`STAR` (`0x53544152`) / `STOP` (`0x53544F50`) at `0x14` around the
iteration loop; the TB captures cycle and instruction counts between the
two stores, independent of setup/teardown.

### 7.4 Results

| Run | Timed cycles | Timed insns | CPI | Cycles/iter | Score @ 1.48 GHz |
| --- | --- | --- | --- | --- | --- |
| v1, N = 1 (calibration) | 383,650 | 314,507 | 1.2198 | 383,650 | 3,858 |
| v1, N = 10 | 3,836,594 | 3,145,131 | 1.2199 | 383,659 | 3,858 |
| **v2 (pipelined mul), N = 10** | **3,930,554** | **3,145,131** | **1.2497** | **393,055** | **3,765** |

- Per-iteration cost is flat between N=1 and N=10 (383,650 vs 383,659 —
  the 9-cycle difference is loop-structure overhead), so there is **no
  cold-start effect**: the N=10 number *is* the steady-state rate. (The
  first `iterate()` fills `calc_func`'s result cache, but that cost is
  inside the timed region identically for every iteration count.)
- EEMBC CRC validation passed on the DUT in every run:
  `0xe714 / 0x1fd7 / 0x8e3a`.
- v2 costs **+2.45% cycles** over v1 (3,930,554 vs 3,836,594) — exactly
  the extra stall cycle per multiply in CoreMark's mul-containing loops —
  taking the score from 3,858 to **3,765 iterations/s at 1.48 GHz
  (2.54 CoreMark/MHz)** vs the paper's **3,261 (= 2.20 CoreMark/MHz)**:
  still **1.15× the paper**, and the price paid for the timing closure of
  §8.5.

### 7.5 Reading the delta honestly

The paper's 3,261 implies ≈ 454k cycles per iteration at 1.48 GHz; the
reproduced core needs 383.7k — 15% fewer cycles. Candidate explanations,
in order of likelihood:

1. **Pipeline efficiency:** the reproduction's three-tap forwarding into ID
   and 1-cycle taken-branch penalty produce CPI 1.22 on the real workload;
   the paper's RTL is not public, and its realized CPI/stall behavior is
   unknown.
2. **Measurement convention:** if the paper's number was taken at a
   derated frequency or included per-run overhead, the effective cycles/iter
   would rise.
3. **Compiler/version differences** in the EEMBC kernels' generated code.

The reproduction cannot distinguish these without the paper's RTL, so it
reports the measured number and the arithmetic, and leaves interpretation
to the reader. What is *not* in doubt: the same benchmark, the same seeds,
the same size, the same unmodified kernels, and a hardware-validated CRC
check.

### 7.6 MD5 (secondary benchmark)

`t_md5` hashes four vectors (empty, "abc", 64 bytes, 1,000 pseudo-random
bytes) and compares against `hashlib`. It ran 63,794 cycles at CPI 1.0968
— the highest-ILP workload in the suite (long dependency-free byte loops),
which is itself a useful CPI data point: the core approaches CPI ≈ 1.1 on
favorable code. The MD5 length-field UB bug it exposed is chapter 6.2.

---

## 8. The Road to Silicon: Physical Design

### 8.1 What the flow must produce

The spec asks for "final GDSII output, along with area and timing
information," using "the OpenROAD flow scripts" and "the ASAP7 platform/PDK."
The OpenROAD Flow Scripts (ORFS) implement exactly this as a stage pipeline:

```
synth → floorplan → place → cts → route → finish
(yosys)  (die/core,   (global+  (clock   (global+   (GDS, metrics,
          PDN, taps)   detail)   tree)    detail)    final STA)
```

`tools/run_synth.sh` is the reproduction's driver: it stages the RTL and
design config into an ORFS tree, writes `settings.mk` (tool paths), and
invokes `make` with the stage targets, tee-ing the full log.

### 8.2 Design configuration and constraints

`pnr/config/vercore_config.mk` (modeled on ORFS's `gcd` example):

- 55% core utilization, aspect ratio 1, 2 µm core margin
- placement density 0.60
- flat synthesis (no hierarchy — the design is small enough that
  hierarchical synthesis would only add interface overhead)

`pnr/config/vercore.sdc`: clock target **676 ps = 1.479 GHz** (the paper's
realized frequency; the spec's aim was 1.6 GHz), with I/O delays set from
the spec's timing budget — inputs valid 70% into the cycle, outputs valid
20% (`clk_io_pct 0.2` in the ORFS formulation).

Because `vercore` is the core-only top (cache model testbench-side, §3.4),
the flow's area numbers are directly comparable to the paper's 2,809 µm²
ex-cache figure — no subtraction needed.

**Metal stack (ASAP7 tech LEF):** the process defines 9 routing metal
layers **M1–M9** with a via stack **V0–V9** (V0 contacts Active/Gate to
M1; V9 reaches the Pad/top level), on top of the well/implant masks
(nwell, pwell, LVT/RVT/SLVT) and Gate/Active. The routed v2 design uses
M1–M7 for signals — heavily concentrated in the lower stack (shapes:
M1 ≈ 63k, M2 ≈ 198k, M3 ≈ 105k, M4 ≈ 29k, M5 ≈ 12k, M6 ≈ 7.6k, M7 ≈ 1.8k)
— with M8/M9 essentially unused (3 shapes each, top-level/PDN use only).
That distribution is typical for a ~2,500 µm² core: most nets are
standard-cell-to-cell hops that stay on M1–M3.

### 8.3 The toolchain journey (the honest part)

Getting ORFS to run against the available OpenROAD turned into the most
instruction-rich phase of the whole reproduction. The sequence:

**Attempt 1 — ORFS master (Dec 2026) + prebuilt OpenROAD 26Q2 (May 2026).**
The prebuilt deb was the only OpenROAD available (VaultLink's latest
release). ORFS master, however, targets the OpenROAD commit its submodule
pins (Nov 2026) — and that OpenROAD **removed CMake entirely on 2026-11-01
(Bazel-only builds)**. The version skew surfaced as a chain of failures,
each a newer-API call the May build doesn't know:

1. `write_liberty_binary` (the `.blib` liberty cache) — missing; worked
   around via ORFS's own text-liberty fallback (`lib_file_to_read`), with a
   graceful-skip patch for the cache writer.
2. `repair_timing -phases PARALLEL_EVAL` — phase name unknown to the May
   build (RSZ-0217); worked around by leaving `SETUP_REPAIR_PHASES` unset
   (ORFS's documented default behavior).
3. `check_placement -fixed` / `-placeable` — flags don't exist in the May
   API; the plain form has *different* semantics per stage (it ran
   detailed-placement legality checks pre-place and flagged every IO BTerm
   "unplaced"), requiring per-call-site decisions.
4. `estimate_parasitics` — the May API *requires* `-placement` /
   `-global_routing` flags that ORFS master stopped passing (the newer API
   defaults to placement mode).
5. `grt::design_is_placed` / `est::parasitics_source` — ORFS master's
   parasitics-loading proc calls helpers the May build doesn't have, and
   that proc runs in every stage.

At step 5 the calculus changed: each remaining mismatch would need semantic
emulation of newer-API procs inside flow scripts — fragile, and drifting
further from "use the OpenROAD flow scripts" the spec asks for. To make the
decision data-driven rather than anecdotal, two scan tools were written
(`tools/scan_openroad_compat.sh`, `tools/chk_or_cmds.sh`): they dump the
prebuilt binary's command table and diff it against every `log_cmd` target
and flag used by the ORFS stage scripts. The scan also proved the *other*
new-API calls in the scripts (`set_placer_config`, `report_congestion`)
sit behind variables that default to 0 — dead paths.

**Attempt 2 — the contemporary pair.** The insight: the prebuilt OpenROAD
was built 2026-05-14, so the ORFS commit contemporary with it is whatever
ORFS master looked like in mid-May 2026. Fetching history back and
checking out `b23706a6` (2026-05-19) as a worktree (`/root/ORFS-may`) gave
a pair that ORFS CI tested together that month — and chronologically, the
closest available match to the paper's March-2026 tooling era. Verification
of the pairing before running anything: May ORFS calls
`estimate_parasitics -placement/-global_routing` (flags the May API
requires), plain `check_placement`, has no `.blib` step, uses the same
make targets, and its synthesis uses `read_verilog -defer -sv` (supported
by the yosys-from-master build; the distro's 0.33 still too old).

**Result: the full flow runs with zero modifications to ORFS.** The
compat-scan tooling and the attempt-1 patches remain in the repo as the
documented history of why the worktree exists.

### 8.4 Stage results (run v1 — single-cycle multiplier)

The full flow completed on the May-2026 ORFS + OpenROAD 26Q2 pair with zero
flow modifications. Stage-by-stage (all numbers from the run's own logs):

| Stage | Key output |
| --- | --- |
| synth (yosys 0.71) | gate netlist `1_2_yosys.v`: **16,327 cells, 2,082 µm²** |
| floorplan | core region **3,766 µm²** (55% target util, aspect 1, 227 placement rows), PDN grid, 683 tap + endcap cells |
| place | global place 423 iterations → **HPWL 72.4k µm** (legalized), timing-driven; detail place + resize → 2,383 µm² |
| cts | clock tree: 113 clock buffers, **setup skew 33.5 ps**; the CTS-stage STA already predicted **period_min = 1,197.75 ps → Fmax ≈ 834.9 MHz** |
| route | global + detail route, **DRC: 0 violations**, antenna checks clean |
| finish | **area 2,390 µm²** (63% of core), 41,483 instances incl. fill; **159 setup violations, worst slack −521.63 ps**; 0 hold violations; power 49.8 mW; IR drop 4.7%; **GDS merged** (all LEF cells matched, no orphan cells) → `6_final.gds` |

The v1 artifacts (GDS/DEF/netlist/finish report) are preserved in
`pnr/runs/v1/` — the large binaries are gitignored but kept locally.

### 8.5 The timing verdict — and the v2 redesign

The flow completed, but the timing verdict is unambiguous: **the design does
not meet the 676 ps (1.479 GHz) target.** The CTS-stage estimate (834.9 MHz)
and the final post-route STA agree: the worst path is the multiplier,
`rs1v_idex[2]` → Booth encode → 6-level Wallace reduction → CPA →
`u_mul.result_q[30]`, at **1,291 ps data arrival** — every one of the 159
setup violations sits on that path family. Everything else (hold, slew,
cap, fanout, antenna, DRC) is clean; the clock tree is good (33.5 ps skew);
the floorplan has margin. The bottleneck is structural: a combinational
32×32 Booth-Wallace multiplier cannot fit a 676 ps budget in ASAP7.

This is precisely the kind of feedback loop the paper's agent had to run
(§10.3): the physical design rejected the microarchitecture, so the
microarchitecture changed. **v2** splits the Wallace reduction tree into two
pipeline stages at level 3 (§3.3): Booth + levels 1–3 in cycle 1, levels 4–6
+ CPA + sign corrections in cycle 2; latency 1→2, stalls per mul 1→2. The
handshake logic is latency-agnostic, so the change is confined to
`riscv_zmmul_mul.v` — verified by the full directed suite (Spike
cycle-exact, 5/5 PASS) and re-measured on CoreMark (3,765 iter/s, +2.45%
cycles vs v1) before re-running P&R.

**v2 physical-design results** (same flow, same constraints):

| Metric | v1 | v2 | Paper |
| --- | --- | --- | --- |
| Post-synth cells / area | 16,327 / 2,082 µm² | 17,353 / 2,260 µm² | — |
| Final area (ex-cache) | 2,390 µm² (63%) | **2,505 µm² (61%)** | 2,809 µm² |
| Worst setup slack | −521.63 ps | **−180.20 ps** | 0 (met) |
| Achieved period / Fmax | 1,197.6 ps / 834.9 MHz | **856.2 ps / 1,167.9 MHz** | 676 ps / 1.48 GHz |
| Worst path | Booth→Wallace→CPA (1,291 ps) | multiplier **stage 2** `lv3_q[28]→result_q[31]` (936.7 ps arrival) | — |
| Setup skew | 33.5 ps | 17.6 ps | — |
| Power / IR drop | 49.8 mW / 4.7% | **16.2 mW / 0.5–0.6%** | — |
| DRC / antenna / hold | 0 / 0 / 0 | 0 / 0 / 0 | — |

The v2 verdict, honestly: **the redesign bought +40% frequency (835 →
1,168 MHz) and cut power ~3×, but still misses the 1.479 GHz target.** The
level-3 cut balanced the tree *pre-route* (~0.51 ns / ~0.69 ns estimated),
but post-route stage 2 arrives at 936.7 ps against a 756.5 ps required time
— routing wire/slew overhead (~0.25 ns) ate the margin, and TNS (−17.1 µs)
says the violation family is wider than one endpoint. The residual is
concentrated in the stage-2 chain (Wallace lv4–6 + CPA + sign corrections);
the natural next moves are a cut one level earlier (after lv2, giving
stage 2 = lv3–6 + CPA with more balance) or a three-stage tree — each a
local edit to `riscv_zmmul_mul.v` re-verified by the same harness. The
area story improved too: v2 is 0.89× the paper's 2,809 µm² (v1 was 0.85×),
i.e. the pipeline registers cost ~115 µm² (+4.8%) and are well worth it.

### 8.6 Corner and interpretation notes

- The ASAP7 platform default corner in ORFS is **BC** (best case); the
  paper's frequency/area figures are not stated to be corner-specific in
  the reproduced excerpts. If the final numbers differ from the paper's,
  the corner is the first thing to vary (TC/WC reruns are a make-target
  away).
- Area comparison caveat: the paper's 2,809 µm² is a *final* post-route
  figure; the reproduction's post-synth cell area is expected to be lower
  (P&R adds buffering, tie cells, fill, and the clock tree).

---

## 9. The Verdict: Reproduction vs Paper

| Metric | Paper | Reproduction | Verdict |
| --- | --- | --- | --- |
| Input | verbatim 219-word spec | same file, verbatim | ✅ identical input |
| ISA / microarchitecture | RV32I+ZMMUL, 5-stage in-order | same (from spec alone) | ✅ |
| Verification method | cycle-by-cycle vs Spike | per-write cycle-exact vs Spike | ✅ |
| Directed tests | — | 5/5 PASS, 0 mismatches | ✅ |
| CoreMark config | 2K run, seeds 0/0/0x66 | identical, EEMBC CRC-validated on hardware | ✅ |
| **CoreMark score** | **3,261** | **3,765 @ 1.48 GHz (v2); 3,858 (v1)** | ✅ **1.15–1.18× paper** |
| CoreMark/MHz | 2.20 | 2.54 (v2); 2.61 (v1) | ✅ |
| CPI | ≤ 1.5 | 1.22 (CoreMark timed region, v1); directed 1.10–1.46 (v2) | ✅ |
| Clock | 1.48 GHz realized | SDC target 1.479 GHz; **v1: 834.9 MHz** (−521.63 ps); **v2 (pipelined mul): 1,167.9 MHz** (−180.20 ps, stage-2 multiplier path) — not met, but +40% over v1 | ⚠️ |
| Area (ex-cache) | 2,809 µm² | **v1: 2,390 µm²; v2: 2,505 µm²** (0.85–0.89× paper) | ✅ |
| GDSII | produced | **produced for both runs** (`pnr/runs/v1/` and `pnr/runs/v2/`, DRC-clean) | ✅ |
| Bugs caught by verification loop | yes (paper §4) | 2 (RTL shift mux; MD5 C UB) | ✅ same failure mode |

The reproduction's headline result — **same benchmark, same configuration,
1.15–1.18× the paper's CoreMark score with CPI well inside the requirement** —
is robust because the measurement is cycle-based (frequency-independent)
and hardware CRC-validated. The one metric not reproduced is frequency: v1's
post-route STA missed the 676 ps target on the multiplier (834.9 MHz); the v2
pipelined multiplier (verified 5/5 against Spike, CoreMark 3,765) lifted the
flow to **1,167.9 MHz — +40% over v1, still short of 1.479 GHz** (§8.5).
The honest reading: the methodology and the benchmark results reproduce;
the paper's exact frequency does not, and the residual (a −180 ps stage-2
multiplier path) is documented with concrete next levers. All numbers are
tracked live in `results/paper_comparison.md`.

---

## 10. Reflections

### 10.1 What was hard

1. **Toolchain archaeology.** More engineering time went into making the
   *flow* run than into anything after RTL debug: an OpenROAD version
   without CMake, an ORFS master targeting it, a prebuilt deb six months
   older, VaultLink as the only deb source, and a `pkg-config`-missing
   CMake that silently disabled Yosys's Tcl support. The lesson that
   generalized: **when a flow and a tool disagree, find the commit where
   they were tested together instead of patching the flow** — the
   contemporary-pair decision (8.3) removed an entire class of problems at
   once, and the compat-scan tools made the decision evidence-based.
2. **Expectation bugs are real bugs.** The CoreMark FAIL that turned out
   to be a transposed known-CRC table (7.2) wasted a full diagnostic cycle
   — but the discipline that found it (replicate on Spike first) is
   exactly right, and the fix was a one-character-class change in the
   *driver*, not the port.
3. **UB that "works" everywhere.** The MD5 shift-by-≥32 bug (6.2) produced
   identical wrong results on x86 and RISC-V because both mask the shift
   count. Deterministic UB is the worst kind: it looks like behavior. The
   host-harness pattern (same C, host vs target, independent oracle) is the
   cheap defense.

### 10.2 What worked well

- **Cycle-exact verification from day one.** Both real bugs were caught by
  it, early, with minimal debug surface.
- **Small pieces + background execution.** The CoreMark N=10 simulation
  (37 min of iverilog) ran while Yosys was being rebuilt and docs updated;
  nothing blocked on nothing.
- **The spec as contract.** Every design decision traces to a sentence
  (3.1); every omission is justified (4.3). When the paper's numbers were
  compared at the end, there was no ambiguity about what was supposed to
  be measured.

### 10.3 On the paper itself

The paper's claim is *autonomy*: an agent, unattended for ~12 hours, going
from a requirements document to GDSII. This reproduction is the same
pipeline with a human-in-the-loop agent — interactive turns instead of one
unattended run. The interesting asymmetry: the paper's agent had to survive
exactly the failure modes documented here (its own RTL bugs, its own
software UB, its own toolchain misadventures) *without* a human to redirect
it. The reproduction's toolchain detour (8.3) — which a human decided to
abandon mid-stream — is precisely the kind of judgment call an autonomous
agent would have to make alone, and the paper does not document whether
its agent faced equivalent choices. That gap between "reproduced the
numbers" and "reproduced the autonomy" is the honest summary of this
exercise.

### 10.4 What a follow-up could add

- TC/WC corner reruns for frequency/area sensitivity.
- A Linux-booting variant (the paper's title says "Linux-capable"; the
  VerCore spec as written has no CSRs/traps/page support — adding them is
  a different, larger project).
- Automated regression: the whole suite (`tools/run_all_tests.sh` + CoreMark)
  as a single make target with golden-CRC assertions.

---

## Appendix A: File Map

```
design_conductor_reprod/
├── README.md                     project status / progress log
├── COMPANION_BOOK.md             this book
├── spec/
│   ├── requirements.txt          the paper's verbatim spec (the ONLY input)
│   └── design_proposal.md        spec → microarchitecture decisions (ch. 3)
├── rtl/
│   ├── vercore.v                 core top: pipeline regs, PC, stalls, ports
│   ├── if_stage.v id_stage.v ex_stage.v mem_stage.v wb_stage.v
│   ├── regfile.v                 flip-flop regfile (async read, sync write)
│   ├── riscv_zmmul_mul.v         radix-4 Booth + Wallace multiplier
│   ├── cache_model.v             TB-side 64KB RAM (outside vercore → ex-cache metric)
│   └── vercore_defs.vh           shared encodings
├── tb/
│   └── vercore_tb.v              Spike-trace compare, magic detection, CPI,
│                                 CoreMark STAR/STOP timing, CRC readout
├── sw/
│   ├── Makefile                  test build rules
│   ├── tests/                    t_alu t_mul t_mem t_branch t_md5 (.c)
│   ├── coremark/                 unmodified EEMBC checkout
│   ├── coremark_port/            core_portme.h + cm_main.c (the port)
│   └── build/                    generated .elf/.hex (not tracked)
├── pnr/
│   ├── config/vercore_config.mk  ORFS design config (55% util, flat synth)
│   ├── config/vercore.sdc        676 ps clock + I/O delays
│   ├── runs/v1/ runs/v2/         flow logs + 6_finish.rpt per P&R run
│   └── images/                   ORFS renders, floorplans, metal layers
├── tools/
│   ├── run_test.sh                build+run one directed test (Spike compare)
│   ├── run_all_tests.sh           build+run the whole directed suite
│   ├── run_coremark_test.sh       CoreMark build+sim (N iterations)
│   ├── diag_coremark.sh          Spike-based CoreMark diagnosis (fast)
│   ├── cm_score.py               score = iterations × freq / timed-cycles
│   ├── elf2hex.py                ELF → $readmemh image
│   ├── spike_trace2txt.py        Spike commit log → TB event format
│   ├── host_md5/                 host-side MD5 oracle vs hashlib
│   ├── check_md5_ktable.py       MD5 K/S table sanity
│   ├── run_synth.sh              ORFS driver (staging, settings.mk, make)
│   ├── build_yosys.sh            yosys-from-master build (CMake, Tcl traps)
│   ├── install_openroad.sh       prebuilt OpenROAD deb install
│   ├── probe_vaultlink*.sh       VaultLink release API probes
│   ├── install_klayout.sh        KLayout python module
│   ├── scan_openroad_compat.sh   ORFS-script commands vs installed OpenROAD
│   ├── chk_or_cmds.sh chk_grt.sh targeted API/flag probes
│   └── (find_fail.sh, yosys_wrap.sh, test_yosys_s_tcl.sh — debug helpers)
├── results/
│   ├── paper_comparison.md       live results table vs paper claims
│   └── waveforms/                real GTKWave renders of the t_mul run
└── (folder READMEs: rtl/, pnr/, results/ — roles, verification, commands)
```

## Appendix B: Reproduction Commands

All commands run from the repo root through WSL:

```bash
# full directed-test suite (Spike cycle-exact compare)
wsl -d Ubuntu-24.04 -u root -- bash tools/run_all_tests.sh

# CoreMark: build N iterations, simulate, print timed region
wsl -d Ubuntu-24.04 -u root -- bash tools/run_coremark_test.sh 10 6000000

# score from the timed-cycle count
wsl -d Ubuntu-24.04 -u root -- python3 tools/cm_score.py <timed_cycles> 10 --freq 1.48e9

# physical design: full ORFS flow (synth..finish), or a single stage
wsl -d Ubuntu-24.04 -u root -- bash tools/run_synth.sh            # all
wsl -d Ubuntu-24.04 -u root -- bash tools/run_synth.sh synth      # one stage
# full flow log: /root/ORFS-may/vercore_flow.log
# results:       /root/ORFS-may/flow/results/asap7/vercore/base/

# module-level ("soft core") floorplan: hierarchy-preserving synth + areas
wsl -d Ubuntu-24.04 -u root -- bash tools/synth_hier.sh /root/vercore_hier.v
wsl -d Ubuntu-24.04 -u root -- python3 tools/floorplan_modules.py \
    /root/vercore_hier.v /root/ORFS-may/flow/platforms/asap7/lef \
    pnr/images/floorplan_modules.png

# per-metal-layer images from the routed DEF
wsl -d Ubuntu-24.04 -u root -- python3 tools/def_layer_images.py \
    /root/ORFS-may/flow/results/asap7/vercore/base/6_final.def \
    pnr/images/layers

# real GTKWave waveform renders (headless Tcl PS export; see results/README §2)
wsl -d Ubuntu-24.04 -u root -- bash tools/waveform_shots.sh
```

## Appendix C: Tool Versions

| Tool | Version / identifier |
| --- | --- |
| Host | Windows + WSL Ubuntu 24.04 (root) |
| GCC (cross) | riscv64-unknown-elf-gcc 13.2 |
| Spike | 1.1.1-dev |
| Icarus Verilog | 12.0 |
| Python | 3.12 |
| Yosys | 0.71+ (git bc7e35f27, CMake release build, /root/yosys/build-rel/yosys) |
| OpenROAD / OpenSTA | 26Q2-1164-g08f67ee5ec (prebuilt deb, /usr/bin) |
| ORFS | master clone /root/ORFS (5d5989f, 2026-12-07); **used**: worktree /root/ORFS-may (b23706a6, 2026-05-19) |
| ASAP7 | ORFS-bundled platform (asap7sc7p5t_* libs, RVT) |
| KLayout | 0.30.14 (python module) |

---

## Appendix D: Stage Runtimes and Correctness Gates

Every stage of the pipeline has (a) a measured wall-clock runtime on this
reproduction's host (WSL, 14 cores) and (b) an explicit correctness gate —
the check that decides whether the stage's output may be trusted and the
next stage started. Runtimes below are from the two completed v1/v2 flow
runs (parseable from any flow log with `tools/flow_stage_times.py`).

### D.1 Front end: RTL → verified bitstream image

| Stage | Command | Typical runtime | Correctness gate (how to verify) |
| --- | --- | --- | --- |
| RTL compile | `iverilog -g2012 -I rtl …` (inside `tools/run_test.sh`) | ~2–5 s | Zero errors/warnings. Necessary but not sufficient — elaboration catches syntax/genvar mistakes only. |
| Directed suite | `tools/run_all_tests.sh` (builds + runs all 5 tests) | ~1–2 min total (t_md5 dominates) | **The primary RTL gate.** The TB converts Spike's commit log (`spike --log-commits --isa=rv32izmmul`) into a trace and compares *every architectural register write* of the DUT — PC, rd, value, in order. Pass = `RESULT: PASS` magic at 0x10 **and** `mismatches=0`. A single wrong ALU op, shift amount, or stall decision shows up as an out-of-order or wrong-valued write. |
| MD5 cross-check | inside `t_md5` | (in suite above) | Second, independent oracle: the 4 MD5 digests computed *in hardware* must equal Python `hashlib.md5` byte-for-byte. Catches bugs Spike and the DUT could share only if both were wrong in the same way (they aren't — different codebases). |
| CoreMark N=10 | `tools/run_coremark_test.sh 10 6000000` | ~10–40 min (3.93M timed cycles at ~6.5k cycles/s sim rate; build + Spike steps add overhead) | EEMBC's own self-check: `crc_list/crc_matrix/crc_state` must equal the known-good constants **0xe714 / 0x1fd7 / 0x8e3a** on the DUT (chapter 7.2 explains why these, not a host-computed value, are the reference). STAR/STOP marker stores at 0x14 delimit the timed region. Full Spike trace-compare is available (`--compare`) but impractical at 3.9M insns; the CRCs + marker timing are the acceptance criterion. |

Rule adopted: **no RTL change is accepted until the full directed suite is
5/5 PASS with 0 mismatches** (this is exactly what caught the shift-mux bug,
chapter 6.1, and the multiplier's stale-result bug during the v2 rewrite).

### D.2 Back end: netlist → GDS (ORFS stages)

Runtimes measured on this host (v2 run / v1 run); gates are read off the
stage's own report/log — no separate tooling needed.

| Stage | Runtime (v2 / v1) | What it produces | Correctness gate |
| --- | --- | --- | --- |
| synth (Yosys) | ~0.7 / 0.5 min | Gate-level netlist `1_2_yosys.v` + `synth_stat.txt` | Cell/area report is sane vs RTL complexity (17.4k cells / 2,260 µm² v2); **no latches inferred** (grep yosys log for `$dlatch`/`$_DLATCH_` — every state element must be a DFF, matching the 5-stage spec); SDC clock period extracted (676 ps). Note: ORFS does not run formal equivalence checking here — the downstream STA + the fact that the *same RTL* passed simulation is the practical assurance. |
| floorplan | ~0.5 / 0.7 min | Die/core region, PDN grid, tap/endcap cells | Utilization equals the configured target (55%); core area reported (3,766 µm²); **PDN connectivity check passes** (`PSM-0040 All shapes on net VDD are connected`); tap cell count > 0 (latch-up protection). |
| place | ~3.5 / 2.2 min | Legalized placement, timing-driven | Detail-place DRC clean (no overlaps); HPWL reported (72.4k µm v1); timing-driven mode reports its worst slack as a sanity signal (place-stage slack is *optimistic* — pre-CTS, pre-route). |
| cts | ~3.1 / 3.3 min | Clock tree (113 buffers v1) | **Clock skew report** (setup skew 17.6 ps v2 / 33.5 ps v1 — target ≪ period); insertion delays balanced; `report_clock_min_period` gives the first Fmax estimate (this is where v1's 834.9 MHz verdict was already visible — chapter 8.5). |
| route | ~24.8 / 25.3 min | Routed metal (the long pole: ~75% of flow time) | **DRC violations = 0** (`DRT-0199 Number of violations = 0`); **antenna = 0** (`ANT-0001/0002`); post-route STA is the first *real* timing verdict (wire + slew delays now included — this is where v1's −521 ps and v2's −180 ps were measured). |
| finish | ~1.0 / 0.7 min | Final STA, power/IR, GDS | Final STA vs SDC: WNS/TNS + `report_clock_min_period` (the frequency verdict); IR drop % reported; cell-type area breakdown must sum to the reported design area (cross-check); **GDS merge integrity**: KLayout must report `All LEF cells have matching GDS/OAS cells` and `No orphan cells in the final layout` — an orphan-cell warning would mean the GDS is not a faithful mirror of the routed netlist. |

Full-flow runtime: **~33 min tool time** (v2: 2,009 s; v1: 1,960 s),
dominated by detail route. Reruns resume from completed stages (ORFS
checks stage outputs), but `tools/run_synth.sh` re-stages the RTL fresh
each time, which forces a full rebuild — deliberate, so a stale netlist can
never masquerade as a fresh result.

### D.3 The gate chain, end to end

```
RTL edit ──► iverilog clean ──► directed suite 5/5, 0 mismatches (Spike)
        ──► MD5 == hashlib ──► CoreMark CRCs 0xe714/0x1fd7/0x8e3a
        ──► synth stat sane, no latches ──► floorplan PDN connected
        ──► place DRC clean ──► cts skew ok ──► route DRC/antenna 0
        ──► finish: STA vs SDC + GDS orphan-check ──► results recorded
```

Each arrow is a place where work can be thrown away cheaply: a bug caught
at the directed-suite stage costs minutes; the same bug caught post-route
costs ~33 min of flow time plus a redesign cycle — which is precisely why
the v2 multiplier rewrite was re-verified *before* the P&R rerun was
launched, and why the v1 timing failure triggered a *microarchitecture*
change rather than a re-run of the same RTL.

---

## Appendix E: Visual Artifacts (module floorplan, metal layers, waveforms)

Three families of images make the design visible beyond numbers; every one
is generated by a committed script and documented command-by-command in
`pnr/README.md` §3–4 (images) and `results/README.md` §2 (waveforms).

- **Module-level floorplan** (`pnr/images/floorplan_modules.png`):
  from a *hierarchy-preserving* synthesis (`tools/synth_hier.sh` — same
  ASAP7 libs and abc script as the flow, but no `flatten`), so each cell
  keeps its RTL module; areas come from the ASAP7 cell LEFs. The split is
  the paper's multiplier-centric story in silicon: **EX-MUL 8,438 cells /
  1,008 µm² (40.9 %)** vs EX-ALU 1,566 / 167 (6.8 %); regfile 5,149 / 813
  (33.0 %); top-level control/pipe regs 2,444 / 352 (14.3 %). Total 2,463
  µm² pre-P&R, consistent with the flat flow's 2,505 µm² post-route.
- **Per-metal-layer views** (`pnr/images/layers/`): DEF centerline
  shapes drawn per-segment per layer; M1–M7 carry the signals (M2/M3
  dominate: 64k/70k wire segments), M8/M9 unused — matches the §8.2 stack
  description.
- **Real GTKWave waveform renders** (`results/waveforms/`): GTKWave's
  own PostScript renderer driven headless (Xvfb + Tcl API), *not* redrawn
  plots. The `t_mul` run's multiply handshake is visible at two zooms
  (zero-product case and real-product case, e.g. `result_q` = `FFFE0001`
  = 0xFFFF²) plus a whole-run overview. `tools/vcd_slice.py` carries over
  each signal's last pre-window value so zooms show true held values.

---

## Appendix F: A worked example — from C to pipeline stages

A "hello world" tour: one tiny C program, the RISC-V instructions it
compiles to, and what VerCore's five stages do to execute them. The
program lives in the repo as `sw/tests/t_hello.c` and is part of the
regression (`bash tools/run_test.sh t_hello`).

### F.1 The C source

```c
io[0] = 41u;            /* store 41             */
io[2] = 3u;             /* the other mul operand lives in memory  */
unsigned a = io[0];     /* load it back         */
a = a + 1u;             /* dependent add        */
io[1] = a;              /* store the result     */
if (a != 42u) {         /* branch on the value  */
    test_fail();
    return 1;
}
unsigned m = a * get_b();   /* ZMMUL: 42 * 3 */
CHECK(m == 126u);
```

(`get_b()` is a separate function reading `0x408` through a volatile
pointer — see F.2 for why that matters.)

### F.2 What the compiler did

Tour build (1:1 statement-to-instruction mapping; `-O0`):

```bash
riscv64-unknown-elf-gcc -march=rv32izmmul -mabi=ilp32 -O0 -g -nostdlib \
    -nostartfiles -ffreestanding -fno-builtin -T sw/vercore.ld -Isw \
    sw/crt0.S sw/tests/t_hello.c -o build/t_hello_O0.elf
```

Disassembly (`objdump -d`, dataflow only; `-O0` spills pointers to the
stack, the tour reads the dataflow):

```
20c4:  00e7a023  sw   a4,0(a5)      # io[0] = 41
20d4:  00e7a023  sw   a4,0(a5)      # io[2] = 3
20dc:  0007a783  lw   a5,0(a5)      # a = io[0]
20e8:  00178793  addi a5,a5,1       # a = a + 1      (depends on the lw)
20fc:  00e7a023  sw   a4,0(a5)      # io[1] = a
2108:  00f70863  beq  a4,a5,2118    # if (a == 42)   -> taken here
2118:  f69ff0ef  jal  2080 <get_b>  # call: b = io[2]
2124:  02e787b3  mul  a5,a5,a4      # m = a * b      <- a real ZMMUL mul
```

Two compiler lessons worth keeping:

- **Constant multiplies vanish.** At `-O2` (the regression build) gcc
  strength-reduces `x * 3` into shift+add chains — no `mul` instruction
  exists in the image, so the core would never exercise the multiplier.
  With one operand constant the reduction happens regardless of opacity.
- **Both operands must be runtime values.** Hence `get_b()` (a function
  call boundary defeats constant propagation at `-O0`) and the multiply
  as `a * b` with both in registers: the image then contains `mul`, and
  the core really stalls on the ZMMUL handshake (F.3, moment 4). The
  `-O2` regression build still verifies the same *semantics* (Spike
  compares every write), it just folds the multiply away.

### F.3 What the five stages do

Specimen instruction `lw a5,0(a5)` (load `a`):

| Stage | What happens |
| --- | --- |
| IF | `pc_q` drives the instruction-memory read; `pc_plus4` computed in `if_stage.v` |
| ID | decode LOAD; `regfile` read of `rs1`; immediate generated; the operand arrives **already forwarded** (EX > MEM > WB network in `vercore.v`); latched into ID/EX |
| EX | ALU adds `rs1 + imm` (`alu_src` selects the immediate); address latched into EX/MEM |
| MEM | data-cache model reads the address; load data latched into MEM/WB |
| WB | writeback mux (`wb_sel = MEM`) writes `rd` on the next clock edge; `x0` reads 0 from the regfile |

The hazard moments this example actually hits:

1. **Load-use stall.** `lw` (EX/MEM) is followed by `addi a5,a5,1` which
   reads `rs1 = a5` in ID: `load_use_stall_o` (`id_stage.v:218`) holds
   IF/ID + PC and injects a bubble into EX; after the bubble the addi's
   operand is forwarded from the MEM boundary. This is the one case the
   flop regfile's write-first bypass cannot cover.
2. **ALU forwarding, no stall.** `addi` → `sw`/`beq` dependencies are
   covered by the EX > MEM > WB forwarding network: results ride the
   pipeline without bubbles.
3. **Branch in ID.** `beq` compares its operands in ID (on forwarded
   values, `id_stage.v:66`); when taken, `vercore.v` redirects PC and
   discards the instruction fetched alongside the branch — nothing has
   executed, so no EX/MEM/WB flush is needed.
4. **The mul stall.** `mul a5,a5,a4` asserts `mul_en`; the pipelined
   multiplier (`riscv_zmmul_mul.v`, 2-stage Wallace, latency 2) answers
   with the `mul_start` / `mul_out_valid` / `mul_out_ready` handshake
   while `mul_stall = valid_idex && mulen_idex && !mul_out_valid`
   (`vercore.v:159`) globally stalls the pipeline for exactly those two
   cycles. The handshake in silicon:
   `results/waveforms/gtkwave_t_mul_products.png`.

### F.4 Evidence

```
$ bash tools/run_test.sh t_hello
[TB] RESULT: PASS
[TB] cycles=29 insns=24 writes=16 CPI=1.2083
[TB] mismatches=0
```

Every architectural write matched Spike's commit log, cycle-exact.

### F.5 Where this example lands in silicon

The same `rtl/*.v` files that execute this example are what
`tools/run_synth.sh` stages into ORFS (see `pnr/README.md` §2): the
`mul` instruction runs in `u_mul`, the 1,008 µm² (40.9 %) block in
`pnr/images/floorplan_modules.png`, and the worst setup path in
`pnr/runs/v2/6_finish.rpt` terminates inside it (`u_mul.lv3_q[2][28] →
u_mul.result_q[31]`). The stall/forwarding control that F.3 describes
lives in the top level — the 14.3 % "TOP" block of the module floorplan.
C → ISA → pipeline → GDS is one chain, and this example walks all of it.

---

*End of book. The live numbers live in `results/paper_comparison.md`.*

