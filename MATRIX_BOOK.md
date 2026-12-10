# The Matrix Book — the whole repository, design by design

This book is the guided tour of **Matrix**: the repository's thesis is to
give the hardware an input, predict the result, and check what it
actually does. Every chapter covers one part of the repository — the
shared method, then each design profile, then the evidence system — and
traces at least one concrete example from its inputs through the
hardware to an observable result.

Two companion books already exist and this one does not duplicate them:

- [BEGINNERS_GUIDE.md](BEGINNERS_GUIDE.md) follows signals from RTL to
  layout for a first-time reader.
- [COMPANION_BOOK.md](COMPANION_BOOK.md) is the toolchain and
  physical-design manual: environment, stages, gates.

This book is the map of *what the repository contains and what each
piece proves*. Every claim is backed by a file in the repo, a log, or a
command you can rerun. Simulation outputs quoted here were captured
from fresh runs on 2026-12-10 with Icarus Verilog 12.0 and Python
3.12.3; physical-design numbers are quoted from the archived run
reports linked in each chapter, and each chapter says which is which.

---

## Contents

1. [The method: predict, run, compare](#1-the-method-predict-run-compare)
2. [Counter: the smallest complete design](#2-counter-the-smallest-complete-design)
3. [The warp family: SIMT in three steps](#3-the-warp-family-simt-in-three-steps)
4. [TPU: the matrix machine](#4-tpu-the-matrix-machine)
5. [VerCore: rebuilding the paper's CPU](#5-vercore-rebuilding-the-papers-cpu)
6. [RNG: a seedable sequence](#6-rng-a-seedable-sequence)
7. [The evidence matrix](#7-the-evidence-matrix)
8. [Run the whole machine yourself](#8-run-the-whole-machine-yourself)
- [Appendix A: The design index](#appendix-a-the-design-index)
- [Appendix B: Tools and versions](#appendix-b-tools-and-versions)
- [Appendix C: Where things live](#appendix-c-where-things-live)

---

## 1. The method: predict, run, compare

The repository root README states the method in one sentence: *give
the hardware an input, predict the result, and check what it actually
does.* Everything in Matrix — seven design profiles, two book-length
guides, a shared toolchain, and a CI gate system — serves that loop.

### 1.1 A design profile is a contract

Each design lives in `designs/<name>/` and exposes a fixed set of
files that the shared runners read by name: the simulation source list
(`rtl.f`, `sim.f`), the simulation top (`sim.top`), the ORFS
configuration (`config.mk`), and the timing constraints
(`constraint.sdc`). The
[profile guide](designs/README.md) defines the convention;
`bash tools/new_design.sh my_accel` scaffolds a new profile. Because
every profile follows the contract, one runner simulates all of them
and one physical flow lays them all out.

### 1.2 One flow, two worlds

The [shape of the flow](COMPANION_BOOK.md#3-the-shape-of-the-whole-flow)
has two halves. The **simulation** half compiles the RTL and testbench
with Icarus Verilog and runs them (`bash tools/run_sim.sh <design>
build/<design>.vvp`); a design passes only if its testbench prints a
`PASS` line that covers the claims the documentation makes. The
**physical** half runs Yosys synthesis and the OpenROAD flow (ORFS)
through place, clock tree synthesis, and route on the ASAP7 7 nm
educational library, then reads the finish reports
([stage runtimes and gates](COMPANION_BOOK.md#5-stage-runtimes-and-correctness-gates)).

### 1.3 The repository as a table of evidence

[designs/STATUS.md](designs/STATUS.md) is the ledger: one row per
design, one column per check (simulation, synthesis, place, CTS,
route, GDS, DRC, extracted STA, LVS, power/IR). Chapter 7 explains
what each column does and does not prove. The CI
workflow re-runs the simulation gates and the link checker on every
push, so the ledger cannot drift from the code silently.

---

## 2. Counter: the smallest complete design

The [counter](designs/counter/README.md) is the repository's worked
example of the method at minimum scale: [13 lines of
Verilog](designs/counter/rtl/demo_counter.v), one 8-bit register, no
submodules, no memories, five ports.

### 2.1 The whole control is a priority mux

There is no FSM. The single register update encodes the entire control
function, and the priority order *is* the microarchitecture:

| `reset` | `enable` | Next `count` | Meaning |
| --- | --- | --- | --- |
| 1 | x | `8'd0` | synchronous reset has priority |
| 0 | 1 | `count + 8'd1` | increment; wraps 255 → 0 |
| 0 | 0 | `count` | hold |

Reset is **synchronous** — sampled on the rising edge, not an
asynchronous pin — which is why synthesis maps the state to plain
`DFFHQx4` flops with the reset folded into the next-state logic.

![Counter datapath: count feeds an incrementer and next-value selection logic, then is stored in an eight-bit register](designs/counter/images/counter_datapath.svg)

### 2.2 The worked example: the wraparound edge

The [worked example](designs/counter/example/README.md) predicts and
checks the interesting edge: the 256th enabled rising edge, at 2575 ns
in the testbench timeline. There, `count = 255 = 0xff` and `enable = 1`;
the 8-bit adder produces `0x100`, bit 8 is dropped (no carry flag
exists), and `count <= 8'd0`. The testbench samples at the following
falling edge (2580 ns) and checks `count === step[7:0]` with
`step = 256` → `0`. A passing run proves all 258 checks from reset
through wrap. A fresh run prints:

```text
counter: PASS (reset, hold, increment, wrap)
```

### 2.3 What the silicon says

The archived [smoke run](designs/counter/pnr/runs/smoke/README.md)
maps the design to 8 `DFFHQx4` flops — exactly one per `count` bit —
and 6.62 µm² of cell area. Routed at the 1,000 ps constraint, it
finishes with 0 setup/hold violations and a minimum period of
201.41 ps. The KLayout DRC pass reports 553 flat markers on the
asap7deck; those are geometry flags, not timing (chapter 7). The
[microarchitecture page](designs/counter/MICROARCH.md) collects the
rest.

---

## 3. The warp family: SIMT in three steps

Three profiles build the repository's GPU story, one hardware decision
at a time. The [GPU guide](designs/GPU_GUIDE.md) compares them side by
side; each design README and
[MICROARCH page](designs/warp4/MICROARCH.md) documents its own
structure, and each [worked example](designs/warp4/example/README.md)
traces a runnable kernel.

| Design | Adds over the previous | Memory model |
| --- | --- | --- |
| [Warp4](designs/warp4/README.md) | one warp, four lanes, shared PC, lane mask | one lane slot at a time, one port |
| [Warp2x4](designs/warp2x4/README.md) | second warp, branch divergence + join, round-robin issue arbiter | same one-port scratchpad, priority mux |
| [BankedWarp](designs/bankedwarp/README.md) | coalescing, four banks, parallel ports, host-port fix | one 16-byte row per grant, four banks |

### 3.1 Warp4: vector add under a mask

The kernel is a vector add stored in the testbench ROM as eight words:
`lane_id x1`, `slli`, two `lw`, `addi`, `set_mask 0xf`,
`add x4, x2, x3` (`00310233`), `sw x4, 32(x1)`, `halt` (`0000200b`).
The [profiler](tools/README.md#assemble-and-profile-warp-programs)
reads the same words back as disassembly and samples the waveform:
**193 clock cycles**, 19 unique words, and a per-lane write histogram
that shows lane 2 writing `x4` twice fewer times than lane 0 — because
the `0xb` launch masks lane 2 out of the `add`. The fault test masks
the load to `0b0001`: lanes 1–3 would address bytes 128–136, outside
the 128-byte scratchpad, and only lane 0's load runs.

![Warp4 logical floorplan: shared fetch and decode drive four lanes with private register files; one lane at a time accesses the scratchpad](designs/warp4/images/warp4_tile.svg)

The archived initial run maps the tile to 34,086 cells and 4,882.40
µm² (4,041 async-reset + 1,024 plain flops) and meets the 2,000 ps
target: 0 setup/hold violations, 554.1 MHz estimate, with 90 slew
violations recorded as a residual.

### 3.2 Warp2x4: two warps, one issue slot

Warp2x4 instantiates the warp core twice (`ENABLE_DIVERGENCE=1`) with
entry PCs `0x000` and `0x100`, and adds the round-robin issue arbiter
and the branch-split protocol (`NO_SPLIT` / `TAKEN_PATH` /
`FALLTHROUGH_PATH`). The testbench's `beq` program diverges, defers
the fallthrough, and rejoins at a `join` PC. The profiler counts the
run: **115 cycles**, 17 fetch-stall cycles (the testbench withholds
warp 0's first taken-path instruction on purpose), split-state
timeline 73/28/14, and grant arbitration 62 idle / 41 warp 0 / 12
warp 1. The headline behavior the
[worked example](designs/warp2x4/example/README.md) follows is:

```text
warp 1 finished with warp 0 stalled at PC=00000014 (10 bypass grants)
```

The archived run maps to 9,054.53 µm² (8,233 + 1,024 flops), 0
setup/hold violations at 2,000 ps, 543.54 MHz estimate, 0 slew
violations, and a 67.9 mW vectorless power estimate.

### 3.3 BankedWarp: coalescing, and a timing fix that earns its keep

BankedWarp replaces the one-lane-at-a-time memory port with four banks
of shared memory and a per-warp coalescer: each grant serves one
16-byte row, masked to the banks the addresses actually touch. The
split-line load `12, 16, 20, 24` produces bank masks `0b1000` (bank 3,
row 0) then `0b0111` (banks 0–2, row 1) — the profiler's load-bank
histogram shows each mask exactly once in a 189-cycle run.

This profile also carries the repository's clearest timing story. The
v1 run missed the 2,000 ps target on the host-readback output: 17
setup violations, all on that port. The fix was function-preserving —
the host gets its own direct read path, `host_word[bank] =
words[host_row]`, identical to the muxed path by the mutual exclusion
of `host_ready_o` (no host access while any warp is active) — and the
v2 re-run closed timing: 0 violations, worst slack **+223.23 ps**,
562.82 MHz estimate. The
[v2 archive](designs/bankedwarp/pnr/runs/v2/README.md) documents the
residual honestly: 262 max-slew DRV violations (worst 396.01 ps
against the 320 ps limit) as a signal-quality residual, timing itself
fully met. The [v1 failure](designs/bankedwarp/pnr/runs/v1/README.md)
is archived beside it, because the failure is part of the evidence.

![BankedWarp logical floorplan: two warps with separate coalescers, three grant paths, and four shared banks](designs/bankedwarp/images/bankedwarp_tile.svg)

### 3.4 The warp toolchain

The family ships its own stdlib-only Python tools
([guide](tools/README.md#assemble-and-profile-warp-programs)):
`warp_asm.py` assembles and disassembles the ISA (its self-test
verifies 22 golden words byte-exact against the three testbench ROMs
and rejects an illegal word, in CI), `sim_profile.py` turns a waveform
into cycle accounting (per-instruction and per-PC histograms, lane
utilization, split states, grants, bank masks), and `run_profile.sh`
runs simulation and profiling in one command.

---

## 4. TPU: the matrix machine

The [TPU](designs/tpu/README.md) is a 4×4 output-stationary systolic
array that computes one beat of a matrix product per clock, and the
repository's headline experiment: the same tile multiplies matrices
you can check by hand, then runs **Pico-LLM**, a tiny trained
Transformer.

### 4.1 The opening experiment

From the repository root, with Icarus Verilog and Python 3
(commands verified fresh on 2026-12-10):

```bash
bash tools/run_sim.sh tpu build/tpu.vvp
python3 designs/tpu/example/run_matmul.py designs/tpu/example/edge_tiles.json \
  --vvp build/tpu.vvp --profile build/matmul.csv
```

The testbench prints `tpu: PASS (signed MACs, input stalls, restart,
K=255, invalid K)` and checks `C[0,0] = -24` from the fixed operands
`[1,-2,3] · [4,5,-6]`. The runner then multiplies a 5×3 matrix by a
3×5 matrix — output 5×5, so four launches on the 4×4 array — and
checks every output against a CPU reference. The first row is
`[-24, -28, 14, -13, 378]`, and the profile shows **9 busy cycles per
launch**: three accepted input beats plus six cycles for the operands
to finish moving through the array.

### 4.2 How the array works

![TPU microarchitecture: skew delays feed a 4x4 output-stationary array; A hops east, B hops south, each cell keeps its sum](designs/tpu/images/microarchitecture.svg)

Operands enter through per-lane skew registers: the `A` byte for row
`r` is delayed `r` cycles, the `B` byte for column `c` is delayed `c`
cycles, so the pair `(r, c, k)` meets at processing cell `(r, c)` at
cycle `k + r + c` — the arrival rule traced through the
[microarchitecture page](designs/tpu/MICROARCH.md). After the last
beat, six drain cycles (`drain_count` 0…5) empty the deepest path
(3 + 3 skew hops). A `K`-beat matmul therefore costs `K + 6` active
cycles plus the launch edge, and a launch with `k = 0` raises the
error output. The [array figure](designs/tpu/images/tpu_array.svg)
shows the same geometry from the data side.

### 4.3 The matrix lab: change one thing, measure again

The [matmul lab](designs/tpu/example/MATMUL_LAB.md) is the
repository's cleanest input→hardware→output trace. The first beat of
tile `(0,0)` is `ff000401 f901fa04`: read least-significant byte
first, that is `a[0:4,0] = [1,4,0,-1]` and `b[0,0:4] = [4,-6,1,-7]`.
At cell `(0,0)` the three accepted pairs contribute `4`, `-10`, and
`-18` to the sum `-24`, which the host reads back as `ffffffe8` (the
32-bit two's-complement encoding). The emitted `.in` files replay
directly:

```text
TPU_PROFILE 9 3 0 6
ffffffe8
```

busy cycles, accepted beats, stall cycles, drain cycles. Inserting
two idle edges per tile changes no result but raises busy cycles 9 →
11 per launch; dividing the 75 useful multiply-accumulates by the peak
MAC slots (`16 × busy`) gives **13.0% utilization without stalls and
10.7% with** — a measured statement about padding, fill/drain, and
host stalls, not about cell activity.

### 4.4 Pico-LLM: a language model on the tile

The [Pico-LLM walkthrough](designs/tpu/example/README.md) trains and
runs a decoder-only Transformer whose every matrix product goes
through the tile. The model is small on purpose: 36-token vocabulary,
eight-token context, one attention head. The corpus
([`corpus.py`](designs/tpu/example/corpus.py)) defines six animal/sound
pairs and 12 sentence patterns; training produces 72 sentences and 558
next-token targets (seed 7, 600 steps, final loss 0.554302 per
target). Before each product the host scales operands to signed INT8;
the array accumulates exactly in INT32; the host descales.

A three-token continuation needs **135 tiles**: 12 for the query/key/
value projections, 12 for attention scores, value mixing, and the
attention output, 12 for the feed-forward layers, and 9 for the
vocabulary projection. The walkthrough traces one real dot product —
row 3, column 0 of the query matrix — through eight signed products
(sum `−5645` in INT32, ≈ `−0.7020` after descaling) to the cell that
computed it, using the skew arrival rule. A fresh RTL run prints:

```text
Pico-LLM: PASS (135 RTL tiles; INT32 products and final logits match CPU)
prompt: At night, a little cat can
generated: purr . <eos>
```

with step-1 logits `purr=33.577` beating `quack=27.494`. The
held-out evaluation matches: `12/12 held-out continuations match`,
`12/12 unseen-template continuations match`, token accuracy `72/72
(100.0%)` against a majority-token baseline of `24/72 (33.3%)`. The
walkthrough also states what this does **not** measure — language
quality, clock-speed performance, floating-point accuracy — and runs
a no-owl checkpoint (18/24 continuations, 56/72 tokens) to show the
closed-vocabulary limit directly.

### 4.5 What the silicon says

The archived [initial run](designs/tpu/pnr/README.md) maps the tile to
11,954 cells and 1,411.46 µm² (814 plain flops — the 16 output sums
and the skew registers dominate) and meets the 2,000 ps target: 0
setup/hold violations, 933.6 MHz estimate. The measured post-route
floorplan labels the logic groups whose names survived synthesis.

![Measured post-route placement of the tensor tile, with named cell groups and measured areas](designs/tpu/images/physical_floorplan.png)

---

## 5. VerCore: rebuilding the paper's CPU

[VerCore](designs/vercore/README.md) is the repository's deepest
profile: a faithful reproduction of the Design Conductor paper's RISC-V
CPU, rebuilt from the paper's requirements document alone. The full
narrative lives in the
[reproduction guide](designs/vercore/VERCORE_REPRODUCTION.md); this
chapter summarizes the arc and the verdicts, and links rather than
duplicates.

### 5.1 The decisions that shape the machine

The [pipeline figure](designs/vercore/images/vercore_pipeline.png)
shows the five-stage in-order pipeline (IF, ID, EX, MEM, WB) with every
pipeline register in `vercore.v`. The
[spec-to-decision table](designs/vercore/VERCORE_REPRODUCTION.md#21-spec-sentence--decision)
records why: branches resolve in **ID** using forwarded operands (a
taken branch costs exactly one cycle); a **three-tap forwarding** bus
(EX distance 1, MEM distance 2, WB distance 3) means no ALU dependency
ever needs a stall — the only stalls are load-use and multiply. The
ZMMUL multiplier is radix-4 Booth encoding into a Wallace reduction
tree and a carry-propagate adder. The cache boundary is structural:
the 64 KB RAM is behavioral and lives **outside** `vercore`, so
synthesizing the core alone yields the paper's ex-cache area metric
(paper: 2,809 µm²) directly.

![VerCore pipeline and memory: one instruction followed through IF to WB](designs/vercore/images/vercore_pipeline.png)

### 5.2 The harness earned its keep

Verification is cycle-exact against Spike
([§4](designs/vercore/VERCORE_REPRODUCTION.md#4-the-verification-harness-cycle-exact-against-spike)):
directed tests, the `hello` workload (check the result is `42`, then
multiply by `3`), CoreMark, and an MD5 K-table check. CI runs a small
hand-encoded fixture; the full suite
(`bash designs/vercore/tools/run_all_tests.sh`) needs GCC and Spike.
The harness caught two real bugs — a shift-amount mux bug in
`ex_stage.v` and undefined behavior in the MD5 length padding — each
documented with its root cause
([§5](designs/vercore/VERCORE_REPRODUCTION.md#5-the-bugs-the-harness-caught)).

### 5.3 The timing verdict — and the v2 redesign

The physical-design story is the repository's most complete failure-
and-fix arc, told in
[§7.5](designs/vercore/VERCORE_REPRODUCTION.md#75-the-timing-verdict--and-the-v2-redesign):

- **v1 missed.** The 676 ps (1.479 GHz) target was not met: worst
  slack −521.63 ps, 834.9 MHz estimate, and 159 setup violations, all
  on one path family — `rs1v_idex[2]` → Booth encode → 6-level Wallace
  reduction → CPA → `result_q[30]`, 1,291 ps data arrival. Everything
  else (hold, slew, cap, fanout, antenna, DRC) was clean; the
  bottleneck was structural: a combinational 32×32 Booth-Wallace
  multiplier cannot fit a 676 ps budget in ASAP7.
- **v2 changed the microarchitecture.** The Wallace tree was split
  into two pipeline stages at level 3 (latency 1→2, stalls per multiply
  1→2), confined to `riscv_zmmul_mul.v` because the handshake logic is
  latency-agnostic. Function was re-verified *before* re-running P&R:
  Spike cycle-exact 5/5 PASS, CoreMark re-measured at 3,765 iter/s
  (+2.45% cycles vs v1).
- **v2 improved everything and still missed.** Worst slack −180.20 ps,
  856.2 ps period (1,167.9 MHz estimate), 152 setup violations
  concentrated on multiplier stage 2 (936.7 ps arrival against 756.5
  ps required, TNS −17.1 µs), power down to 16.2 mW with 0.5–0.6%
  static IR, router DRC/antenna/hold all 0, 24,363 flat KLayout DRC
  markers, and 2,505 µm² ex-cache area — 0.89× the paper's 2,809 µm².
  The +40% frequency and ~3× power cut came at ~115 µm² of pipeline
  registers, well worth it; the residual is documented with its next
  levers (cut the tree one level earlier, or a three-stage tree).

The [paper comparison](designs/vercore/results/paper_comparison.md)
puts the reproduction beside the paper's numbers; the
[microarchitecture page](designs/vercore/MICROARCH.md) maps every deep
topic to its section.

---

## 6. RNG: a seedable sequence

The [RNG](designs/rng/README.md) profile is the smallest state machine
in the repository after the counter: **xorshift32**. On each enabled
rising edge, three shifts and bitwise XORs compute the next 32-bit
word from the current state; loading the same seed gives the same
sequence. It exists for repeatable simulation stimulus — it does not
collect entropy and is not cryptographically secure.

### 6.1 The worked example: seed 1 by hand

The [worked example](designs/rng/example/README.md) follows seed `1`
through the three combinational stages, exactly as the
[datapath figure](designs/rng/images/rng_datapath.svg) draws them:

| Operation with initial state `0x00000001` | Word after XOR |
| --- | --- |
| XOR the state with itself shifted left 13 | `0x00002001` |
| XOR that result with itself shifted right 17 | `0x00002001` |
| XOR that result with itself shifted left 5 | `0x00042021` |

The stages are combinational — they calculate the candidate between
edges — and the register captures `0x00042021` on the enabled edge at
**15 ns**. Reset has priority over seed load: the first edge loads
`0x00000001` even while `seed` is `0x12345678`. A fresh run prints:

```text
rng: PASS (reset, known sequence, hold, reseed, zero seed)
```

### 6.2 What the silicon says

The archived placement labels the groups by measured area on the
40 × 40 µm die: the 32 state flip-flops occupy 11.66 µm², XOR/XNOR
cells 13.37 µm², the remaining selection logic 18.57 µm², and
clock-tree cells 0.87 µm² — 44.48 µm² plotted in total, excluding
filler, tap, and endcap cells
([figure guide](designs/rng/images/README.md#physical-floorplan)).

One honesty note, consistent with
[STATUS.md](designs/STATUS.md): the RNG profile is outside this
repository's documentation-review scope and is not listed in the
status table. This chapter summarizes its README and worked example as
they stand; no review or change was made to it.

---

## 7. The evidence matrix

[designs/STATUS.md](designs/STATUS.md) is the single place to answer
"how far has each profile actually been taken?" Its legend: **yes** =
archived result in the repository; **text archive** = the run is
archived as text reports, but the large binaries (GDS, DEF, SPEF) are
not committed and are regenerated by the flow command; **—** = no
result recorded.

### 7.1 What each column proves — and what it does not

The STATUS guide is explicit about the limits, and the book repeats
them because they are the difference between evidence and marketing:

- **LVS has not been run for any profile.** Layouts are DRC-checked
  to different degrees; none is LVS-clean or sign-off ready.
- **Power/IR exists only for VerCore**, and it is OpenROAD's
  vectorless estimate plus static rail analysis — not
  activity-based dynamic power.
- **A DRC marker count is geometry, not timing.** KLayout markers and
  router DRT counts never prove or disprove timing closure; the
  extracted-STA columns (WNS, violations, Fmax estimate) are the
  timing evidence.
- **Warp4's 90 slew violations and BankedWarp v2's 262 max-slew DRVs**
  are documented residuals: timing met, signal quality flagged, with
  the fix levers written down.

### 7.2 The run archives

| Design | Archived runs | Headline verdict |
| --- | --- | --- |
| [Counter](designs/counter/pnr/runs/smoke/README.md) | smoke | 0 violations @ 1,000 ps; 6.62 µm² |
| [Warp4](designs/warp4/pnr/runs/initial/README.md) | initial | 0 violations @ 2,000 ps; 554.1 MHz; 90 slew residual |
| [Warp2x4](designs/warp2x4/pnr/runs/initial/README.md) | initial (text) | 0 violations @ 2,000 ps; 543.54 MHz; 0 slew |
| [BankedWarp](designs/bankedwarp/pnr/runs/README.md) | v1 → v2 (text) | v1: 17 setup violations on host readback; v2: 0 violations, +223.23 ps, 562.82 MHz; 262 slew DRV residual |
| [TPU](designs/tpu/pnr/runs/initial/README.md) | initial | 0 violations @ 2,000 ps; 933.6 MHz |
| [VerCore](designs/vercore/pnr/README.md) | v1, v2 | v1: −521.63 ps; v2: −180.20 ps @ 676 ps target; 1,167.9 MHz; multiplier stage 2 residual |

The bankedwarp v1 → v2 pair is the repository's template for honest
physical design: the failed run is archived beside the fixed one, the
fix is argued function-preserving, and the function gate chain re-ran
before P&R.

---

## 8. Run the whole machine yourself

### 8.1 Environments

Three equivalent ways in, described in the
[README](README.md#setup) and [COMPANION_BOOK §2](COMPANION_BOOK.md#2-setting-the-stage-environment-and-tools):
WSL Ubuntu (the original setup), the [Dockerfile](Dockerfile)
(Python, Icarus, ORFS, OpenROAD, Yosys, KLayout), or the devcontainer
configuration. The labs need only Python 3 and Icarus Verilog; the
physical flow needs the ORFS toolchain.

### 8.2 The command master list

| Goal | Command |
| --- | --- |
| Simulate one design | `bash tools/run_sim.sh counter build/counter.vvp` |
| Simulate every standalone profile | `make sim-all` |
| Compile every profile, including VerCore | `make compile-all` |
| Full physical flow | `make synth DESIGN=counter` |
| Stop after placement | `make synth DESIGN=counter STAGE=place` |
| Rebuild a grouped floorplan figure | `make floorplan DESIGN=counter` |
| Links, profiles, script syntax | `make check` |
| Warp tile: simulate + profile | `bash tools/run_profile.sh warp4` |
| Assembler self-test | `make asm-selftest` |
| Matrix lab (CPU vs RTL) | see the [matmul lab](designs/tpu/example/MATMUL_LAB.md) |
| Pico-LLM prompts + evaluation | see the [worked example](designs/tpu/example/README.md) |
| VerCore full regression | `bash designs/vercore/tools/run_all_tests.sh` (needs GCC + Spike) |
| Start a new profile | `bash tools/new_design.sh my_accel` |

### 8.3 What "done" looks like

A design is done when: its testbench prints the `PASS` line its
documentation claims; `make check` is green (profiles, links, syntax);
its physical run is archived with a verdict in `6_finish.rpt` —
including, when the verdict is negative, the root cause, the fix, and
the re-verification chain; and [STATUS.md](designs/STATUS.md) says so.
The six standalone profiles currently print, from fresh runs:

```text
counter: PASS (reset, hold, increment, wrap)
warp4: PASS (vector add, mask, shared scratchpad, faults)
warp2x4: PASS (divergence, join, independent issue, fault isolation)
bankedwarp: PASS (coalescing, split lines, broadcast, overlap, masking, faults)
tpu: PASS (signed MACs, input stalls, restart, K=255, invalid K)
rng: PASS (reset, known sequence, hold, reseed, zero seed)
```

VerCore's CI path is a fixture smoke test; its full regression needs
the software toolchain.

---

## Appendix A: The design index

Top modules and timing targets come from each `config.mk` / SDC; cell
areas and flop counts from the archived synthesis reports linked in
the chapters; Fmax estimates from the archived finish reports and
[STATUS.md](designs/STATUS.md). Simulation PASS lines are the fresh
runs quoted in chapter 8.

| Design | Top module | Timing target | Cell area (µm²) | Flops | Fmax estimate | Evidence |
| --- | --- | --- | --- | --- | --- | --- |
| [Counter](designs/counter/README.md) | `demo_counter` | 1,000 ps | 6.62 | 8 plain | min period 201.41 ps | [smoke](designs/counter/pnr/runs/smoke/README.md) |
| [Warp4](designs/warp4/README.md) | `gpu_warp_tile` | 2,000 ps | 4,882.40 | 4,041 async + 1,024 plain | 554.1 MHz | [initial](designs/warp4/pnr/runs/initial/README.md) |
| [Warp2x4](designs/warp2x4/README.md) | `dual_warp_tile` | 2,000 ps | 9,054.53 | 8,233 async + 1,024 plain | 543.54 MHz | [initial, text](designs/warp2x4/pnr/runs/initial/README.md) |
| [BankedWarp](designs/bankedwarp/README.md) | `banked_warp_tile` | 2,000 ps | 9,708.57 | 8,239 async + 1,024 plain | 562.82 MHz (v2) | [v1/v2, text](designs/bankedwarp/pnr/runs/README.md) |
| [TPU](designs/tpu/README.md) | `tpu_tile` | 2,000 ps | 1,411.46 | 814 plain | 933.6 MHz | [initial](designs/tpu/pnr/runs/initial/README.md) |
| [VerCore](designs/vercore/README.md) | `vercore` | 676 ps (paper) | 2,505 ex-cache (v2) | — | 1,167.9 MHz (v2) | [v1/v2](designs/vercore/pnr/README.md) |
| [RNG](designs/rng/README.md) | `xorshift32_rng` | 2,000 ps | — | 32 state | — | [pnr guide](designs/rng/pnr/README.md) |

## Appendix B: Tools and versions

Fresh versions used for the outputs quoted in this book (WSL Ubuntu
24.04): **Icarus Verilog 12.0 (stable)**, **Python 3.12.3**. The EDA
toolchain versions (Yosys, OpenROAD, ORFS, KLayout) are recorded in
[COMPANION_BOOK appendix B](COMPANION_BOOK.md#appendix-b-tool-versions).

The shared tools live under `tools/` and are documented in
[tools/README.md](tools/README.md): the simulation and physical-run
launchers, the warp assembler and cycle profiler
(`benchmarks/`), the verification scripts (`verification/`:
`check_designs.sh`, `check_links.py`, DRC summary), the GPGPU-Sim
adapter (`benchmarks/gpgpu_sim/`), and the placement visualization
(`visualization/`).

## Appendix C: Where things live

| Topic | Canonical home |
| --- | --- |
| First tour, signals from RTL to layout | [BEGINNERS_GUIDE.md](BEGINNERS_GUIDE.md) |
| Toolchain, stages, gates, reproduction commands | [COMPANION_BOOK.md](COMPANION_BOOK.md) |
| Profile conventions, adding a design | [designs/README.md](designs/README.md) |
| Per-design microarchitecture | `designs/<name>/MICROARCH.md` |
| GPU designs compared side by side | [designs/GPU_GUIDE.md](designs/GPU_GUIDE.md) |
| CPU reproduction narrative | [designs/vercore/VERCORE_REPRODUCTION.md](designs/vercore/VERCORE_REPRODUCTION.md) |
| Matrix lab | [designs/tpu/example/MATMUL_LAB.md](designs/tpu/example/MATMUL_LAB.md) |
| Pico-LLM walkthrough | [designs/tpu/example/README.md](designs/tpu/example/README.md) |
| Evidence ledger | [designs/STATUS.md](designs/STATUS.md) |
| Per-run physical reports | `designs/<name>/pnr/runs/` |
| Open-source hardware review | [docs/OPEN_SOURCE_HARDWARE_REVIEW.md](docs/OPEN_SOURCE_HARDWARE_REVIEW.md) |

---

*The Matrix Book, 2026-12-10. Repository license: Apache-2.0 (see
[LICENSE](LICENSE)); the vendored CoreMark sources under
`designs/vercore/sw/coremark/` are the EEMBC benchmark, also
Apache-2.0.*