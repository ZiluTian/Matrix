# From RTL to chip layout: a beginner's guide to this repository

This guide assumes you have written a small program and know binary and
hexadecimal. You can follow it without knowing Verilog, GPU programming,
or chip design. It teaches the ideas the whole repository shares, using
the smallest designs as the running examples: the counter for a clocked
design, the warp tiles for a GPU, and VerCore for a full CPU. The
VerCore CPU has its own deep dive, the
[VerCore reproduction guide](designs/vercore/VERCORE_REPRODUCTION.md).
The Matrix Book separates the
[chip-design fundamentals](MATRIX_BOOK.md#background-chip-design-fundamentals)
from the [hands-on Matrix workflow](MATRIX_BOOK.md#9-your-turn-bring-your-own-chip-to-life).
This guide is a quick tour of both.

| If you want to understand… | Start here |
| --- | --- |
| How this repository is organized | [One contract for every design](#1-find-your-way-around-the-repository) |
| What RTL and Verilog actually describe | [RTL is state plus logic](#2-read-rtl-as-state-and-logic) |
| How a design is checked without a chip | [Simulate it](#3-check-a-design-in-simulation) |
| How GPU kernels become instruction words | [Compile a kernel](#4-follow-a-gpu-kernel-from-cuda-to-hardware) |
| How a design becomes a layout | [Turn RTL into a layout](#5-turn-rtl-into-a-layout) |
| How to read the final numbers | [Interpret the timing results](#6-interpret-the-timing-and-area-numbers) |

## 1. Find your way around the repository

Every design lives in `designs/<name>/` and follows the same
[profile contract](designs/README.md):

| File | What it is |
| --- | --- |
| `rtl.f` | The hardware sources, in compilation order. Icarus Verilog and the physical-design flow both build from this list. |
| `sim.f` | Extra testbench sources the simulation runner adds. |
| `sim.top` | The testbench module the simulator starts from. |
| `config.mk` | Physical-design settings: top module, technology, floorplan, and the timing-constraint file. |
| `constraint.sdc` | Timing requirements: the clock period and budgets for signals entering and leaving the design. See [define the constraint file](#define-the-constraint-file). |
| `example/README.md` | A runnable worked example: input, hardware trace, and the observable result. Required for every design. |

Two shared runners consume the contract from the repository root:

```bash
bash tools/run_sim.sh counter build/counter.vvp   # simulate
bash tools/run_synth.sh --design counter          # synthesize through GDS
```

The first needs only Icarus Verilog. The second needs the
[ORFS toolchain](tools/README.md) described in the
[book's Environment and tools section](MATRIX_BOOK.md#environment-and-tools).
The shared [tools](tools/README.md) directory also holds the
`new_design.sh` scaffold that copies the counter contract into a new
folder, and continuous
[integration](.github/workflows/ci.yml) simulates every standalone
profile, runs a VerCore smoke program, and checks the documentation links on each
push.

## 2. Read RTL as state and logic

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

## 3. Check a design in simulation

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

A **VCD** (Value Change Dump) records signal transitions over simulated
time; GTKWave plots them. Each warp design links an annotated render of
its waveform, which is how claims about specific clock edges are made
visible. `X` means unknown in simulation, not a third physical logic
level.

## 4. Follow a GPU kernel from CUDA to hardware

The warp designs execute a small RISC-V-plus-SIMT instruction set, but
the natural way to write their kernels is CUDA. The bridge is
[PTX](https://docs.nvidia.com/cuda/parallel-thread-execution/),
NVIDIA's virtual instruction set: a compiler turns CUDA into PTX, and a
GPU's hardware turns PTX into real instructions. This repository runs
the same kernels through two independent implementations — the RTL in
Icarus, and
[GPGPU-Sim](https://github.com/gpgpu-sim/gpgpu-sim_distribution), a
software model of a CUDA GPU — and compares the stored results, not the
cycle counts. The [GPGPU-Sim tutorial](tools/benchmarks/gpgpu_sim/TUTORIAL.md)
walks the full path; each warp design's worked example shows the
translation for its own kernel:

- [Warp4: the vector-add kernel in PTX](designs/warp4/example/README.md#follow-the-kernel-from-cuda-to-ptx)
- [Warp2x4: a divergent branch in PTX](designs/warp2x4/example/README.md#follow-the-kernel-from-cuda-to-ptx)

The shared idea: one instruction decoded once can drive four lanes that
each read their own registers. The warp designs make the **active mask**
explicit — a bit per lane saying which lanes may write back — which is
exactly what PTX predication does on a real GPU.

## 5. Turn RTL into a layout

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

| Stage | Beginner's interpretation |
| --- | --- |
| **Logic synthesis** (Yosys + ABC) | Infer registers and logic from RTL, optimize them, and map them to cells from the selected library. The **netlist** names each cell and the nets that connect it. |
| **Floorplan** (OpenROAD) | Choose the die outline, usable core region, pin locations, and initial power grid. **Utilization** compares cell area with available core area. Core area, die area, and total cell area are different quantities. |
| **Placement** | Give each cell a location. Global placement finds good approximate locations; legalization moves cells onto valid sites without overlaps. Distance matters because wires take space and contribute delay. |
| **Clock-tree synthesis (CTS)** | Insert buffers to carry the clock to registers. **Latency** is the time for the clock to reach an endpoint; **skew** is the difference in arrival time between endpoints. |
| **Routing** | Global routing chooses coarse paths and predicts congestion (demand for tracks relative to capacity); detailed routing chooses actual track and via locations. An **antenna** rule limits exposed conductor area that could collect charge during fabrication. |
| **Extraction and finish** | Estimate wire resistance and capacitance (**parasitics**), run final timing and power analysis, and merge the layout into GDS. |

[OpenROAD Flow Scripts (ORFS)](https://openroad-flow-scripts.readthedocs.io/)
orchestrates these steps; [`run_synth.sh`](tools/run_synth.sh) stages
any design profile into it. The archived
[counter smoke run](designs/counter/pnr/runs/smoke/README.md) is the
smallest complete example of a finished run, and the
[VerCore P&R guide](designs/vercore/pnr/README.md) is the most detailed
one, including per-metal-layer views: lower layers fit many short
connections, upper layers carry long power straps, and a **via** is a
conductive connection between layers.

The final checks decide what the run proves. **DRC** (design rule
checking) looks for illegal geometry; **LVS** (layout versus schematic)
compares extracted connections with the netlist. The archived runs here
report router DRC counts, and some still carry [KLayout marker
counts](designs/counter/pnr/runs/smoke/README.md) — a flagged marker is
one rule flagging one location. Producing GDS does not imply
manufacturing sign-off.

### Define the constraint file

The physical-design flow never guesses how fast your design must run or
how long signals take to arrive from outside it. It reads those facts
from the **constraint file** (`constraint.sdc`, an **SDC** — Synopsys
Design Constraints — file). Every timing number in §6 is only as honest
as this file: loosen the clock and a hard design looks fast; tighten it
and a comfortable design looks broken. The tool trusts the constraint,
so the constraint is the engineer's responsibility.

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

## 6. Interpret the timing and area numbers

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

---

Ready for the CPU? The
[VerCore reproduction guide](designs/vercore/VERCORE_REPRODUCTION.md)
follows one C program from source text to placed cells, and the
[Matrix Book](MATRIX_BOOK.md) tells the shared story of the
environment, the toolchain, and the flow.
