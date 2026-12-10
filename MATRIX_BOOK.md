# The Matrix Book

*Bring your own chip design to life — and prove it works.*

There is a story most of us absorb early about building chips. You need a
foundry. You need a budget the size of a small country. You need a team of
specialists who spent a decade learning the trade. Ordinary people admire
chips the way they admire satellites: impressive, distant, and not really
theirs to touch.

This book is about why that story is wrong.

Everything in this repository runs on a laptop. The tools are open — Icarus
Verilog to simulate, Yosys and OpenROAD to lay out, Python to drive it all —
and none of them requires a foundry to *design and verify* a chip. You run
the hardware yourself. You watch it work, cycle by cycle. You measure it
against real workloads, and you keep the receipts. The scale is educational
(a 7 nm educational library, not a commercial fab), and this book will never
pretend otherwise. But the workflow — the one that turns an idea into silicon
logic you can hold accountable — is the real thing, and it belongs to you.

By the end you will have done something worth pausing on: **run a trained
language model on a chip you understand, and benchmark it on sentences it
has never seen.** We get there by climbing a ladder, one design at a time,
from a thirteen-line counter to a matrix machine to a CPU rebuilt from a
published paper.

At every rung, one question drives us, and it is the whole secret of the
repository:

> **Does it do real work — and can we prove it?**

Not "does the waveform look pretty?" That is how bad chip projects die. We
predict what the hardware should do, we run it, and we compare. When they
match, you have a result. When they don't, you have a bug — and bugs are
where the learning lives.

A quick note on what this book is. Two companions already exist and we don't
repeat them: [BEGINNERS_GUIDE.md](BEGINNERS_GUIDE.md) follows signals from
RTL to layout for a first-time reader, and
[COMPANION_BOOK.md](COMPANION_BOOK.md) is the toolchain and physical-design
manual. This book is the argument and the journey — *why* chip design is
open to you, and *what* you can actually build. Every number quoted here was
captured from a fresh run on 2026-12-10 with Icarus Verilog 12.0 and Python
3.12.3, or from an archived run report linked in place. Each chapter says
which is which. No marketing. No hand-waving. If something is hard, we say
it's hard.

---

## Contents

**Part I: How you know it works**

