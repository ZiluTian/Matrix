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

A quick note on what this book is. The
[Background](#background-what-every-rung-assumes) section carries every
idea the ladder assumes — the repository's one contract, RTL, simulation,
the flow from RTL to layout, and how to read the results — so a first-time
reader can follow every chapter without leaving the book; the repository
also keeps a quick-tour copy of that material in
[BEGINNERS_GUIDE.md](BEGINNERS_GUIDE.md). This book is the argument and
the journey — *why* chip design is open to you, and *what* you can
actually build. Every number quoted here was captured from a fresh run on
2026-12-10 with Icarus Verilog 12.0 and Python 3.12.3, or from an archived
run report linked in place. Each chapter says which is which. No marketing.
No hand-waving. If something is hard, we say it's hard.

---

## Contents

**Background: what every rung assumes**

- [The repository is one contract](#the-repository-is-one-contract)
- [RTL is state and logic](#rtl-is-state-and-logic)
- [Rehearsing without a chip](#rehearsing-without-a-chip)
- [From a CUDA kernel to instruction words](#from-a-cuda-kernel-to-instruction-words)
- [From RTL to layout](#from-rtl-to-layout)
- [Define the constraint file](#define-the-constraint-file)
- [Reading the numbers](#reading-the-numbers)
- [Environment and tools](#environment-and-tools)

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

## Background: what every rung assumes

This section carries every idea the ladder assumes, so a first-time reader
can follow every chapter without leaving the book. It assumes you have
written a small program and know binary and hexadecimal; it does not
assume Verilog, GPU programming, or chip design. Read it once before the
ladder, or dip into a subsection whenever a chapter uses a word you have
not met. The repository also keeps a quick-tour copy of this material in
[BEGINNERS_GUIDE.md](BEGINNERS_GUIDE.md); this section is the published
home. The VerCore CPU has its own deep dive, the
[VerCore reproduction guide](designs/vercore/VERCORE_REPRODUCTION.md).

### The repository is one contract

Every design lives in `designs/<name>/` and follows the same
[profile contract](designs/README.md):

| File | What it is |
| --- | --- |
| `rtl.f` | The hardware sources, in compilation order. Icarus Verilog and the physical-design flow both build from this list. |
| `sim.f` | Extra testbench sources the simulation runner adds. |
| `sim.top` | The testbench module the simulator starts from. |
| `config.mk` | Physical-design settings: top module, technology, floorplan, and the timing-constraint file. |
| `constraint.sdc` | Timing requirements: the clock period and budgets for signals entering and leaving the design. See [define the constraint file](#define-the-constraint-file). |
| `example/README.md` | A runnable worked example: input, hardware trace, and the observable result. Required for every design, and linked from its design README. |

Two shared runners consume the contract from the repository root:

```bash
bash tools/run_sim.sh counter build/counter.vvp   # simulate
bash tools/run_synth.sh --design counter          # synthesize through GDS
```

The first needs only Icarus Verilog. The second needs the
[ORFS toolchain](tools/README.md#install-or-check-the-toolchain) described
in [Environment and tools](#environment-and-tools) below. The shared
[tools](tools/README.md) directory also holds the `new_design.sh` scaffold
that copies the counter contract into a new folder — placeholder RTL, a
self-checking testbench, and the profile files — and proves the placeholder
with the simulation runner before you replace anything. Continuous
[integration](.github/workflows/ci.yml) simulates every standalone profile,
runs a VerCore smoke program, and checks the documentation links on each
push. Because every profile keeps the same contract, one runner simulates
all of them and one physical flow lays them all out.

### RTL is state and logic

**RTL** means *register-transfer level*: describe the values held in
registers and the logic that computes their next values. Verilog modules
describe circuits that operate in parallel. A clock edge is a common
moment when **flip-flops** capture their inputs. **Combinational logic**
(adders, comparators, multiplexers) computes from its inputs without
remembering the previous result. A **multiplexer** selects one input
based on a control signal. The signal `reset_n` is **active low**: zero
means reset is asserted.

When reading any `rtl/` folder:

- `assign` describes a continuous connection.
- `always @*` usually describes combinational logic.
- `always @(posedge clk)` describes work triggered by a rising edge, and
  `<=` inside it is a **nonblocking assignment**: every register takes
  its new value from the *old* state at the same edge.
- A Verilog `reg` declaration alone does not imply a flip-flop.
- A bounded loop in synthesizable RTL can describe repeated copies of
  logic in hardware rather than iterations at different times.

The [counter](designs/counter/README.md) is the smallest complete
example: one 8-bit register, an enable, and logic that detects when the
value wraps from 255 back to zero. Follow it through the
[worked example](designs/counter/example/README.md) to see the
state-change-on-an-edge idea you will reuse everywhere.

### Rehearsing without a chip

A **testbench** is code that drives and observes a design in a simulator.
It supplies the clock and reset, watches the **device under test (DUT)**,
and reports pass or fail. Icarus Verilog compiles the Verilog and `vvp`
runs the simulation; plus-sign arguments such as `+reference_rom` supply
run-time options to the testbench. Simulation time is a model: waiting a
nanosecond in Verilog does not establish how fast synthesized gates can
run.

A good testbench is **self-checking**: it compares computed values
against independently known answers and prints an explicit `PASS` line.
What `PASS` proves is exactly what the assertions cover — the counter's
`PASS` covers reset, hold, increment, and wrap; the Warp4 `PASS` covers
its output words and register snapshots; see each design's
[testbench guide](designs/README.md) for the full list.

Some designs add an **independent oracle** — a second opinion that did not
grow up inside the testbench. VerCore compares every committed register
write against Spike, a RISC-V instruction-set simulator; the warp designs
cross-check lane outputs against an independent Python checker and,
optionally, a live [GPGPU-Sim](https://github.com/gpgpu-sim/gpgpu-sim_distribution)
run in PTX. The repository's rule follows from all of this: **no RTL change
is accepted until the design's own testbench passes**, and VerCore
additionally requires its full directed suite (5/5 PASS, zero mismatches)
before any physical-design run.

A **VCD** (Value Change Dump) records signal transitions over simulated
time; GTKWave plots them. Each warp design links an annotated render of
its waveform, which is how claims about specific clock edges are made
visible. `X` means unknown in simulation, not a third physical logic
level.

### From a CUDA kernel to instruction words

The warp designs execute a small RISC-V-plus-SIMT instruction set, but
the natural way to write their kernels is CUDA. The bridge is
[PTX](https://docs.nvidia.com/cuda/parallel-thread-execution/),
NVIDIA's virtual instruction set: a compiler turns CUDA into PTX, and a
GPU's hardware turns PTX into real instructions. This repository runs
the same kernels through two independent implementations — the RTL in
Icarus, and GPGPU-Sim, a software model of a CUDA GPU — and compares the
stored results, not the cycle counts. The
[GPGPU-Sim tutorial](tools/benchmarks/gpgpu_sim/TUTORIAL.md)
walks the full path; each warp design's worked example shows the
translation for its own kernel:

- [Warp4: the vector-add kernel in PTX](designs/warp4/example/README.md#follow-the-kernel-from-cuda-to-ptx)
- [Warp2x4: a divergent branch in PTX](designs/warp2x4/example/README.md#follow-the-kernel-from-cuda-to-ptx)

The shared idea: one instruction decoded once can drive four lanes that
each read their own registers. The warp designs make the **active mask**
explicit — a bit per lane saying which lanes may write back — which is
exactly what PTX predication does on a real GPU.

### From RTL to layout

**EDA** (electronic design automation) is the set of software tools that
transform a circuit description and check it. The **front end** describes
and verifies the circuit. The **back end** turns it into geometry: where
the cells are placed, how they are wired, and whether the resulting
paths are fast enough. **PPA** stands for power, performance, and area.

**ASAP7** is a predictive 7 nm **PDK** (process design kit). A PDK
describes the process's geometry rules and electrical assumptions. A
**standard-cell library** is a catalog of ready-made circuits such as
NAND gates, buffers, and flip-flops, with physical and timing models.
ASAP7 results are estimates for this research platform; nothing here was
fabricated or measured on real silicon.

Every design follows the same pipeline; only the hardware inside it
changes:

```
design decision (spec → proposal)
        │
        ▼
rtl/*.v   synthesizable hardware, listed in rtl.f
        │
        ▼   simulation loop (tools/run_sim.sh)
tb/       self-checking testbench → explicit PASS line
        │   independent oracles where available (Spike for VerCore,
        │   Python checkers, GPGPU-Sim in PTX for the warp designs)
        ▼   physical design (tools/run_synth.sh)
ORFS: synth → floorplan → place → cts → route → finish
        │   constraints from constraint.sdc; ASAP7 platform
        ▼
reports + GDS in the ORFS workspace, archived per design
```

Each stage has a job and a gate — the check that decides whether its
output may be trusted and the next stage started:

| Stage | What it does | What makes you trust it |
| --- | --- | --- |
| **Logic synthesis** (Yosys + ABC) | Infer registers and logic from RTL, optimize them, and map them to cells from the selected library. The **netlist** names each cell and the nets that connect it. | The cell/area report is sane against the RTL's complexity, and **no latches were inferred** (grep the Yosys log for `$dlatch`/`$_DLATCH_` — every state element must be a flip-flop). ORFS does not run formal equivalence here; the downstream STA plus the fact that the *same RTL* passed simulation is the practical assurance. |
| **Floorplan** (OpenROAD) | Choose the die outline, usable core region, pin locations, and initial power grid. **Utilization** compares cell area with available core area; core area, die area, and total cell area are different quantities. | Utilization equals the configured target; the power-grid connectivity check passes (`PSM-0040 All shapes on net VDD are connected`); the tap-cell count is above zero (latch-up protection). |
| **Placement** | Give each cell a location. Global placement finds good approximate locations; legalization moves cells onto valid sites without overlaps. Distance matters because wires take space and contribute delay. | Detail-place DRC is clean (no overlaps); half-perimeter wire length (HPWL) is reported. Place-stage slack is a sanity signal only — it is optimistic before clock-tree synthesis and routing. |
| **Clock-tree synthesis (CTS)** | Insert buffers to carry the clock to registers. **Latency** is the time for the clock to reach an endpoint; **skew** is the difference in arrival time between endpoints. | The clock-skew report shows setup skew far below the clock period, insertion delays are balanced, and the CTS-stage STA gives the first Fmax estimate. |
| **Routing** | Global routing chooses coarse paths and predicts congestion (demand for tracks relative to capacity); detailed routing chooses actual track and via locations. An **antenna** rule limits exposed conductor area that could collect charge during fabrication. | **DRC violations = 0** (`DRT-0199 Number of violations = 0`) and **antenna = 0**; post-route STA is the first *real* timing verdict, because wire and slew delays are now included. Routing is the long pole: roughly three quarters of flow time. |
| **Extraction and finish** | Estimate wire resistance and capacitance (**parasitics**), run final timing and power analysis, and merge the layout into GDS. | Final STA against the SDC (WNS/TNS plus `report_clock_min_period`); IR drop reported; the cell-type area breakdown sums to the reported design area; and the GDS merge is intact — KLayout reports `All LEF cells have matching GDS/OAS cells` and `No orphan cells in the final layout`. An orphan-cell warning means the GDS is not a faithful mirror of the routed netlist. |

[OpenROAD Flow Scripts (ORFS)](https://openroad-flow-scripts.readthedocs.io/)
orchestrates these steps; [`run_synth.sh`](tools/run_synth.sh) stages
any design profile into it and captures the full log. The archived
[counter smoke run](designs/counter/pnr/runs/smoke/README.md) is the
smallest complete example of a finished run, and the
[VerCore P&R guide](designs/vercore/pnr/README.md) is the most detailed
one, including per-metal-layer views: lower layers fit many short
connections, upper layers carry long power straps, and a **via** is a
conductive connection between layers. Per-stage wall-clock runtimes are
measured in the [VerCore reproduction guide's Appendix
D](designs/vercore/VERCORE_REPRODUCTION.md#appendix-d-stage-runtimes-and-correctness-gates),
and any flow log can be parsed with
[`tools/benchmarks/flow_stage_times.py`](tools/benchmarks/flow_stage_times.py).

The final checks decide what the run proves. **DRC** (design rule
checking) looks for illegal geometry; **LVS** (layout versus schematic)
compares extracted connections with the netlist. The archived runs here
report router DRC counts, and some still carry [KLayout marker
counts](designs/counter/pnr/runs/smoke/README.md) — a flagged marker is
one rule flagging one location. Producing GDS does not imply
manufacturing sign-off. Chapter 8 lists exactly what the archived
evidence does and does not prove.

End to end, the gate chain is:

```
RTL edit ──► Icarus compile clean ──► testbench PASS (+ independent oracle)
         ──► synth stat sane, no latches ──► floorplan PDN connected
         ──► place DRC clean ──► cts skew ok ──► route DRC/antenna 0
         ──► finish: STA vs SDC + GDS orphan-check ──► results recorded
```

Each arrow is a place where work can be thrown away cheaply: a bug
caught at the testbench stage costs minutes; the same bug caught
post-route costs a full flow run plus a redesign cycle.

### Define the constraint file

The physical-design flow never guesses how fast your design must run or
how long signals take to arrive from outside it. It reads those facts
from the **constraint file** (`constraint.sdc`, an **SDC** — Synopsys
Design Constraints — file). Every timing number in the next subsection is
only as honest as this file: loosen the clock and a hard design looks
fast; tighten it and a comfortable design looks broken. The tool trusts
the constraint, so the constraint is the engineer's responsibility.

Four questions decide a good SDC, and the repository's three examples
answer them at increasing sophistication:

1. **What clock period must the design meet?** This is the target
   frequency turned into picoseconds (ORFS/ASAP7 times in ps). The
   [counter](designs/counter/constraint.sdc) targets `period 1000`
   (1000 MHz, a smoke target chosen to expose violations),
   [warp4](designs/warp4/constraint.sdc) targets `period 2000`
   (500 MHz), and [VerCore](designs/vercore/pnr/config/vercore.sdc)
   targets `period 676` — the paper's reported 1.48 GHz. The period is a
   *requirement you choose*, matched to the design's real purpose; the
   flow reports whether the gates meet it and what minimum period is
   actually achievable.
2. **How long do inputs take to arrive and outputs to settle?** A design
   does not see the whole clock period: a signal from a neighbouring
   block is already late arriving, and the next block needs your output
   settled early. `set_input_delay` and `set_output_delay` reserve that
   margin. The simple counter and warp4 files reserve a fixed slice
   (`100` and `200` ps); VerCore reserves a *fraction of the period*
   (`clk_io_pct 0.2`, 20%), which scales correctly if the clock changes.
3. **Which corner?** A **corner** fixes the process, voltage, and
   temperature assumptions. ORFS's default ASAP7 corner is best-case
   fast; the same netlist is slower at worst-case. State the corner your
   target applies to, because the frequency you can promise moves with
   it.
4. **How does the clock reach the registers?** Before clock-tree
   synthesis there is no real clock network, so the flow models clock
   arrival with `set_clock_latency`. VerCore reserves ~12% of the period
   for it. Ignoring this pretends the clock arrives for free and reports
   timing that placement and CTS will not honour.

Common practices the examples demonstrate:

- **Budget I/O as a fraction of the period** (`clk_io_pct`), not a fixed
  number, so a retargeted clock keeps a consistent margin. The fixed
  `set_input_delay 100` in the counter is fine for a fixed-target smoke
  run but would need revisiting if the period changed.
- **Model the pre-CTS clock** with a separate ideal I/O clock and
  `set_clock_latency`, so I/O-to-register paths are checked against a
  realistic arrival rather than an ideal one. VerCore's SDC creates a
  `vclk_core_clock` for exactly this.
- **Use ORFS-style variables** (`set clk_period`, `set clk_io_pct`, then
  `expr`) so one change retimes the whole file. Compare the three-line
  counter SDC with VerCore's parameterised one.
- **Constrain what the design actually owns.** VerCore synthesises the
  core only; the cache model is testbench-side and stays out of the
  SDC, so the area and timing describe the paper's "ex-cache" core.

A useful discipline: after any run, check that the reported minimum
period is *below* your target with real margin, and that the worst path
is one you recognise. If every path is clean but the clock feels too
easy, the constraint is too loose — tighten it and re-run. A constraint
that every path passes comfortably is not a constraint; it is a
description. See the [results guide](designs/vercore/pnr/REPORTS.md) for
reading the slack numbers the constraint produces.

### Reading the numbers

- **Static timing analysis (STA)** calculates delays along paths from
  timing models and constraints, without running anything. A **setup
  check** asks whether data reaches the receiving register early enough
  before its clock edge; a **hold check** asks whether the old data
  remains long enough after the edge. **Capacitance** is electrical
  load, **fanout** is the number of recipients a net drives, and **slew**
  is how quickly a signal rises or falls.
- **Slack** is how much timing margin a path has. Negative setup slack
  means the arrival missed the deadline. **WNS** is worst negative
  slack; **TNS** is the sum of negative slacks. A **critical path**
  limits the clock under the chosen constraints, and **Fmax** is the
  frequency implied by the reported minimum period.
- **CPI** (cycles per instruction) is a simulation measurement, not a
  timing result: it says how many clock cycles work costs, independent
  of how fast the gates can run. VerCore's
  [results guide](designs/vercore/VERCORE_REPRODUCTION.md) explains how
  the two combine into a benchmark score.
- A **corner** specifies assumptions about process, voltage, and
  temperature; every estimate in this repository depends on them. The
  [report walkthrough](designs/vercore/pnr/REPORTS.md) reads a real
  finish report line by line.

Chapter 8 applies these words to the evidence ledger: what each
archived column proves, and what it does not.

### Environment and tools

Everything here runs on Linux tooling. The original reproduction host is
Windows with WSL Ubuntu 24.04, driving the flow from a root shell; the
[Dockerfile](Dockerfile) and
[devcontainer](.devcontainer/devcontainer.json) package the same
environment for an unprivileged `flow` user with the repository mounted
at `/work`. On a shared Linux server with neither root nor Docker,
[`tools/install/install_linux.sh`](tools/install/install_linux.sh)
reproduces the pinned toolchain entirely in user space: it fetches
[micromamba](https://mamba.readthedocs.io/), a single static binary, and
uses it to pull a prebuilt Yosys and the OpenROAD runtime libraries from
conda-forge; downloads the pinned OpenROAD deb from VaultLink and
extracts it with `dpkg-deb -x` — no root, because the deb already bundles
its OR-Tools and absl libraries; clones ORFS at the pinned commit; and
writes an `env.sh` that exports `ORFS_ROOT`, the tool paths, and the
`LD_LIBRARY_PATH`/`LD_PRELOAD` the extracted OpenROAD needs. Run
`bash tools/install/bootstrap.sh --check` on any host to see which tools
are missing and the shortest fix.

Two hard-won environment lessons, recorded because they cost real
debugging time:

- **PowerShell mangles complex shell logic.** `$(...)`, nested quotes,
  and `$_` get eaten or reinterpreted on the way through. The rule
  adopted: any non-trivial logic lives in a shell script under `tools/`
  and is invoked through WSL; one-liners stay trivial.
- **WSL `/tmp` is not durable** across separate `wsl` invocations in this
  setup; anything that must survive between steps goes into the repo tree
  or a named path like `/root/...`.

The exact tool versions behind every number in this book are in
[Appendix B](#appendix-b-tools-and-versions); the full tool inventory —
simulation, profiling, visualization, verification, and diagnostics — is
in [tools/README.md](tools/README.md). The flow runs against a pinned
May-2026 ORFS worktree rather than master; the
[reproduction guide's §7.3](designs/vercore/VERCORE_REPRODUCTION.md#73-the-toolchain-journey-the-honest-part)
explains why.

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
- **One flow, two worlds.** The [shape of the flow](#from-rtl-to-layout)
  has two halves. The **simulation** half compiles RTL and testbench with
  Icarus Verilog and runs them (`bash tools/run_sim.sh <design>
  build/<design>.vvp`); a design passes only if its testbench prints a
  `PASS` line that covers the claims the documentation makes. The
  **physical** half runs Yosys synthesis and the OpenROAD flow through
  place, clock-tree synthesis, and route on the ASAP7 educational library,
  then reads the finish reports ([stage gates](#from-rtl-to-layout) and
  [stage runtimes](designs/vercore/VERCORE_REPRODUCTION.md#appendix-d-stage-runtimes-and-correctness-gates)).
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
[STATUS.md](designs/STATUS.md): the RNG profile is listed in the status
table like every other design, and its archived evidence is just as
complete. It stays an interlude here because of what it teaches,
repeatability, and the order of the lessons, not because anything is
missing.)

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

Every design in this part is told the same way, because the method is the
lesson. Each chapter walks six beats: **what the design must do and the one
example that proves it**, then the **logical plan** (with a picture), then
the **RTL and the physical plan**, then the **simulation** and what its
results mean, then the **physical design stage by stage** — what placement,
clock-tree synthesis, and routing actually did on the ASAP7 library — and
finally the **finish report**, read and summarized. When you finish a
chapter you will have watched one idea travel all the way from a sentence to
a layout that meets its timing, with the receipts for every step.

### 3. The smallest complete chip

Start small on purpose. The [counter](designs/counter/README.md) is the
repository's worked example of the method at minimum scale: [thirteen lines
of Verilog](designs/counter/rtl/demo_counter.v), one 8-bit register, no
submodules, no memories, five ports. That's it. And yet it is a *complete*
design — it goes all the way through simulation, synthesis, place-and-route,
and DRC, exactly like the big designs later. Learning the whole workflow on
the smallest possible thing is the fastest way to learn it.

#### What it must do, and the running example

The counter has one job: count. It is an 8-bit up-counter with a synchronous
reset and an enable, so the things it must do are small and complete — count
up on each enabled clock, hold its value when the enable is low, drop to zero
on reset, and wrap from 255 back to 0 when it overflows. Those four behaviors
are the entire contract, and the testbench checks all of them.

The [worked example](designs/counter/example/README.md) that runs through
this whole chapter is the awkward one: **the wraparound edge**, the 256th
enabled rising edge, at 2575 ns in the testbench timeline. There, `count` is
255 (`0xff`) and `enable` is 1, so the counter must roll over to zero. That
single edge is where a counter is most likely to be wrong, so it is where we
aim the proof.

#### The logical plan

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

![Counter datapath: count feeds an incrementer and next-value selection logic, then is stored in an eight-bit register](designs/counter/images/counter_datapath.svg)

Here is how the running example maps onto that plan. At the wraparound edge,
`reset` is 0 and `enable` is 1, so the middle row of the table wins: the
next value is `count + 1`. The 8-bit adder computes `0xff + 1 = 0x100`, but
there is no ninth bit and no carry flag, so bit 8 is simply dropped and the
register captures `8'd0`. The example *is* the incrementer and the priority
mux doing exactly what the table says, at the one moment it is hardest to
get right.

#### RTL and the physical plan

The RTL is a single module, `demo_counter`, with five ports: `clk`, `reset`,
`enable`, and the eight-bit `count` output. No submodules, no memories — the
[synthesis report](designs/counter/pnr/runs/smoke/synth_stat.txt) calls each
storage cell `DFFHQx4_ASAP7_75t_R`, shortened here to `DFFHQx4`. It is a
**one-bit D flip-flop**: on the rising edge of `CLK`, it samples its data
input `D` and updates its output `Q`; between edges, `Q` holds. The `x4`
suffix identifies the cell's output-drive variant. The cell has no reset or
enable pin, so the logic in front of `D` implements the table above,
including hold by feeding the current value back. Eight cells store the eight
bits of `count`.

The physical plan is set in `config.mk` and the SDC: a 20 × 20 µm die with a
16 × 16 µm core, a low 0.30 place density (room for the ASAP7 power straps),
and a 1,000 ps clock constraint. That is the whole target: count correctly,
and fit inside 1,000 ps per clock.

#### Simulation: does it work?

The testbench drives reset, hold, increment, and the wrap, sampling on the
falling edge and checking `count === step[7:0]`. A passing run proves all
258 checks from reset through wrap. A fresh run prints:

```text
counter: PASS (reset, hold, increment, wrap)
```

Notice what just happened, because it's the whole book in miniature. We
predicted a specific, awkward moment (the roll-over), wrote a check that
would *fail* if the hardware got it wrong, ran it, and compared. The counter
counted — which is the one job it will ever have — and it counted correctly
all the way around.

#### Physical design, stage by stage

Now the same design becomes geometry. The archived [smoke
run](designs/counter/pnr/runs/smoke/README.md) walks the OpenROAD flow, and
the counter is small enough that you can picture every step:

- **Floorplan.** The 20 × 20 µm die and core are defined, and the tool
  reports early timing under ideal clocks and wire-load estimates: worst
  slack **+812.56 ps**, minimum period 187.44 ps. That early number is
  optimistic on purpose — there is no real clock tree or wire yet — and it
  exists to catch a design that is hopeless before spending time on it.
- **Place.** The synthesizer maps the design to 8 `DFFHQx4` flops — exactly
  one per `count` bit — plus the incrementer and mux logic, for **6.62 µm²**
  of cell area. The [placement image](designs/counter/images/physical_floorplan.png)
  shows the cells sitting in the die.
- **Clock-tree synthesis.** The single clock is buffered and distributed to
  the eight flip-flops so they all capture on the same edge.
- **Route.** The detailed router connects everything. The archived
  [`5_route_drc.rpt`](designs/counter/pnr/runs/smoke/5_route_drc.rpt) is
  empty because the router recorded **zero** violations.

The counter's run predates the per-stage flow-log archive, so the floorplan
and finish reports above are the bookends; `make synth DESIGN=counter`
reproduces the whole walk.

#### The finish report

The [finish report](designs/counter/pnr/runs/smoke/6_finish.rpt) is the
verdict, measured after routing and extraction — the realistic numbers, not
the optimistic floorplan ones:

| Reading | Value | What it means |
| --- | --- | --- |
| Setup / hold violations | 0 / 0 | Timing met at the 1,000 ps target |
| Worst slack | **+798.59 ps** | The critical path misses its deadline by nearly 0.8 ns — comfortable |
| Minimum period | 201.41 ps | The design *could* run at ~4,965 MHz; the 1,000 ps target has huge margin |
| Clock skew (setup) | 1.16 ps | The clock arrives at nearly the same instant everywhere |
| Slew / fanout / cap | 0 / 0 / 0 | No signal-quality flags |
| Vectorless power | 0.027 mW | Tiny — eight flops and a little logic |
| Detailed-route DRC | 0 (empty report) | The router found nothing to flag |
| Flat KLayout DRC | 553 markers | Geometry flags on the educational deck, not timing (chapter 8) |

Read that way, the finish report says exactly what the counter promised: it
counts, it wraps, and it does so with a layout that meets timing with room to
spare. The 553 KLayout markers are the one number to keep in proportion —
they are geometry flags from the asap7deck check, discussed in chapter 8,
not evidence of a timing problem.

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
like a lot. It becomes tractable one decision at a time. Each of the three
designs below gets the same six beats, with the emphasis on what that design
adds.

#### Warp4: vector add under a mask

**What it must do, and the running example.** Warp4 must execute one warp —
four lanes sharing a program counter — on a kernel, honoring a lane mask that
says which lanes are allowed to act. The [worked
example](designs/warp4/example/README.md) is a vector add stored in the
testbench ROM as eight words: `lane_id x1`, `slli`, two `lw`, `addi`,
`set_mask 0xf`, `add x4, x2, x3` (`00310233`), `sw x4, 32(x1)`, `halt`
(`0000200b`). In plain terms: every lane figures out its own id, loads two
numbers from shared memory, adds them, and stores the result — but only the
lanes the mask allows. That kernel is the thread we pull through all six
beats.

**The logical plan.**

![Warp4 logical floorplan: shared fetch and decode drive four lanes with private register files; one lane at a time accesses the scratchpad](designs/warp4/images/warp4_tile.svg)

Shared fetch and decode feed four lanes, each with a private register file,
and the lanes take turns at the single scratchpad port. The running example
maps directly: the `set_mask 0xf` instruction is the lane mask, and the
profiler's per-lane write histogram shows lane 2 writing `x4` **twice fewer**
times than lane 0 — because the `0xb` launch masks lane 2 out of the `add`.
The plan and the example agree, and the disagreement between lanes is the
evidence that the mask works.

**RTL and the physical plan.** The tile is five modules — `regfile`,
`rv32_alu`, `warp_decode`, `warp_core`, `gpu_warp_tile` — and it reuses the
VerCore register file and ALU rather than reinventing them. The physical plan
targets 45% core utilization, 0.55 place density, a 2,000 ps clock, on a
112.162 µm square die.

**Simulation: does it work?** A fresh run prints:

```text
warp4: PASS (vector add, mask, shared scratchpad, faults)
```

The [profiler](tools/README.md#assemble-and-profile-warp-programs) reads the
same words back as disassembly and samples the waveform: **193 clock
cycles**, 19 unique words, and that per-lane write histogram. The fault test
masks the load to `0b0001`: lanes 1–3 would address bytes 128–136, outside
the 128-byte scratchpad, and only lane 0's load runs — the fault path is
checked too, not just the happy path.

**Physical design, stage by stage.** The archived [flow
log](designs/warp4/pnr/runs/initial/warp4_flow.log) records the design's
area and utilization after every stage, and the story it tells is the one
you'd expect:

| Stage | Placed area (µm²) | Utilization | What happened |
| --- | --- | --- | --- |
| Floorplan | 5,104 | 47% | Die defined; early slack +903.83 ps under ideal clocks |
| Global + detailed place | 4,956 | 46% | Cells placed; the resizer trims oversized ones, so area dips |
| Clock-tree synthesis | 5,123 | 47% | Clock tree added: 5,065 sinks clustered into 252 groups on `BUFx24` buffers; area jumps |
| Route → finish | 5,123 | 47% | Wires routed; area holds |

The dip at place and the jump at CTS are the two honest signatures of a
physical flow: placement optimizes, then the clock tree adds real buffers.
Timing follows the same arc — early slack +903.83 ps is optimistic, and the
extracted finish tells the real story (next beat).

**The finish report.** From the [finish
report](designs/warp4/pnr/runs/initial/6_finish.rpt): 0 setup/hold
violations at the 2,000 ps target, worst slack **+195.27 ps**, minimum
period 1,804.73 ps (a 554.10 MHz estimate), setup skew 23.23 ps, and **90
max-slew violations** kept as a documented residual — a "slew" violation
means a signal's voltage is changing too slowly for the library's taste, a
signal-quality flag, not a timing miss. Vectorless power is 35.3 mW with a
1.3% worst static IR drop, and the detailed router recorded zero DRC
violations. The tile meets its clock, and the one blemish is named and
explained rather than hidden.

#### Warp2x4: two warps, one issue slot

**What it must do, and the running example.** Real programs don't execute the
same instruction on every thread forever. Sometimes threads disagree — one
takes a branch, another doesn't — and the hardware has to juggle them.
Warp2x4 must run two warps that can diverge and rejoin, sharing one issue
slot fairly. The [worked example](designs/warp2x4/example/README.md) is a
`beq` program that diverges, defers the fallthrough, and rejoins at a `join`
PC.

**The logical plan.**

![Warp2x4 logical floorplan: two warp cores with a round-robin issue arbiter and a branch-split protocol](designs/warp2x4/images/warp2x4_tile.svg)

Warp2x4 instantiates the warp core twice (`ENABLE_DIVERGENCE=1`) with entry
PCs `0x000` and `0x100`, and adds the round-robin issue arbiter and the
branch-split protocol (`NO_SPLIT` / `TAKEN_PATH` / `FALLTHROUGH_PATH`). The
example maps onto it exactly: the `beq` splits the two warps down different
paths, the arbiter grants the single issue slot between them, and the join
reconverges. The headline behavior the example follows is:

```text
warp 1 finished with warp 0 stalled at PC=00000014 (10 bypass grants)
```

That single line is the whole point of the design: two warps, sharing one
issue slot, getting out of each other's way correctly.

**RTL and the physical plan.** The tile reuses Warp4's `warp_core` and adds
`dual_warp_tile` on top; the register file and ALU are still VerCore's. Same
physical plan as Warp4 — 45% utilization, 0.55 place density, 2,000 ps
clock — but on a larger 149.849 µm die, because there are now two of
everything.

**Simulation: does it work?** A fresh run prints:

```text
warp2x4: PASS (divergence, join, independent issue, fault isolation)
```

The profiler counts the run: **115 cycles**, 17 fetch-stall cycles (the
testbench withholds warp 0's first taken-path instruction on purpose), a
split-state timeline of 73/28/14, and grant arbitration of 62 idle / 41 warp
0 / 12 warp 1. The numbers say the arbiter really did spend its cycles
splitting the difference between two warps.

**Physical design, stage by stage.** The [flow
log](designs/warp2x4/pnr/runs/initial/warp2x4_flow.log) tells the same
structural story as Warp4, at twice the scale:

| Stage | Placed area (µm²) | Utilization | What happened |
| --- | --- | --- | --- |
| Floorplan | 9,484 | 47% | Early slack +933.10 ps under ideal clocks |
| Global + detailed place | 9,240 | 46% | Resizer trims; area dips |
| Clock-tree synthesis | 9,559 | 48% | 9,257 sinks clustered into 460 groups; area jumps |
| Route → finish | 9,560 | 48% | Wires routed; area holds |

**The finish report.** From the [finish
report](designs/warp2x4/pnr/runs/initial/6_finish.rpt): 0 setup/hold
violations at 2,000 ps, worst slack **+160.19 ps**, minimum period 1,839.81
ps (543.54 MHz estimate), setup skew 23.52 ps, and **zero** slew violations
— cleaner signal quality than Warp4. Vectorless power is 67.9 mW with a 1.4%
worst static IR drop, and the router recorded zero DRC violations. Two warps,
one issue slot, timing met.

#### BankedWarp: coalescing, and a timing fix that earns its keep

**What it must do, and the running example.** The last warp design tackles
memory. Real memory accesses are wasteful if you serve them one lane at a
time; real GPUs *coalesce* them — gather the addresses a warp touches and
serve them together. BankedWarp must do that with four banks of shared memory
and a per-warp coalescer. The [worked example](designs/bankedwarp/example/README.md)
is a split-line load of `12, 16, 20, 24`, which touches two rows and should
produce two bank grants.

**The logical plan.**

![BankedWarp logical floorplan: two warps with separate coalescers, three grant paths, and four shared banks](designs/bankedwarp/images/bankedwarp_tile.svg)

Each grant serves one 16-byte row, masked to the banks the addresses actually
touch. The example maps onto it precisely: the split-line load produces bank
masks `0b1000` (bank 3, row 0) then `0b0111` (banks 0–2, row 1), and the
profiler's load-bank histogram shows each mask **exactly once** in a
189-cycle run. Coalescing happened, and it happened the right number of
times.

**RTL and the physical plan.** BankedWarp adds `coalesce_line` and
`banked_warp_tile` to the Warp4 core; the register file and ALU are still
VerCore's. The physical plan is unchanged (45% utilization, 0.55 place
density, 2,000 ps clock) on a 154.882 µm die — the largest warp tile, because
the memory system is now four banks wide.

**Simulation: does it work?** A fresh run prints:

```text
bankedwarp: PASS (coalescing, split lines, broadcast, overlap, masking, faults)
```

That PASS line is a checklist of the memory behaviors the design promises —
coalescing, split lines, broadcast, overlap, masking, and the fault paths —
and the profiler confirms the coalesced load splits across banks exactly once
per mask.

**Physical design, stage by stage — and a failure worth keeping.** BankedWarp
carries the repository's clearest timing story, and it's worth telling
carefully, because it's what real engineering feels like. The v1 run
**missed** the 2,000 ps target on the host-readback output: 17 setup
violations, all on that port. (A "setup violation" means a signal arrived too
late for the clock edge that was supposed to capture it — the chip would miss
its beat.) The fix was function-preserving: the host gets its own direct read
path, `host_word[bank] = words[host_row]`, identical to the muxed path by the
mutual exclusion of `host_ready_o` (no host access while any warp is active).
And here's the part that separates real hardware work from wishful thinking:
**function was re-verified before the layout was re-run.** Only then did the
v2 re-run happen. The [v2 flow
log](designs/bankedwarp/pnr/runs/v2/bankedwarp_flow.log) records the stage
progression:

| Stage | Placed area (µm²) | Utilization | What happened |
| --- | --- | --- | --- |
| Floorplan | 10,140 | 47% | Early slack +898.64 ps under ideal clocks |
| Global + detailed place | 9,877 | 46% | Resizer trims; area dips |
| Clock-tree synthesis | 10,210 | 47% | 9,263 sinks clustered into 470 groups; area jumps |
| Route → finish | 10,210 | 47% | Wires routed; area holds |

**The finish report.** The [v2 finish
report](designs/bankedwarp/pnr/runs/v2/6_finish.rpt) closes the story: 0
setup/hold violations, worst slack **+223.23 ps**, minimum period 1,776.77 ps
(562.82 MHz estimate), setup skew 26.15 ps. The [v2
archive](designs/bankedwarp/pnr/runs/v2/README.md) documents the residual
honestly: 262 max-slew DRV violations (worst 396.01 ps against the 320 ps
limit) as a signal-quality residual, timing itself fully met. Vectorless
power is 51.7 mW with a 0.9% worst static IR drop. The
[v1 failure](designs/bankedwarp/pnr/runs/v1/README.md) is archived beside it,
because the failure is part of the evidence.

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

#### What it must do, and the running example

The tile must compute a matrix product the way a systolic array does: stream
the operands in, let each cell accumulate its partial sum, and read the
answers out — and it must do that *correctly*, including for signed numbers,
under input stalls, and across restarts. The running example that proves it
is a product you can check by hand: `C[0,0] = -24` from the fixed operands
`[1,-2,3] · [4,5,-6]`. If the tile gets −24 right, including the signs, the
core arithmetic is trustworthy. We then scale the same tile up to a 5×3
times 3×5 matmul and check every output against a CPU.

#### The logical plan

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
lets the operands stream past. The running example maps onto this exactly:
the three accepted pairs for `C[0,0]` meet at cell `(0,0)` and contribute `4`,
`-10`, and `-18` to the sum `-24`, which the host reads back as `ffffffe8`
(the 32-bit two's-complement encoding).

#### RTL and the physical plan

The RTL is two modules — `systolic_mac` (one processing cell) and `tpu_tile`
(the 4×4 array plus its controller) — and the whole machine is the array
geometry you just saw. The physical plan targets 45% core utilization, 0.55
place density, and a 2,000 ps clock on a 64.005 µm square die: a compact tile,
because the interesting work happens in the regularity of the array, not in
peripheral logic.

#### Simulation: does it work?

From the repository root, with Icarus Verilog and Python 3 (commands
verified fresh on 2026-12-10):

```bash
bash tools/run_sim.sh tpu build/tpu.vvp
python3 designs/tpu/example/run_matmul.py designs/tpu/example/edge_tiles.json \
  --vvp build/tpu.vvp --profile build/matmul.csv
```

The testbench prints `tpu: PASS (signed MACs, input stalls, restart, K=255,
invalid K)` and checks `C[0,0] = -24`. The runner then multiplies a 5×3
matrix by a 3×5 matrix — output 5×5, so four launches on the 4×4 array — and
checks every output against a CPU reference. The first row is
`[-24, -28, 14, -13, 378]`. The profiler prints one verbatim line per tile
launch:

```text
TPU_PROFILE 9 3 0 6
```

That is **9 busy cycles per launch**: three accepted input beats, no stalls,
and six drain cycles for the operands to finish moving through the array.

The [matmul lab](designs/tpu/example/MATMUL_LAB.md) is the repository's
cleanest input→hardware→output trace, and the best example in the whole book
of "predict, run, compare" done right. Now change one thing: inserting two
idle edges per tile changes no result but raises busy cycles 9 → 11 per
launch. Dividing the 75 useful multiply-accumulates by the peak MAC slots
(`16 × busy`) gives **13.0% utilization without stalls and 10.7% with** — a
measured statement about padding, fill/drain, and host stalls, not about cell
activity. This is the habit that makes hardware engineering honest: you don't
argue about whether the array is "fast," you change one variable, measure, and
let the number speak.

#### Physical design, stage by stage

The [flow log](designs/tpu/pnr/runs/initial/tpu_flow.log) records the tile
becoming geometry:

| Stage | Placed area (µm²) | Utilization | What happened |
| --- | --- | --- | --- |
| Floorplan | 1,430 | 46% | Early slack +1,023.81 ps under ideal clocks |
| Global + detailed place | 1,399 | 45% | Resizer trims; area dips |
| Clock-tree synthesis | 1,429 | 46% | 814 sinks clustered into 47 groups on `BUFx16f` buffers; area jumps |
| Route → finish | 1,429 | 46% | Wires routed; area holds |

The measured post-route floorplan labels the logic groups whose names
survived synthesis.

![Measured post-route placement of the tensor tile, with named cell groups and measured areas](designs/tpu/images/physical_floorplan.png)

#### The finish report

The [finish report](designs/tpu/pnr/runs/initial/6_finish.rpt) is the
verdict: 0 setup/hold violations at the 2,000 ps target, worst slack
**+928.87 ps**, minimum period 1,071.13 ps (a 933.59 MHz estimate), setup
skew 12.15 ps, and zero slew, fanout, and capacitance violations. Vectorless
power is a modest 1.6 mW with a 0.2% worst static IR drop — the array is
small and regular, so it sips power — and the detailed router recorded zero
DRC violations. Of everything built so far, the TPU has the most timing head-
room, which is what you'd expect from a design whose critical path is just a
MAC cell and a sum register.

*Real-workload check:* matrix multiplication — the workload underneath nearly
every modern algorithm — checked element-by-element against a CPU, with the
clock-cycle cost and MAC utilization measured, not estimated.

### 6. A CPU from a published paper

The ladder's deepest rung is also its most convincing. The
[VerCore](designs/vercore/README.md) is a faithful reproduction of the Design
Conductor paper's RISC-V CPU, rebuilt **from the paper's requirements
document alone** — no source code, just the specification. The full narrative
lives in the [reproduction guide](designs/vercore/VERCORE_REPRODUCTION.md);
this chapter walks the same six beats and links rather than duplicates.

Why this matters for a public audience: it's the strongest possible answer to
"can I really do chip design?" If you can rebuild a published CPU from its
specification, verify it cycle-for-cycle against a reference, and benchmark it
with real workloads, then the gate really is open. VerCore is the proof.

#### What it must do, and the running example

The CPU must execute real RISC-V programs correctly — integer arithmetic,
branches, loads and stores, multiplies — at the behavior the paper specifies.
The running example is the `hello` workload: compute a result, check it is
`42`, then multiply by `3`. It is small enough to trace by hand and real
enough to exercise the pipeline. We then benchmark with CoreMark, the
industry-standard embedded benchmark, and an MD5 K-table check.

#### The logical plan

![VerCore pipeline and memory: one instruction followed through IF to WB](designs/vercore/images/vercore_pipeline.png)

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
ex-cache area metric (paper: 2,809 µm²) directly. The `hello` example maps
onto this plan as real instructions flowing through those five stages, with
the forwarding network feeding results forward before they are written back.

#### RTL and the physical plan

The RTL is nine modules — the five pipeline stages (`if_stage`, `id_stage`,
`ex_stage`, `mem_stage`, `wb_stage`), the register file, the ALU, the ZMMUL
multiplier, and the `vercore` top. The physical plan targets the paper's
676 ps clock and 55% core utilization on a 68.150 µm die, and the ex-cache
boundary means the synthesized area is directly comparable to the paper's
number.

#### Simulation: does it work?

Verification is cycle-exact against Spike, the reference RISC-V simulator
([§4](designs/vercore/VERCORE_REPRODUCTION.md#4-the-verification-harness-cycle-exact-against-spike)):
directed tests, the `hello` workload (check the result is `42`, then multiply
by `3`), CoreMark, and an MD5 K-table check. CI runs a small hand-encoded
fixture; the full suite (`bash designs/vercore/tools/run_all_tests.sh`) needs
GCC and Spike. The harness caught two real bugs — a shift-amount mux bug in
`ex_stage.v` and undefined behavior in the MD5 length padding — each
documented with its root cause
([§5](designs/vercore/VERCORE_REPRODUCTION.md#5-the-bugs-the-harness-caught)).

Read that again: a CPU that was *supposed* to work, built carefully from a
specification, still had two real bugs — and the harness found them, because
it compared against real workloads instead of trusting the author. That's not
a failure of the process. That's the process working.

#### Physical design, stage by stage, and the v2 redesign

The physical-design story is the repository's most complete failure-and-fix
arc, told in
[§7.5](designs/vercore/VERCORE_REPRODUCTION.md#75-the-timing-verdict--and-the-v2-redesign).
The [v2 flow log](designs/vercore/pnr/runs/v2/vercore_flow_v2.log) records
the stage progression of the redesigned core:

| Stage | Placed area (µm²) | Utilization | What happened |
| --- | --- | --- | --- |
| Floorplan | 2,354 | 57% | Die and core defined at the paper's 55% target |
| Global + detailed place | 2,437 | 59% | Cells placed and resized |
| Clock-tree synthesis | 2,504 | 61% | 1,813 sinks clustered into 90 groups on `BUFx16f` buffers |
| Route → finish | 2,505 | 61% | Wires routed; the ex-cache area the paper compares against |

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
  PASS, and CoreMark re-measured at 3,765 iter/s at the paper's 1.48 GHz
  target — 2.45% more cycles per iteration than v1's 3,858, the latency
  price of the pipeline split that lifted the achievable clock from
  834.9 MHz to 1,167.9 MHz.

#### The finish report

The [v2 finish report](designs/vercore/pnr/runs/v2/6_finish.rpt) improved
everything and still missed, and the book says so with the numbers: worst
slack **−180.20 ps**, an 856.20 ps period (a 1,167.95 MHz estimate) against
the 676 ps target, and 152 setup violations concentrated on multiplier stage 2
(936.7 ps arrival against 756.5 ps required, TNS −17.1 µs). The rest is
clean: setup skew 17.60 ps, zero slew/fanout/capacitance violations, router
DRC and antenna all zero, and 24,363 flat KLayout DRC markers. Vectorless
power is down to 16.2 mW with 0.51–0.59% static IR, and the ex-cache area is
2,505 µm² — **0.89× the paper's 2,809 µm²**. The +40% frequency and ~3× power
cut came at ~115 µm² of pipeline registers, well worth it; the residual is
documented with its next levers (cut the tree one level earlier, or a
three-stage tree).

This is the most honest chapter in the book, and it's honest on purpose. v2
*still* missed the timing target — and the book says so, with the numbers,
the root cause, and the next move written down. That's the culture you'd be
joining if you picked this up: not "ship it and hope," but "measure it, admit
it, improve it." The [paper
comparison](designs/vercore/results/paper_comparison.md) puts the reproduction
beside the paper's numbers; the [microarchitecture
page](designs/vercore/MICROARCH.md) maps every deep topic to its section.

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

This chapter uses the same six beats, with one honest adjustment: Pico-LLM is
not a new chip. It is a *workload* run on the TPU tile, so its physical-design
and finish-report beats are the TPU's, linked rather than repeated.

#### What it must do, and the running example

The model must generate text — continue a prompt — with every matrix product
computed on the tile, and it must do so correctly enough that we can
benchmark it on sentences it has never seen. The running example is a
three-token continuation that ends `purr . <eos>`, and the held-out
evaluation that follows it.

The model is small on purpose: 36-token vocabulary, eight-token context, one
attention head. The corpus ([`corpus.py`](designs/tpu/example/corpus.py))
defines six animal/sound pairs and 12 sentence patterns; training produces 72
sentences and 558 next-token targets (seed 7, 600 steps, final loss 0.554302
per target). Before each product the host scales operands to signed INT8; the
array accumulates exactly in INT32; the host descales. (INT8/INT32 are just
small and large integer types — the point is that the accumulation is exact,
no floating-point rounding sneaking in.)

#### The logical plan

The logical plan is the mapping from model to tile: each token needs 45
tiles — 12 for the query/key/value projections, 12 for attention scores,
value mixing, and the attention output, 12 for the feed-forward layers, and
9 for the vocabulary projection — so a three-token continuation runs
**135 tiles** (45 × 3). Each tile is one of the 4×4 launches from chapter 5. The walkthrough traces one real dot product
— row 3, column 0 of the query matrix — through eight signed products (sum
`−5645` in INT32, ≈ `−0.7020` after descaling) to the cell that computed it,
using the skew arrival rule from chapter 5. The picture is the same TPU
microarchitecture; what changes is that the operands are now weights and
activations from a trained model instead of hand-checked test vectors.

#### RTL and the physical plan

There is no new RTL and no new layout. Pico-LLM reuses `tpu_tile` exactly as
laid out in chapter 5; the model's weights, the INT8 scaling, and the host
sequencing all live in software around the tile. That is the point of building
the ladder in this order: the language model needs no new silicon, only the
silicon you already proved.

#### Simulation: does it work?

A fresh RTL run prints:

```text
Pico-LLM: PASS (135 RTL tiles; INT32 products and final logits match CPU)
prompt: At night, a little cat can
generated: purr . <eos>
```

with step-1 logits `purr=33.577` beating `quack=27.494`. The held-out
evaluation matches: `12/12 held-out continuations match`, `12/12
unseen-template continuations match`, token accuracy `72/72 (100.0%)` against
a majority-token baseline of `24/72 (33.3%)`.

Stop and appreciate what that last line means. The model was trained on a
handful of canned sentences, then asked to continue prompts it has **never
seen**, and it matched the reference every time — while doing 100% of its
matrix math on the tile you just learned to design. That is the "benchmark
with real workloads" promise, fully cashed: not a toy that blinks, but a
trained model evaluated on held-out data, on silicon logic you could rebuild
yourself.

#### Physical design and the finish report

Both live in chapter 5. The language model runs on the TPU tile, so its
physical design is the [stage-by-stage walk](#5-the-matrix-machine) and its
finish report is the [TPU finish report](designs/tpu/pnr/runs/initial/6_finish.rpt)
— 0 violations at 2,000 ps, a 933.59 MHz estimate, 1.6 mW. Nothing about the
layout changes when the workload changes from a test matrix to a Transformer;
that is exactly what "the tile is reusable" means.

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
by the flow command.

#### What each column proves, and what it does not

The STATUS guide is explicit about the limits, and the book repeats them
because they are the difference between evidence and marketing:

- **LVS has not been run for any profile.** Layouts are DRC-checked to
  different degrees; none is LVS-clean or sign-off ready. (LVS — layout
  versus schematic — is the check that the drawn layout actually matches the
  circuit. Skipping it is fine for a learning exercise; pretending you did it
  would not be. The Counter
  [equivalence lab](designs/counter/example/gate-level.md) proves synthesis
  preserved the logic — a narrower gap, closed, but not a substitute for
  LVS.)
- **DRC is two different checks.** "router 0" is the OpenROAD detailed
  router's own DRC (the archived `5_route_drc.rpt` is empty because it
  recorded zero violations). The flat KLayout marker counts are a separate
  geometry check on the streamed GDS, archived only for Counter and VerCore.
  Neither is a qualified foundry deck. A DRC marker count never proves or
  disprove timing; the extracted-STA
  columns (WNS, violations, Fmax estimate) are the timing evidence.
- **Power and IR are recorded for every profile**, and they are estimates,
  not measurements. Power is OpenROAD's vectorless estimate from `report_power`
  — not activity-based dynamic power. Static IR is the worst power-grid rail
  drop as a percentage of the 0.77 V supply. Counter's run predates the
  power-grid archive, so it records power but no IR.
- **A DRC marker count is geometry, not timing.** KLayout markers and router
  DRC counts never prove or disprove timing closure.
- **Warp4's 90 slew violations and BankedWarp v2's 262 max-slew DRVs** are
  documented residuals: timing met, signal quality flagged, with the fix
  levers written down.
- **Per-stage flow logs** are archived beside every run except Counter's, so
  the area-and-utilization progression quoted in each chapter's physical-design
  beat is a file you can open, not a number you have to trust.
- **Antenna and EM/IR sign-off are not done.** The router's antenna check
  is a floor, not a full electrical sign-off. VerCore's archive records
  zero router antenna violations; nothing stronger exists for any profile.
- **There is no gate-level timing simulation.** RTL simulation and
  extracted STA are separate worlds; the repository has no SDF-annotated
  gate-level regression.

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
[README](README.md#setup), the [Environment and tools](#environment-and-tools)
section above, and [tools/README.md](tools/README.md#install-or-check-the-toolchain):
WSL Ubuntu (the original setup), the [Dockerfile](Dockerfile) (Python, Icarus,
ORFS, OpenROAD, Yosys, KLayout), or the devcontainer configuration. On a
Linux host with neither root nor Docker,
[`tools/install/install_linux.sh`](tools/install/install_linux.sh) installs
the same pinned toolchain in user space. The labs
need only Python 3 and Icarus Verilog; the physical flow needs the ORFS
toolchain. Nothing here requires a foundry, a license server, or a budget.
A laptop is enough to design, simulate, and verify.

#### The command master list

`<name>` is any profile (`counter`, `rng`, `warp4`, `warp2x4`,
`bankedwarp`, `tpu`); `counter` is only the Makefile's default example,
not a special case. A full flow's transcript lands in
`$ORFS_ROOT/<name>_flow.log`, and its reports and GDS in
`$ORFS_ROOT/flow/results/asap7/<name>/base/`.

| Goal | Command |
| --- | --- |
| Simulate one design | `bash tools/run_sim.sh <name> build/<name>.vvp` |
| Simulate every standalone profile | `make sim-all` |
| Compile every profile, including VerCore | `make compile-all` |
| Full physical flow | `make synth DESIGN=<name>` (or `bash tools/run_synth.sh --design <name>`) |
| Stop after placement | `make synth DESIGN=<name> STAGE=place` |
| Rebuild a grouped floorplan figure | `make floorplan DESIGN=<name>` |
| Links, profiles, script syntax | `make check` |
| Warp tile: simulate + profile | `bash tools/benchmarks/run_profile.sh <name>` |
| Assembler self-test | `make asm-selftest` |
| Matrix lab (CPU vs RTL) | see the [matmul lab](designs/tpu/example/MATMUL_LAB.md) |
| Pico-LLM prompts + evaluation | see the [worked example](designs/tpu/example/README.md) |
| VerCore full regression | `bash designs/vercore/tools/run_all_tests.sh` (needs GCC + Spike) |
| GPGPU-Sim comparison (needs CUDA) | see the [GPGPU-Sim tutorial](tools/benchmarks/gpgpu_sim/TUTORIAL.md) |
| Per-metal-layer images from a routed DEF | `python3 tools/visualization/def_layer_images.py <run>/6_final.def build/<name>-layers` |
| Start a new profile | `bash tools/new_design.sh my_accel` |

#### Bring your own idea

That last row is the whole book's argument in one command. `bash tools/new_design.sh my_accel`
scaffolds a new design profile — the same contract every design in this
repository follows — and from there you own the loop: write the RTL, write a
testbench that *predicts* the result, run it, compare, and (if you want the
full experience) lay it out and read its finish report. The
[profile guide](designs/README.md) walks through the convention; the
[Background section](#environment-and-tools) and
[tools/README.md](tools/README.md) cover the toolchain in depth.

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
quoted in chapter 9. "Cell area" is the synthesized standard-cell area; the
per-stage placed area in each chapter's physical-design beat is larger
because it includes the clock tree and fill cells.

| Design | Top module | Timing target | Cell area (µm²) | Flops | Fmax estimate | Power (vectorless) | Evidence |
| --- | --- | --- | --- | --- | --- | --- | --- |
| [Counter](designs/counter/README.md) | `demo_counter` | 1,000 ps | 6.62 | 8 plain | min period 201.41 ps | 0.027 mW | [smoke](designs/counter/pnr/runs/smoke/README.md) |
| [Warp4](designs/warp4/README.md) | `gpu_warp_tile` | 2,000 ps | 4,882.40 | 4,041 async + 1,024 plain | 554.1 MHz | 35.3 mW | [initial](designs/warp4/pnr/runs/initial/README.md) |
| [Warp2x4](designs/warp2x4/README.md) | `dual_warp_tile` | 2,000 ps | 9,054.53 | 8,233 async + 1,024 plain | 543.54 MHz | 67.9 mW | [initial, text](designs/warp2x4/pnr/runs/initial/README.md) |
| [BankedWarp](designs/bankedwarp/README.md) | `banked_warp_tile` | 2,000 ps | 9,708.57 | 8,239 async + 1,024 plain | 562.82 MHz (v2) | 51.7 mW | [v1/v2, text](designs/bankedwarp/pnr/runs/README.md) |
| [TPU](designs/tpu/README.md) | `tpu_tile` | 2,000 ps | 1,411.46 | 814 plain | 933.6 MHz | 1.6 mW | [initial](designs/tpu/pnr/runs/initial/README.md) |
| [VerCore](designs/vercore/README.md) | `vercore` | 676 ps (paper) | 2,505 ex-cache (v2) | — | 1,167.9 MHz (v2) | 16.2 mW | [v1/v2](designs/vercore/pnr/README.md) |
| [RNG](designs/rng/README.md) | `xorshift32_rng` | 2,000 ps | 54.14 | 32 state | 2,579.33 MHz | 0.125 mW | [initial](designs/rng/pnr/runs/initial/README.md) |

### Appendix B: Tools and versions

Fresh versions used for the outputs quoted in this book (WSL Ubuntu 24.04):
**Icarus Verilog 12.0 (stable)**, **Python 3.12.3**. The full pinned
toolchain behind every physical-design number in this book:

| Tool | Version / identifier | Role |
| --- | --- | --- |
| Host | Windows + WSL Ubuntu 24.04 (root) | Original reproduction host |
| riscv64-unknown-elf-gcc | 13.2 | Bare-metal cross-compiler for VerCore's tests and CoreMark |
| Spike | 1.1.1-dev | RISC-V ISA simulator; golden reference for trace comparison (`--log-commits`) |
| Icarus Verilog | 12.0 | RTL simulation for every design: testbench + design, cycle/insn/CPI measurement |
| Python | 3.12.3 | Score math, trace post-processing, MD5 host harness |
| Yosys | 0.71+ (git bc7e35f27, CMake release build) | Logic synthesis, RTL → ASAP7 gate netlist |
| OpenROAD / OpenSTA | 26Q2-1164-g08f67ee5ec (prebuilt deb) | Place & route, static timing, area |
| ORFS | master clone `/root/ORFS` (5d5989f); **used**: worktree `/root/ORFS-may` (`b23706a6`, 2026-05-19) | The RTL→GDS orchestration flow |
| ASAP7 | ORFS-bundled platform (asap7sc7p5t_* libs, RVT) | 7 nm predictive standard-cell libraries |
| KLayout | 0.30.14 (python module) | GDS handling / DRC support in the finish stage |
| GPGPU-Sim | 4.2.0 (c3eeb6d19016960ab66789efdd8a3200cc30222a), CUDA 12.4.131, `SM7_QV100` | Optional independent GPU check of the warp kernels |

Acquisition notes worth keeping: the OpenROAD/OpenSTA prebuilt deb comes
from VaultLink's latest 26Q2 release; Yosys must be **built from master**,
because the ORFS synthesis scripts use `read_verilog -defer -sv` and
`read_liberty -unit_delay`, neither of which exists in the distro's 0.33
(the build traps are documented in
[`tools/install/build_yosys.sh`](tools/install/build_yosys.sh)); and the
flow runs against the pinned May-2026 ORFS worktree, not master — the
[reproduction guide's §7.3](designs/vercore/VERCORE_REPRODUCTION.md#73-the-toolchain-journey-the-honest-part)
explains why.

The shared tools live under `tools/` and are documented in
[tools/README.md](tools/README.md): the simulation and physical-run
launchers, the warp assembler and cycle profiler (`benchmarks/`), the
verification scripts (`verification/`: `check_designs.sh`, `check_links.py`,
DRC summary), the GPGPU-Sim adapter (`benchmarks/gpgpu_sim/`), and the
placement visualization (`visualization/`).

### Appendix C: Where things live

| Topic | Canonical home |
| --- | --- |
| Background: RTL, simulation, flow, numbers | [this book's Background section](#background-what-every-rung-assumes); repo quick tour: [BEGINNERS_GUIDE.md](BEGINNERS_GUIDE.md) |
| Toolchain, install, diagnostics | [tools/README.md](tools/README.md) |
| Profile conventions, adding a design | [designs/README.md](designs/README.md) |
| Per-design microarchitecture | `designs/<name>/MICROARCH.md` |
| GPU designs compared side by side | [designs/GPU_GUIDE.md](designs/GPU_GUIDE.md) |
| CPU reproduction narrative | [designs/vercore/VERCORE_REPRODUCTION.md](designs/vercore/VERCORE_REPRODUCTION.md) |
| Matrix lab | [designs/tpu/example/MATMUL_LAB.md](designs/tpu/example/MATMUL_LAB.md) |
| Pico-LLM walkthrough | [designs/tpu/example/README.md](designs/tpu/example/README.md) |
| Evidence ledger | [designs/STATUS.md](designs/STATUS.md) |
| Per-run physical reports | `designs/<name>/pnr/runs/` |
| Per-stage flow transcripts | `designs/<name>/pnr/runs/<run>/<name>_flow.log` |
| Open-source hardware review | [docs/OPEN_SOURCE_HARDWARE_REVIEW.md](docs/OPEN_SOURCE_HARDWARE_REVIEW.md) |

---

*The Matrix Book, 2026-12-10. Repository license: Apache-2.0 (see
[LICENSE](LICENSE)); the vendored CoreMark sources under
`designs/vercore/sw/coremark/` are the EEMBC benchmark, also Apache-2.0.*