1. [Predict, run, compare](#1-predict-run-compare)
2. [Interlude: XOR and a seed](#2-interlude-xor-and-a-seed)

**Part II: The ladder**

3. [The smallest complete chip](#3-the-smallest-complete-chip)
4. [Teaching silicon to think in parallel](#4-teaching-silicon-to-think-in-parallel)
5. [The matrix machine](#5-the-matrix-machine)
6. [A CPU from a published paper](#6-a-cpu-from-a-published-paper)
7. [The payoff: a language model on your chip](#7-the-payoff-a-language-model-on-your-chip)

**Part III: The serious part**

8. [Keeping ourselves honest](#8-keeping-ourselves-honest)
9. [Your turn: bring your own chip to life](#9-your-turn-bring-your-own-chip-to-life)

[Appendix A: The design index](#appendix-a-the-design-index) ·
[Appendix B: Tools and versions](#appendix-b-tools-and-versions) ·
[Appendix C: Where things live](#appendix-c-where-things-live)

---

## Part I: How you know it works

Before we build anything, we need the one idea that makes everything else
possible. It is simpler than you might think, and it is the difference
between "I wrote some hardware description" and "I have a chip that works."

### 1. Predict, run, compare

Here is the whole method, in one sentence, straight from the repository's
[README](README.md#setup): *give the hardware an input, predict the result,
and check what it actually does.*

That sounds almost too simple to be the foundation of chip design. Sit with
it for a moment, because it solves a problem that has no other solution.

You cannot, at least not conveniently, fabricate a chip to find out whether
your idea works. Fabrication is slow and expensive, and by the time a wrong
design comes back it is too late. So how do you gain confidence? You build a
**rehearsal** that is faithful enough to be trustworthy. In hardware, that
rehearsal is a **simulation**: you describe the circuit as RTL (register-
transfer level — the "what it does on each clock edge" layer of Verilog),
you write a **testbench** that feeds it inputs and checks its outputs, and
you run both under a simulator. The simulator is a clock-accurate stand-in
for silicon. If the design passes its testbench, the rehearsal agrees with
the script.

But a rehearsal only counts if the script says something falsifiable. This
is why the middle word matters. You **predict** the result *before* you run
it — by hand, from first principles — and only then compare. A test that
just prints "it ran" proves nothing. A test that says "the counter must roll
from 255 to 0 on the 256th edge, and here is the check that catches it if it
doesn't" proves something. Prediction is what turns a simulation from a
demo into evidence.

Three habits grow out of this, and the whole book is them:

- **A design is a contract.** Every design in `designs/<name>/` exposes the
  same handful of files the shared tools read by name: the source lists
  (`rtl.f`, `sim.f`), the simulation top (`sim.top`), the physical-config
  (`config.mk`), and the timing constraints (`constraint.sdc`). The
  [profile guide](designs/README.md) defines the convention, and
  `bash tools/new_design.sh my_accel` scaffolds a new one. Because every
  profile keeps the same contract, one runner simulates all of them and one
  physical flow lays them all out. You will use this in chapter 9 to build
  your own.
- **One flow, two worlds.** The [shape of the flow](COMPANION_BOOK.md#3-the-shape-of-the-whole-flow)
  has two halves. The **simulation** half compiles RTL and testbench with
  Icarus Verilog and runs them (`bash tools/run_sim.sh <design>
  build/<design>.vvp`); a design passes only if its testbench prints a
  `PASS` line that covers the claims the documentation makes. The
  **physical** half runs Yosys synthesis and the OpenROAD flow through
  place, clock-tree synthesis, and route on the ASAP7 educational library,
  then reads the finish reports ([stage runtimes and gates](COMPANION_BOOK.md#5-stage-runtimes-and-correctness-gates)).
  "Physical" just means: we turned the rehearsal into a layout — the actual
  geometry of transistors and wires — and checked it still meets its timing.
- **A repository is a table of evidence.** [designs/STATUS.md](designs/STATUS.md)
  is the ledger: one row per design, one column per check (simulation,
  synthesis, place, CTS, route, GDS, DRC, extracted STA, LVS, power/IR).
  Chapter 8 explains what each column does and does not prove. The CI
  workflow re-runs the simulation gates and the link checker on every push,
  so the ledger cannot drift from the code silently.

That is the method. It is not complicated. The discipline — predicting
before running, keeping the receipts, never claiming more than the evidence
shows — is the hard part, and it is a habit you can adopt today. Everything
that follows is the method applied to designs of increasing ambition.

### 2. Interlude: XOR and a seed

Before the ladder proper, a short detour to a tool you'll meet again and
again: the [RNG](designs/rng/README.md). It is the smallest state machine in
the repository after the counter, and it earns its place here for a reason
that matters to anyone who wants to do real hardware work.

Real workloads need to be **repeatable**. If you can't reproduce a run, you
can't debug it, and you certainly can't benchmark it. So the first thing a
serious verification environment needs is a source of *reproducible*
variation — stimulus that looks random but always comes back the same. That
is exactly what a pseudorandom number generator gives you, and the RNG here
is a textbook **xorshift32**: on each enabled rising clock edge, three shifts
and a few bitwise XORs compute the next 32-bit word from the current state.
Load the same seed and you get the same sequence, forever.

It is worth being precise about what this is *not*, because the public often
confuses the two: this does **not** collect entropy and it is **not**
cryptographically secure. It is a deterministic machine for making tests
repeatable, nothing more. (One honesty note, consistent with
[STATUS.md](designs/STATUS.md): the RNG profile sits outside this
repository's documentation-review scope and is not listed in the status
table. This chapter summarizes its README and worked example as they stand;
no review or change was made to it.)

The [worked example](designs/rng/example/README.md) follows seed `1` through
the three combinational stages that the datapath figure below draws:

![RNG datapath: a state register feeds three shift-and-XOR blocks and the next-state selector](designs/rng/images/rng_datapath.svg)

| Operation with initial state `0x00000001` | Word after XOR |
| --- | --- |
| XOR the state with itself shifted left 13 | `0x00002001` |
| XOR that result with itself shifted right 17 | `0x00002001` |
| XOR that result with itself shifted left 5 | `0x00042021` |

The stages are combinational — they compute the candidate word *between*
clock edges — and the register captures `0x00042021` on the enabled edge at
**15 ns**. Reset has priority over seed load: the first edge loads
`0x00000001` even while `seed` is held at `0x12345678`. A fresh run prints:

```text
rng: PASS (reset, known sequence, hold, reseed, zero seed)
```

On silicon, the archived placement labels the groups by measured area on the
40 × 40 µm die: the 32 state flip-flops occupy 11.66 µm², XOR/XNOR cells
13.37 µm², the remaining selection logic 18.57 µm², and clock-tree cells
0.87 µm² — 44.48 µm² plotted in total, excluding filler, tap, and endcap
cells ([figure guide](designs/rng/images/README.md#physical-floorplan)).

*Real-workload check:* the same seed, replayed, gives the same sequence —
which is precisely what makes every test in this book reproducible.

---

## Part II: The ladder

Now we climb. Each chapter is a bigger design than the last, and each one
answers a question the previous one couldn't. The point is not to collect
chips; the point is to watch how far an idea can go when you can actually
*prove* it works. Keep the question in the back of your mind at every rung:
does it do real work, and can we prove it?

### 3. The smallest complete chip

Start small on purpose. The [counter](designs/counter/README.md) is the
repository's worked example of the method at minimum scale: [thirteen lines
of Verilog](designs/counter/rtl/demo_counter.v), one 8-bit register, no
submodules, no memories, five ports. That's it. And yet it is a *complete*
design — it goes all the way through simulation, synthesis, place-and-route,
and DRC, exactly like the big designs later. Learning the whole workflow on
the smallest possible thing is the fastest way to learn it.

#### The whole control is a priority mux

There is no state-machine here, no finite-state machine, no controller. The
entire behavior is one register update, and the priority order *is* the
microarchitecture:

| `reset` | `enable` | Next `count` | Meaning |
| --- | --- | --- | --- |
| 1 | x | `8'd0` | synchronous reset has priority |
| 0 | 1 | `count + 8'd1` | increment; wraps 255 → 0 |
| 0 | 0 | `count` | hold |

Reset is **synchronous**: it takes effect on a rising clock edge. The
next-state logic selects zero when `reset` is high, and the flip-flops
capture that zero on the edge.

The [synthesis report](designs/counter/pnr/runs/smoke/synth_stat.txt)
calls each storage cell `DFFHQx4_ASAP7_75t_R`, shortened here to
`DFFHQx4`. It is a **one-bit D flip-flop**: on the rising edge of `CLK`,
it samples its data input `D` and updates its output `Q`. Between
rising edges, `Q` holds the stored bit. The `x4` suffix identifies the
cell's output-drive variant, which affects how it drives the connected
logic; it still stores just one bit. The cell has no reset or enable
pin. The logic in front of `D` implements the table above, including hold
by feeding the current value back. Eight cells store the eight bits
of `count`.

![Counter datapath: count feeds an incrementer and next-value selection logic, then is stored in an eight-bit register](designs/counter/images/counter_datapath.svg)

#### The worked example: the wraparound edge

The [worked example](designs/counter/example/README.md) predicts and checks
the interesting edge: the 256th enabled rising edge, at 2575 ns in the
testbench timeline. There, `count = 255 = 0xff` and `enable = 1`; the 8-bit
adder produces `0x100`, bit 8 is dropped (no carry flag exists), and
`count <= 8'd0`. The testbench samples at the following falling edge (2580
ns) and checks `count === step[7:0]` with `step = 256` → `0`. A passing run
proves all 258 checks from reset through wrap. A fresh run prints:

```text
counter: PASS (reset, hold, increment, wrap)
```

Notice what just happened, because it's the whole book in miniature. We
predicted a specific, awkward moment (the roll-over), wrote a check that
would *fail* if the hardware got it wrong, ran it, and compared. The counter
counted — which is the one job it will ever have — and it counted correctly
all the way around.

#### What the silicon says

The archived [smoke run](designs/counter/pnr/runs/smoke/README.md) maps the
design to 8 `DFFHQx4` flops — exactly one per `count` bit — and 6.62 µm² of
cell area. Routed at the 1,000 ps constraint, it finishes with 0
setup/hold violations and a minimum period of 201.41 ps. The KLayout DRC
pass reports 553 flat markers on the asap7deck; those are geometry flags,
not timing (chapter 8). The [microarchitecture page](designs/counter/MICROARCH.md)
collects the rest.

*Real-workload check:* 258 self-checks from reset through the 256th edge —
the counter doing its one job, and a layout that meets timing with room to
spare.

### 4. Teaching silicon to think in parallel

A counter does one thing at a time, one step per clock. That's honest, but
it's not how you get performance. The next rung of the ladder is the
repository's GPU story, told in three designs —
[Warp4](designs/warp4/README.md),
[Warp2x4](designs/warp2x4/README.md), and
[BankedWarp](designs/bankedwarp/README.md) — each adding exactly one
hardware decision at a time. The [GPU guide](designs/GPU_GUIDE.md) compares
them side by side; each design README and the
[MICROARCH page](designs/warp4/MICROARCH.md) document its own structure, and
each [worked example](designs/warp4/example/README.md) traces a runnable
kernel.

| Design | Adds over the previous | Memory model |
| --- | --- | --- |
| [Warp4](designs/warp4/README.md) | one warp, four lanes, shared PC, lane mask | one lane slot at a time, one port |
| [Warp2x4](designs/warp2x4/README.md) | second warp, branch divergence + join, round-robin issue arbiter | same one-port scratchpad, priority mux |
| [BankedWarp](designs/bankedwarp/README.md) | coalescing, four banks, parallel ports, host-port fix | one 16-byte row per grant, four banks |

The idea being built up is **SIMT** — single-instruction, multiple-thread —
the model real GPUs use: one instruction is fetched and decoded, then
executed simultaneously on many lanes, each lane with its own data. It sounds
like a lot. It becomes tractable one decision at a time.

#### Warp4: vector add under a mask

The kernel is a vector add stored in the testbench ROM as eight words:
`lane_id x1`, `slli`, two `lw`, `addi`, `set_mask 0xf`,
`add x4, x2, x3` (`00310233`), `sw x4, 32(x1)`, `halt` (`0000200b`). In
plain terms: every lane figures out its own id, loads two numbers from
shared memory, adds them, and stores the result — but only the lanes the
mask allows. The [profiler](tools/README.md#assemble-and-profile-warp-programs)
reads the same words back as disassembly and samples the waveform:
**193 clock cycles**, 19 unique words, and a per-lane write histogram that
shows lane 2 writing `x4` twice fewer times than lane 0 — because the `0xb`
launch masks lane 2 out of the `add`. The fault test masks the load to
`0b0001`: lanes 1–3 would address bytes 128–136, outside the 128-byte
scratchpad, and only lane 0's load runs.

![Warp4 logical floorplan: shared fetch and decode drive four lanes with private register files; one lane at a time accesses the scratchpad](designs/warp4/images/warp4_tile.svg)

The archived initial run maps the tile to 34,086 cells and 4,882.40 µm²
(4,041 async-reset + 1,024 plain flops) and meets the 2,000 ps target: 0
setup/hold violations, 554.1 MHz estimate, with 90 slew violations recorded
as a residual. (A "slew" violation means a signal's voltage is changing too
slowly for the library's taste — a signal-quality flag, not a timing miss.)

#### Warp2x4: two warps, one issue slot

Real programs don't execute the same instruction on every thread forever.
Sometimes threads disagree — one takes a branch, another doesn't — and the
hardware has to juggle them. Warp2x4 instantiates the warp core twice
(`ENABLE_DIVERGENCE=1`) with entry PCs `0x000` and `0x100`, and adds the
round-robin issue arbiter and the branch-split protocol (`NO_SPLIT` /
`TAKEN_PATH` / `FALLTHROUGH_PATH`). The testbench's `beq` program diverges,
defers the fallthrough, and rejoins at a `join` PC. The profiler counts the
run: **115 cycles**, 17 fetch-stall cycles (the testbench withholds warp 0's
first taken-path instruction on purpose), split-state timeline 73/28/14, and
grant arbitration 62 idle / 41 warp 0 / 12 warp 1. The headline behavior the
[worked example](designs/warp2x4/example/README.md) follows is:

```text
warp 1 finished with warp 0 stalled at PC=00000014 (10 bypass grants)
```

That single line is the whole point of the design: two warps, sharing one
issue slot, getting out of each other's way correctly. The archived run maps
to 9,054.53 µm² (8,233 + 1,024 flops), 0 setup/hold violations at 2,000 ps,
543.54 MHz estimate, 0 slew violations, and a 67.9 mW vectorless power
estimate.

#### BankedWarp: coalescing, and a timing fix that earns its keep

The last warp design tackles memory. Real memory accesses are wasteful if
you serve them one lane at a time; real GPUs *coalesce* them — gather the
addresses a warp touches and serve them together. BankedWarp replaces the
one-lane-at-a-time memory port with four banks of shared memory and a
per-warp coalescer: each grant serves one 16-byte row, masked to the banks
the addresses actually touch. The split-line load `12, 16, 20, 24` produces
bank masks `0b1000` (bank 3, row 0) then `0b0111` (banks 0–2, row 1) — the
profiler's load-bank histogram shows each mask exactly once in a 189-cycle
run.

This profile also carries the repository's clearest timing story, and it's
worth telling carefully, because it's what real engineering feels like. The
v1 run **missed** the 2,000 ps target on the host-readback output: 17 setup
violations, all on that port. (A "setup violation" means a signal arrived too
late for the clock edge that was supposed to capture it — the chip would
miss its beat.) The fix was function-preserving: the host gets its own direct
read path, `host_word[bank] = words[host_row]`, identical to the muxed path
by the mutual exclusion of `host_ready_o` (no host access while any warp is
active). And here's the part that separates real hardware work from
wishful thinking: **function was re-verified before the layout was re-run.**
Only then did the v2 re-run close timing: 0 violations, worst slack
**+223.23 ps**, 562.82 MHz estimate. The
[v2 archive](designs/bankedwarp/pnr/runs/v2/README.md) documents the residual
honestly: 262 max-slew DRV violations (worst 396.01 ps against the 320 ps
limit) as a signal-quality residual, timing itself fully met. The
[v1 failure](designs/bankedwarp/pnr/runs/v1/README.md) is archived beside
it, because the failure is part of the evidence.

![BankedWarp logical floorplan: two warps with separate coalescers, three grant paths, and four shared banks](designs/bankedwarp/images/bankedwarp_tile.svg)

If you take one thing from this chapter into your own work, take this: the
first version missing timing is not a disaster, it's the job. What matters is
that you diagnose it, fix it without breaking function, prove the fix, and
keep the failed run on the shelf so nobody has to repeat the mistake.

#### The warp toolchain

The family ships its own stdlib-only Python tools
([guide](tools/README.md#assemble-and-profile-warp-programs)): `warp_asm.py`
assembles and disassembles the ISA (its self-test verifies 22 golden words
byte-exact against the three testbench ROMs and rejects an illegal word, in
CI), `sim_profile.py` turns a waveform into cycle accounting (per-instruction
and per-PC histograms, lane utilization, split states, grants, bank masks),
and `run_profile.sh` runs simulation and profiling in one command. This is
the "benchmark with real workloads" idea made concrete: not "did it run," but
"here is exactly where every cycle went."

*Real-workload check:* a vector-add kernel profiled cycle by cycle (193
clocks, every lane's writes accounted for), a divergent two-warp program
resolving correctly (115 clocks), and a coalesced load split across banks
exactly once per mask (189 clocks).

### 5. The matrix machine

Now the ladder gets interesting. The [TPU](designs/tpu/README.md) is a 4×4
output-stationary systolic array — a small grid of multiply-accumulate cells
that pass data to each other like a bucket brigade — and it's the
repository's headline experiment. The same tile multiplies matrices you can
check by hand, then runs **Pico-LLM**, a tiny trained Transformer. Why a
matrix machine matters for a book about accessible chip design: almost every
modern workload, from graphics to language models, is secretly matrix
multiplication. Build the matrix machine and a huge slice of "real work"
runs on it.

#### The opening experiment

From the repository root, with Icarus Verilog and Python 3 (commands
verified fresh on 2026-12-10):

```bash
bash tools/run_sim.sh tpu build/tpu.vvp
python3 designs/tpu/example/run_matmul.py designs/tpu/example/edge_tiles.json \
  --vvp build/tpu.vvp --profile build/matmul.csv
```

The testbench prints `tpu: PASS (signed MACs, input stalls, restart, K=255,
invalid K)` and checks `C[0,0] = -24` from the fixed operands
`[1,-2,3] · [4,5,-6]`. The runner then multiplies a 5×3 matrix by a 3×5
matrix — output 5×5, so four launches on the 4×4 array — and checks every
output against a CPU reference. The first row is
`[-24, -28, 14, -13, 378]`, and the profile shows **9 busy cycles per
launch**: three accepted input beats plus six cycles for the operands to
finish moving through the array.

#### How the array works

![TPU microarchitecture: skew delays feed a 4x4 output-stationary array; A hops east, B hops south, each cell keeps its sum](designs/tpu/images/microarchitecture.svg)

Operands enter through per-lane skew registers: the `A` byte for row `r` is
delayed `r` cycles, the `B` byte for column `c` is delayed `c` cycles, so the
pair `(r, c, k)` meets at processing cell `(r, c)` at cycle `k + r + c` — the
arrival rule traced through the
[microarchitecture page](designs/tpu/MICROARCH.md). After the last beat, six
drain cycles (`drain_count` 0…5) empty the deepest path (3 + 3 skew hops). A
`K`-beat matmul therefore costs `K + 6` active cycles plus the launch edge,
and a launch with `k = 0` raises the error output. The
[array figure](designs/tpu/images/tpu_array.svg) shows the same geometry from
the data side.

The elegance worth savoring: because of the skew, every cell is busy every
cycle once the array is full. No cell waits. Data flows in one edge, gets
multiplied on the way, and the answers collect at the far side. That's what
"output-stationary" means — each cell holds onto its own running sum and
lets the operands stream past.

#### The matrix lab: change one thing, measure again

The [matmul lab](designs/tpu/example/MATMUL_LAB.md) is the repository's
cleanest input→hardware→output trace, and it's the best example in the whole
book of "predict, run, compare" done right. The first beat of tile `(0,0)` is
`ff000401 f901fa04`: read least-significant byte first, that is
`a[0:4,0] = [1,4,0,-1]` and `b[0,0:4] = [4,-6,1,-7]`. At cell `(0,0)` the
three accepted pairs contribute `4`, `-10`, and `-18` to the sum `-24`,
which the host reads back as `ffffffe8` (the 32-bit two's-complement
encoding). The emitted `.in` files replay directly:

```text
TPU_PROFILE 9 3 0 6
ffffffe8
```

busy cycles, accepted beats, stall cycles, drain cycles. Now change one
thing: inserting two idle edges per tile changes no result but raises busy
cycles 9 → 11 per launch. Dividing the 75 useful multiply-accumulates by the
peak MAC slots (`16 × busy`) gives **13.0% utilization without stalls and
10.7% with** — a measured statement about padding, fill/drain, and host
stalls, not about cell activity. This is the habit that makes hardware
engineering honest: you don't argue about whether the array is "fast," you
change one variable, measure, and let the number speak.

#### What the silicon says

The archived [initial run](designs/tpu/pnr/README.md) maps the tile to 11,954
cells and 1,411.46 µm² (814 plain flops — the 16 output sums and the skew
registers dominate) and meets the 2,000 ps target: 0 setup/hold violations,
933.6 MHz estimate. The measured post-route floorplan labels the logic groups
whose names survived synthesis.

![Measured post-route placement of the tensor tile, with named cell groups and measured areas](designs/tpu/images/physical_floorplan.png)

*Real-workload check:* matrix multiplication — the workload underneath nearly
every modern algorithm — checked element-by-element against a CPU, with the
clock-cycle cost and MAC utilization measured, not estimated.

### 6. A CPU from a published paper

The ladder's deepest rung is also its most convincing. The
[VerCore](designs/vercore/README.md) is a faithful reproduction of the Design
Conductor paper's RISC-V CPU, rebuilt **from the paper's requirements
document alone** — no source code, just the specification. The full narrative
lives in the [reproduction guide](designs/vercore/VERCORE_REPRODUCTION.md);
this chapter summarizes the arc and the verdicts, and links rather than
duplicates.

Why this matters for a public audience: it's the strongest possible answer to
"can I really do chip design?" If you can rebuild a published CPU from its
specification, verify it cycle-for-cycle against a reference, and benchmark it
with real workloads, then the gate really is open. VerCore is the proof.

#### The decisions that shape the machine

The [pipeline figure](designs/vercore/images/vercore_pipeline.png) shows the
five-stage in-order pipeline (IF, ID, EX, MEM, WB — fetch, decode, execute,
memory, write-back) with every pipeline register in `vercore.v`. The
[spec-to-decision table](designs/vercore/VERCORE_REPRODUCTION.md#21-spec-sentence--decision)
records why: branches resolve in **ID** using forwarded operands (a taken
branch costs exactly one cycle); a **three-tap forwarding** bus (EX distance
1, MEM distance 2, WB distance 3) means no ALU dependency ever needs a stall
— the only stalls are load-use and multiply. The ZMMUL multiplier is radix-4
Booth encoding into a Wallace reduction tree and a carry-propagate adder. The
cache boundary is structural: the 64 KB RAM is behavioral and lives
**outside** `vercore`, so synthesizing the core alone yields the paper's
ex-cache area metric (paper: 2,809 µm²) directly.

![VerCore pipeline and memory: one instruction followed through IF to WB](designs/vercore/images/vercore_pipeline.png)

#### The harness earned its keep

Here's where "real workloads" stops being a slogan. Verification is
cycle-exact against Spike, the reference RISC-V simulator
([§4](designs/vercore/VERCORE_REPRODUCTION.md#4-the-verification-harness-cycle-exact-against-spike)):
directed tests, the `hello` workload (check the result is `42`, then multiply
by `3`), CoreMark (the industry-standard embedded benchmark), and an MD5
K-table check. CI runs a small hand-encoded fixture; the full suite
(`bash designs/vercore/tools/run_all_tests.sh`) needs GCC and Spike. The
harness caught two real bugs — a shift-amount mux bug in `ex_stage.v` and
undefined behavior in the MD5 length padding — each documented with its root
cause ([§5](designs/vercore/VERCORE_REPRODUCTION.md#5-the-bugs-the-harness-caught)).

Read that again: a CPU that was *supposed* to work, built carefully from a
specification, still had two real bugs — and the harness found them, because
it compared against real workloads instead of trusting the author. That's not
a failure of the process. That's the process working.

#### The timing verdict — and the v2 redesign

The physical-design story is the repository's most complete failure-and-fix
arc, told in
[§7.5](designs/vercore/VERCORE_REPRODUCTION.md#75-the-timing-verdict--and-the-v2-redesign):

- **v1 missed.** The 676 ps (1.479 GHz) target was not met: worst slack
  −521.63 ps, 834.9 MHz estimate, and 159 setup violations, all on one path
  family — `rs1v_idex[2]` → Booth encode → 6-level Wallace reduction → CPA →
  `result_q[30]`, 1,291 ps data arrival. Everything else (hold, slew, cap,
  fanout, antenna, DRC) was clean; the bottleneck was structural: a
  combinational 32×32 Booth-Wallace multiplier cannot fit a 676 ps budget in
  ASAP7.
- **v2 changed the microarchitecture.** The Wallace tree was split into two
  pipeline stages at level 3 (latency 1→2, stalls per multiply 1→2), confined
  to `riscv_zmmul_mul.v` because the handshake logic is latency-agnostic.
  Function was re-verified *before* re-running P&R: Spike cycle-exact 5/5
  PASS, CoreMark re-measured at 3,765 iter/s (+2.45% cycles vs v1).
- **v2 improved everything and still missed.** Worst slack −180.20 ps, 856.2
  ps period (1,167.9 MHz estimate), 152 setup violations concentrated on
  multiplier stage 2 (936.7 ps arrival against 756.5 ps required, TNS −17.1
  µs), power down to 16.2 mW with 0.5–0.6% static IR, router DRC/antenna/hold
  all 0, 24,363 flat KLayout DRC markers, and 2,505 µm² ex-cache area — 0.89×
  the paper's 2,809 µm². The +40% frequency and ~3× power cut came at ~115
  µm² of pipeline registers, well worth it; the residual is documented with
  its next levers (cut the tree one level earlier, or a three-stage tree).

This is the most honest chapter in the book, and it's honest on purpose. v2
*still* missed the timing target — and the book says so, with the numbers,
the root cause, and the next move written down. That's the culture you'd be
joining if you picked this up: not "ship it and hope," but "measure it, admit
it, improve it." The +40% frequency and ~3× power cut are real wins, achieved
and documented; the remaining gap is real too, and it's on the record.

The [paper comparison](designs/vercore/results/paper_comparison.md) puts the
reproduction beside the paper's numbers; the
[microarchitecture page](designs/vercore/MICROARCH.md) maps every deep topic
to its section.

*Real-workload check:* CoreMark, MD5, and a `hello` workload, run
cycle-for-cycle against the Spike reference simulator — a real CPU doing real
benchmarks, and two real bugs caught along the way.

### 7. The payoff: a language model on your chip

Every rung of the ladder was leading here. The
[Pico-LLM walkthrough](designs/tpu/example/README.md) trains and runs a
decoder-only Transformer whose every matrix product goes through the TPU tile
from chapter 5. A language model is, at heart, a large stack of matrix
multiplications followed by a little arithmetic. Give it a matrix machine and
it speaks. That's the whole trick, and it's why the ladder was built in this
order.

The model is small on purpose: 36-token vocabulary, eight-token context, one
attention head. The corpus ([`corpus.py`](designs/tpu/example/corpus.py))
defines six animal/sound pairs and 12 sentence patterns; training produces 72
sentences and 558 next-token targets (seed 7, 600 steps, final loss 0.554302
per target). Before each product the host scales operands to signed INT8; the
array accumulates exactly in INT32; the host descales. (INT8/INT32 are just
small and large integer types — the point is that the accumulation is exact,
no floating-point rounding sneaking in.)

A three-token continuation needs **135 tiles**: 12 for the query/key/value
projections, 12 for attention scores, value mixing, and the attention output,
12 for the feed-forward layers, and 9 for the vocabulary projection. The
walkthrough traces one real dot product — row 3, column 0 of the query
matrix — through eight signed products (sum `−5645` in INT32, ≈ `−0.7020`
after descaling) to the cell that computed it, using the skew arrival rule
from chapter 5. A fresh RTL run prints:

```text
Pico-LLM: PASS (135 RTL tiles; INT32 products and final logits match CPU)
prompt: At night, a little cat can
generated: purr . <eos>
```

with step-1 logits `purr=33.577` beating `quack=27.494`. The held-out
evaluation matches: `12/12 held-out continuations match`, `12/12
unseen-template continuations match`, token accuracy `72/72 (100.0%)`
against a majority-token baseline of `24/72 (33.3%)`.

Stop and appreciate what that last line means. The model was trained on a
handful of canned sentences, then asked to continue prompts it has **never
seen**, and it matched the reference every time — while doing 100% of its
matrix math on the tile you just learned to design. That is the "benchmark
with real workloads" promise, fully cashed: not a toy that blinks, but a
trained model evaluated on held-out data, on silicon logic you could rebuild
yourself.

The walkthrough also states what this does **not** measure — language
quality, clock-speed performance, floating-point accuracy — and runs a no-owl
checkpoint (18/24 continuations, 56/72 tokens) to show the closed-vocabulary
limit directly. Again: no overselling. The model is a demonstration that the
*workflow* scales from a counter to a language model, not a claim that this
tile would replace a GPU.

*Real-workload check:* a trained Transformer generating text, every matrix
product through the tile, evaluated 12/12 on held-out and unseen-template
continuations at 72/72 token accuracy — a real model, benchmarked on data it
was never trained on.

---

## Part III: The serious part

Two chapters left. The first is about the culture that makes any of this
trustworthy; the second hands you the keys.

### 8. Keeping ourselves honest

A repository that claims "you can design chips" had better not oversell. The
mechanism for staying honest is
[designs/STATUS.md](designs/STATUS.md), the single place to answer "how far
has each profile actually been taken?" Its legend: **yes** = archived result
in the repository; **text archive** = the run is archived as text reports,
but the large binaries (GDS, DEF, SPEF) are not committed and are regenerated
by the flow command; **—** = no result recorded.

#### What each column proves — and what it does not

The STATUS guide is explicit about the limits, and the book repeats them
because they are the difference between evidence and marketing:

- **LVS has not been run for any profile.** Layouts are DRC-checked to
  different degrees; none is LVS-clean or sign-off ready. (LVS — layout
  versus schematic — is the check that the drawn layout actually matches the
  circuit. Skipping it is fine for a learning exercise; pretending you did it
  would not be.)
- **Power/IR exists only for VerCore**, and it is OpenROAD's vectorless
  estimate plus static rail analysis — not activity-based dynamic power.
- **A DRC marker count is geometry, not timing.** KLayout markers and router
  DRT counts never prove or disprove timing closure; the extracted-STA
  columns (WNS, violations, Fmax estimate) are the timing evidence.
- **Warp4's 90 slew violations and BankedWarp v2's 262 max-slew DRVs** are
  documented residuals: timing met, signal quality flagged, with the fix
  levers written down.

#### The run archives

| Design | Archived runs | Headline verdict |
| --- | --- | --- |
| [Counter](designs/counter/pnr/runs/smoke/README.md) | smoke | 0 violations @ 1,000 ps; 6.62 µm² |
| [Warp4](designs/warp4/pnr/runs/initial/README.md) | initial | 0 violations @ 2,000 ps; 554.1 MHz; 90 slew residual |
| [Warp2x4](designs/warp2x4/pnr/runs/initial/README.md) | initial (text) | 0 violations @ 2,000 ps; 543.54 MHz; 0 slew |
| [BankedWarp](designs/bankedwarp/pnr/runs/README.md) | v1 → v2 (text) | v1: 17 setup violations on host readback; v2: 0 violations, +223.23 ps, 562.82 MHz; 262 slew DRV residual |
| [TPU](designs/tpu/pnr/runs/initial/README.md) | initial | 0 violations @ 2,000 ps; 933.6 MHz |
| [VerCore](designs/vercore/pnr/README.md) | v1, v2 | v1: −521.63 ps; v2: −180.20 ps @ 676 ps target; 1,167.9 MHz; multiplier stage 2 residual |

The bankedwarp v1 → v2 pair is the repository's template for honest physical
design: the failed run is archived beside the fixed one, the fix is argued
function-preserving, and the function gate chain re-ran before P&R. If you
want to know what "doing it right" looks like, read the failure first.

### 9. Your turn: bring your own chip to life

Here is the part this book exists for. Everything above was a demonstration
that the workflow is real and accessible. Now you get to use it. The ladder
has one more rung, and it's yours.

#### Environments

Three equivalent ways in, described in the
[README](README.md#setup) and [COMPANION_BOOK §2](COMPANION_BOOK.md#2-setting-the-stage-environment-and-tools):
WSL Ubuntu (the original setup), the [Dockerfile](Dockerfile) (Python, Icarus,
ORFS, OpenROAD, Yosys, KLayout), or the devcontainer configuration. The labs
need only Python 3 and Icarus Verilog; the physical flow needs the ORFS
toolchain. Nothing here requires a foundry, a license server, or a budget.
A laptop is enough to design, simulate, and verify.

#### The command master list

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

#### Bring your own idea

That last row is the whole book's argument in one command. `bash tools/new_design.sh my_accel`
scaffolds a new design profile — the same contract every design in this
repository follows — and from there you own the loop: write the RTL, write a
testbench that *predicts* the result, run it, compare, and (if you want the
full experience) lay it out and read its finish report. The
[profile guide](designs/README.md) walks through the convention; the
companion books cover the toolchain in depth.

A few honest words about what to expect, because a book that only says "it's
easy!" doesn't prepare you:

- **The first win is small, and that's correct.** Start with something you
  can check by hand — a counter, a shift register, a tiny ALU. The counter
  chapter is your template: predict the awkward edge, write the check, run
  it, compare.
- **It will break, and breaking is the process.** VerCore had two real bugs.
  BankedWarp v1 missed timing. Your design will too. The skill isn't avoiding
  failures; it's predicting, measuring, diagnosing, and fixing without
  breaking function — then keeping the failed run on the shelf.
- **Benchmark something real.** The difference between a toy and a design is
  a workload. Wire your idea to a real check — a known answer, a reference
  model, a held-out test — the way the TPU was checked against a CPU and
  VerCore against Spike and CoreMark.
- **Be honest in your own STATUS.** Record what you proved and what you
  didn't. The culture of this repository is the culture to copy: never
  claim more than the evidence shows.

#### What "done" looks like

A design is done when: its testbench prints the `PASS` line its documentation
claims; `make check` is green (profiles, links, syntax); its physical run is
archived with a verdict in `6_finish.rpt` — including, when the verdict is
negative, the root cause, the fix, and the re-verification chain; and
[STATUS.md](designs/STATUS.md) says so. The six standalone profiles currently
print, from fresh runs:

```text
counter: PASS (reset, hold, increment, wrap)
warp4: PASS (vector add, mask, shared scratchpad, faults)
warp2x4: PASS (divergence, join, independent issue, fault isolation)
bankedwarp: PASS (coalescing, split lines, broadcast, overlap, masking, faults)
tpu: PASS (signed MACs, input stalls, restart, K=255, invalid K)
rng: PASS (reset, known sequence, hold, reseed, zero seed)
```

VerCore's CI path is a fixture smoke test; its full regression needs the
software toolchain.

That's the ladder, end to end: a thirteen-line counter and a language model,
with the same method, the same tools, and the same honesty in between. The
next design on the ladder is yours. Build it, prove it, and keep the receipts.

---

## Appendices

### Appendix A: The design index

Top modules and timing targets come from each `config.mk` / SDC; cell areas
and flop counts from the archived synthesis reports linked in the chapters;
Fmax estimates from the archived finish reports and
[STATUS.md](designs/STATUS.md). Simulation PASS lines are the fresh runs
quoted in chapter 9.

| Design | Top module | Timing target | Cell area (µm²) | Flops | Fmax estimate | Evidence |
| --- | --- | --- | --- | --- | --- | --- |
| [Counter](designs/counter/README.md) | `demo_counter` | 1,000 ps | 6.62 | 8 plain | min period 201.41 ps | [smoke](designs/counter/pnr/runs/smoke/README.md) |
| [Warp4](designs/warp4/README.md) | `gpu_warp_tile` | 2,000 ps | 4,882.40 | 4,041 async + 1,024 plain | 554.1 MHz | [initial](designs/warp4/pnr/runs/initial/README.md) |
| [Warp2x4](designs/warp2x4/README.md) | `dual_warp_tile` | 2,000 ps | 9,054.53 | 8,233 async + 1,024 plain | 543.54 MHz | [initial, text](designs/warp2x4/pnr/runs/initial/README.md) |
| [BankedWarp](designs/bankedwarp/README.md) | `banked_warp_tile` | 2,000 ps | 9,708.57 | 8,239 async + 1,024 plain | 562.82 MHz (v2) | [v1/v2, text](designs/bankedwarp/pnr/runs/README.md) |
| [TPU](designs/tpu/README.md) | `tpu_tile` | 2,000 ps | 1,411.46 | 814 plain | 933.6 MHz | [initial](designs/tpu/pnr/runs/initial/README.md) |
| [VerCore](designs/vercore/README.md) | `vercore` | 676 ps (paper) | 2,505 ex-cache (v2) | — | 1,167.9 MHz (v2) | [v1/v2](designs/vercore/pnr/README.md) |
| [RNG](designs/rng/README.md) | `xorshift32_rng` | 2,000 ps | — | 32 state | — | [pnr guide](designs/rng/pnr/README.md) |

### Appendix B: Tools and versions

Fresh versions used for the outputs quoted in this book (WSL Ubuntu 24.04):
**Icarus Verilog 12.0 (stable)**, **Python 3.12.3**. The EDA toolchain
versions (Yosys, OpenROAD, ORFS, KLayout) are recorded in
[COMPANION_BOOK appendix B](COMPANION_BOOK.md#appendix-b-tool-versions).

The shared tools live under `tools/` and are documented in
[tools/README.md](tools/README.md): the simulation and physical-run
launchers, the warp assembler and cycle profiler (`benchmarks/`), the
verification scripts (`verification/`: `check_designs.sh`, `check_links.py`,
DRC summary), the GPGPU-Sim adapter (`benchmarks/gpgpu_sim/`), and the
placement visualization (`visualization/`).

### Appendix C: Where things live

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
`designs/vercore/sw/coremark/` are the EEMBC benchmark, also Apache-2.0.*
