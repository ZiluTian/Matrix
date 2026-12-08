# From C to chip layout: a guide to VerCore

This guide assumes you have written a small C program and know binary and
hexadecimal. You can follow it without knowing Verilog, RISC-V assembly, or
chip design. The repository's worked example provides one thread through
the project: store `41`, load it, add `1`, check for `42`, and check that
multiplying it by `3` gives `126`.

| If you want to understand… | Start here |
| --- | --- |
| What was reproduced and how well it worked | [README results](README.md#results-at-a-glance), then [how to interpret the numbers](#5-interpret-the-benchmark-and-timing-results) |
| How a C program becomes something the CPU can run | [Worked example](example/README.md), then [program → bytes](#1-turn-a-c-program-into-bytes) |
| What the hardware does on each clock | [Core diagram](README.md#core-architecture), then [RTL and the pipeline](#2-read-the-cpu-as-hardware) |
| Why the tests and waveforms are useful | [Simulation and verification](#3-check-the-cpu-in-simulation) |
| How the CPU becomes a physical layout | [Physical design](#4-turn-rtl-into-a-layout) and the [P&R guide](pnr/README.md) |
| Which files are source, tools, or results | [Repository reading map](#6-find-your-way-around-the-repository) |

## 1. Turn a C program into bytes

**RISC-V is an instruction set architecture (ISA).** It specifies what
instructions and registers mean to software. **VerCore is a
microarchitecture:** one way to build hardware that follows those rules.
`RV32I` is the 32-bit base integer ISA. `Zmmul` adds integer multiplication
without the hardware division instructions of the full `M` extension.
There are 32 integer registers; `x0` always reads as zero. The **program
counter (PC)** holds an instruction address. The core omits compressed
instructions, so sequential instructions are four bytes apart.

**Machine code** is the actual binary encoding. **Assembly** gives that
encoding readable names. For example, `lw a5, 0(a5)` reads four bytes at
the address in `a5` and replaces `a5` with the loaded value. `addi`
adds a constant encoded in the instruction, called an **immediate**; `sw`
stores a word; `beq` changes the PC if its operands are equal; `jal` jumps
and saves a return address. `a5` is an alias for `x15`. Names such as `a5`,
`sp` (stack pointer), and `ra` (return address) come from the **ABI**, an
agreement between separately compiled routines about register usage and
data layout. `-march=rv32izmmul` selects the instructions the compiler can
emit; `-mabi=ilp32` selects a 32-bit C data model for `int`, `long`, and
pointers. The `riscv64-unknown-elf-gcc` command can target RV32 with those flags.

| Step | What to look at |
| --- | --- |
| **Cross-compile** on the host for the RISC-V target | [Example code](example/hello.c), [`sw/Makefile`](sw/Makefile), and [`run_test.sh`](tools/run_test.sh). The executable targets VerCore, not the computer running the compiler. |
| **Link** code and data at known addresses | [`vercore.ld`](sw/vercore.ld) puts `.text` (code) at `0x2000`, also the reset PC. `.rodata` holds read-only data, `.data` holds initialized writable data, and `.bss` reserves space for zero-initialized data. |
| Start **bare metal** (without an operating system) | [`crt0.S`](sw/crt0.S) sets `sp` to the top of the 64 KiB RAM, calls `main`, and loops if it returns. The stack grows toward lower addresses. The repository demonstrates bare-metal programs; the paper title's Linux claim is not a Linux boot result for this implementation. |
| Inspect the **ELF** executable | ELF holds machine code, data, and metadata such as where each loadable segment belongs in memory. `objdump -d` **disassembles** the instructions; it does not recover the original C. |
| Build the simulation memory image | [`elf2hex.py`](tools/elf2hex.py) puts ELF loadable segments at their addresses in a byte array and writes one hex byte per line. The testbench uses `$readmemh` to load it. Bytes before `0x2000` still occupy their places in the file. |

`-O0` keeps the example easier to follow; `-O2` lets the compiler change
which instructions it uses while preserving the program's behavior.
For example, `x * 3` can become `(x << 1) + x`, a transformation called
**strength reduction**. Use the example's `-O0` disassembly to see a `mul`
and the `t_mul` test to exercise the multiplier deliberately. A C expression
alone does not prove that a given instruction was executed. `volatile`
tells the compiler that a memory access itself matters; it does not make
the access atomic or create a hardware feature.

## 2. Read the CPU as hardware

**RTL** means *register-transfer level*: describe the values held in
registers and the logic that computes their next values. Verilog modules
describe circuits that operate in parallel. A clock edge is a common
moment when **flip-flops** capture their inputs. **Combinational logic**
(adders, comparators, multiplexers) computes from its inputs without
remembering the previous result. A **multiplexer** selects one input
based on a control signal. The signal `reset_n` is **active low**:
zero means reset is asserted.

When reading `rtl/`, `assign` describes a continuous connection,
`always @*` usually describes combinational logic, and
`always @(posedge clk)` describes work triggered by a rising edge.
`<=` in a clocked block schedules a **nonblocking assignment**: registers
can all take their new values from the old state at the same edge. A
Verilog `reg` declaration alone does not imply a flip-flop. A bounded
loop in synthesizable RTL can describe repeated copies of logic in
hardware rather than iterations at different times.

### Five stages and what they carry

Think of five lab stations working on different instructions at once.
At a clock edge, a **pipeline register** hands the result and its control
information to the next station. `IF/ID`, for example, is the register
between fetch and decode. [`vercore.v`](rtl/vercore.v) holds the core's
pipeline registers, the PC, and the control that advances them.

| Stage | File | What happens to a load such as `lw a5, 0(a5)` |
| --- | --- | --- |
| IF — instruction fetch | [`if_stage.v`](rtl/if_stage.v) | Ask instruction memory for the bits at the PC and compute `PC + 4`. |
| ID — instruction decode | [`id_stage.v`](rtl/id_stage.v) | Decode the opcode, source `rs1`, destination `rd`, and immediate. Read the base address, using a forwarded value if needed. |
| EX — execute | [`ex_stage.v`](rtl/ex_stage.v) | The arithmetic/logic unit (**ALU**) adds the base and offset to form an address. For other instructions it can produce an arithmetic/logic result or select the multiplier result. |
| MEM — memory | [`mem_stage.v`](rtl/mem_stage.v) | Read data at the computed address. Byte and halfword loads extend the value to 32 bits: **sign extension** repeats the sign bit; **zero extension** fills with zeroes. Stores use byte enables to choose which bytes change. |
| WB — writeback | [`wb_stage.v`](rtl/wb_stage.v) | Select the value to write to the destination register, here the loaded word. Other instructions can select an execution result or the return address. |

[`vercore_defs.vh`](rtl/vercore_defs.vh) gives names to shared bit
encodings and controls. The [`regfile`](rtl/regfile.v) stores the integer
registers and lets decode read two operands without waiting for a clock
edge. Writes are clocked; its **write-first bypass** exposes the value
being written if a read asks for the same register.

**Single-issue** means at most one new instruction enters execution per
cycle. **In-order** means younger instructions do not overtake older
ones. An ordinary instruction can still take several cycles from fetch
to writeback (**latency**) while the filled pipeline completes close to
one instruction each cycle (**throughput**).

### Why the pipeline sometimes waits

- **Data dependency and forwarding:** if an `add` produces the next
  instruction's operand, the register file may still contain the old
  value. The core sends the result directly back to decode. EX wins
  over MEM, and MEM over WB, because the youngest matching writer has
  the newest value. This path is also called **bypassing**.
- **Load-use hazard:** the instruction immediately after a load may
  ask for the value while the load is still computing its address in
  EX. Decode holds the PC and `IF/ID` for a cycle and inserts a **bubble**
  (an invalid slot) into `ID/EX`. The load advances to MEM so its value
  becomes available. Holding a stage in place is a **stall**.
- **Control hazard:** the next sequential instruction can already be
  fetched when decode discovers that a branch or jump goes elsewhere.
  VerCore resolves the redirect in ID and discards that fetched
  instruction. Discarding work that should not execute is a **flush**.
- **Multicycle execution:** when the multiplier starts, the core holds
  its pipeline while the result is pending. `mul_out_valid` says the
  result can be used; `mul_out_ready` lets the execution stage acknowledge
  it. That agreement is a **handshake**. Memory and register-write
  controls are gated during the hold so an older operation is not
  performed repeatedly.

### How the multiplier avoids a long chain of additions

[`riscv_zmmul_mul.v`](rtl/riscv_zmmul_mul.v) implements multiplication
like long multiplication, except the rows are shifted binary values.
**Radix-4 Booth recoding** examines overlapping groups of multiplier
bits to choose `−2`, `−1`, `0`, `+1`, or `+2` times the other operand
for each shifted row. This handles two new bits per group. A
**Wallace-style carry-save tree** reduces groups of three rows to two
without waiting for a carry to cross the whole word at each step. Once
only two rows remain, a **carry-propagate adder** computes the final sum.
The 32-by-32-bit product is 64 bits wide; `mul` returns the low half.
The `mulh` variants return the high half, where treating a bit pattern
as signed or unsigned can change the result.

The v2 design inserts registers partway through the tree. This reduces
the logic traversed in one clock but increases multiplication latency.
Here the core stalls for two cycles per multiply. This is a concrete
trade-off between the time required **per cycle** and the number of
cycles required **per program**.

### Memory model, cache, and the core boundary

A real **cache** keeps copies of recently accessed blocks and uses
tags to tell whether a requested block is present. A **miss** can
require a slower memory access. Despite its filename,
[`cache_model.v`](rtl/cache_model.v) is a flat 64 KiB byte-addressed RAM
with separate instruction and data ports. Reads are combinational in
simulation, and writes take effect at a clock edge. **Little-endian**
means the least significant byte of a word is stored at its lowest
address. `dc_byte_en` lets a store change fewer than four bytes.

The RAM belongs to the **testbench**, not the synthesized `vercore`
module. This is why the reports say **ex-cache** (excluding cache).
The simulation does not model realistic cache misses, and the reported
area and power cover the core under the specified interface assumptions.

## 3. Check the CPU in simulation

A **testbench** is code that drives and observes a design in a simulator.
[`vercore_tb.v`](tb/vercore_tb.v) supplies the clock, reset, and memory
image, then watches the **device under test (DUT)**. Icarus Verilog
compiles the Verilog and `vvp` runs the simulation. The `+hex=`,
`+trace=`, and `+max=` arguments supply run-time options to the testbench.
Simulation time is a model: waiting a nanosecond in Verilog does not
establish how fast synthesized gates can run.

The program signals completion by storing a **magic word** (a value
agreed on in advance) to `0x10`: `1` for pass or `0xBAAD` for fail.
[`test_util.h`](sw/test_util.h) implements the convention and the
testbench reads it. This is a tiny communication protocol in simulated
RAM, not a peripheral or a system call.

**Spike** executes the same program according to the ISA.
[`spike_trace2txt.py`](tools/spike_trace2txt.py) turns its commit log
into a stream of `(instruction PC, destination register, value)` triples.
On each RTL register-write event, the testbench consumes the next triple
and checks it. Where older docs call the comparison *cycle-exact*, read
that as **clocked checking of the ordered register-write stream**:
Spike does not simulate VerCore's pipeline or predict on which VerCore
clock a write should occur. The trace check also does not by itself
compare every store or prove correctness for every program.

| Test or artifact | What it teaches |
| --- | --- |
| [`t_alu.c`](sw/tests/t_alu.c), [`t_branch.c`](sw/tests/t_branch.c), [`t_mem.c`](sw/tests/t_mem.c), [`t_mul.c`](sw/tests/t_mul.c) | **Directed tests** deliberately exercise particular operations and dependencies. A passing suite provides evidence for those cases; it is not a proof for all possible input sequences. |
| [`t_md5.c`](sw/tests/t_md5.c) and the [host harness](tools/host_md5/) | A larger workload with known answers exercises shifts, rotates, and memory. The companion book explains why shifting a 32-bit C value by 32 or more is **undefined behavior**: C does not specify the result, even if a CPU instruction has a defined shift rule. |
| [`results/sim/`](results/sim/) | ELF is the executable, HEX is the byte image, `commit.log` is Spike's execution log, `.trace` is its filtered comparison stream, and `run.log` is the RTL simulator output. |
| [Waveform guide](results/README.md#2-waveforms--real-gtkwave-renders-of-the-t_mul-run) | A **VCD** (Value Change Dump) records signal transitions over simulated time. GTKWave plots them. Start with the clock, the multiplier's start/valid/ready signals, and the stall signal; then inspect internal product rows. `X` means unknown in simulation, not a third physical logic level. |

## 4. Turn RTL into a layout

**EDA** (electronic design automation) is the set of software tools that
transform a circuit description and check it. The **front end** describes
and functionally verifies the circuit. The **back end** turns it into
geometry: where the cells are placed, how they are wired, and whether
the resulting paths are fast enough. **PPA** stands for power,
performance, and area.

**ASAP7** is a predictive 7 nm **PDK** (process design kit). A PDK
describes the process's geometry rules and electrical assumptions. A
**standard-cell library** is a catalog of ready-made circuits such as
NAND gates, buffers, and flip-flops, with physical and timing models.
ASAP7 results are estimates for this research platform. The project did
not fabricate or measure a chip.

| Stage | Beginner's interpretation |
| --- | --- |
| **Logic synthesis** (Yosys + ABC) | Infer registers and logic from RTL, optimize them, and map them to cells from the selected library. The **netlist** names each cell and the nets that connect it. A **flat** netlist brings the module instances into a single design level for optimization. A separate hierarchy-preserving build supplies area estimates by RTL module for the logical floorplan. |
| **Floorplan** (OpenROAD) | Choose the die outline, usable core region, pin locations, and initial power grid. [`vercore_config.mk`](pnr/config/vercore_config.mk) targets 55% core utilization at this step; utilization compares cell area with available core area. The placement density setting controls how tightly the placer packs cells. Core area, die area, and total cell area are different quantities. |
| **Placement** | Give each cell a location. Global placement finds good approximate locations; legalization moves cells onto valid sites without overlaps. Distance matters because wires take space and contribute delay. |
| **Clock-tree synthesis (CTS)** | Insert buffers and branches to carry the clock to registers. **Latency** is the time for the clock to reach an endpoint; **skew** is the difference in arrival time between endpoints. An ideal pre-CTS clock does not model the distributed network. |
| **Routing** | Global routing chooses coarse paths and predicts congestion (demand for tracks relative to capacity); detailed routing chooses actual track and via locations. An **antenna** rule limits exposed conductor area that could collect charge and damage a gate during fabrication. |
| **Extraction and finish** | Estimate wire resistance and capacitance (**parasitics**), run final timing and vectorless power analysis, and merge the layout into GDS. **Fill** can refer to filler cells in placement rows or to metal shapes added for process density. |

[OpenROAD Flow Scripts (ORFS)](https://openroad-flow-scripts.readthedocs.io/)
orchestrates these steps. [`run_synth.sh`](../../tools/run_synth.sh) stages the
RTL and configuration into ORFS. OpenROAD is the physical-design engine
and OpenSTA is the timing analyzer. Tcl is a scripting language many
EDA tools accept for commands such as `create_clock`; the `.mk` file
supplies Make variables that choose inputs and targets.

### Why there are different metal layers

A chip stacks several planes of wiring separated by insulation. Two
wires can cross in a top-down view without touching if they are on
different planes. A **via** is a conductive connection between layers
where the circuit needs one. Fine lower layers fit many short connections;
upper layers offer space for longer connections and wider power straps.
Preferred horizontal and vertical routing directions make crossings
easier to organize. The process defines the stack; the flow configuration
selects which layers to use for routing.

In [the v2 overview](pnr/README.md#43-per-metal-layer-views), M1 mostly
shows power rails and access vias, M2/M3 carry most signal segments, and
M5/M6 include the long power straps. M8/M9 are outside the configured
signal routing range and show no routed shapes in this DEF. Read each
panel as one height in the stack. The same via is drawn in both panels
it connects, so summing per-panel via counts counts each represented
via twice. The renderer draws wire centerlines and via markers for
readability; the drawings do not replace mask geometry.

### What the design files represent

| File or format | Analogy and role |
| --- | --- |
| **Liberty** (`.lib`, commonly with NLDM delay tables) | A cell's electrical datasheet. The **Nonlinear Delay Model** tabulates delay using inputs such as transition speed and output load. |
| **LEF** | A simplified physical catalog: cell dimensions, pins and obstructions, and technology information such as routing layers. Used to plan routes without all the mask polygons. |
| **SDC**, [`vercore.sdc`](pnr/config/vercore.sdc) | Timing requirements and assumptions: clock period, clock latency, and time budgets for signals coming in or going out. A **virtual clock** is a reference used to constrain I/O without assigning it to a real clock pin. |
| **DEF** (`6_final.def`) | The specific design's floorplan, cell positions, and routing. [`def_layer_images.py`](../../tools/def_layer_images.py) reads it for the layer plots. |
| **SPEF** (`6_final.spef`) | Extracted resistances and capacitances of the routed interconnect, used to estimate path delays. |
| **GDSII** (`6_final.gds`) | Layer-by-layer layout geometry, including the placed standard-cell shapes. Producing this file does not imply manufacturing sign-off. |
| **ODB** | OpenROAD's saved design database, useful for resuming or inspecting intermediate stages. |
| **Gate-level Verilog** (`1_2_yosys.v`, `6_final.v`) | Cell connectivity after synthesis or at the end of physical implementation. It complements the geometry in GDS. |

### What the final checks can establish

- **DRC** (design rule checking) looks for illegal geometry such as narrow
  wires, inadequate spacing, or insufficient via enclosure. OpenROAD's
  router reported zero detailed-route violations. The separate
  [KLayout GDS check](pnr/runs/v2/README.md#read-the-final-gds-drc-report)
  flagged 24,363 report items using the ASAP7 deck in flat mode. A
  marker is a flagged location for one rule; several rules can flag
  the same geometry.
- **LVS** (layout versus schematic) extracts connections from layout
  and compares them with the intended netlist. It was not run here
  because the bundled ASAP7 platform does not provide the required deck
  (machine-readable rule file). A clean GDS merge says the cell layouts
  were found; it is a different check.
- **Power and rail analysis:** the **PDN** (power distribution network)
  delivers supply and ground to the cells. Current through resistance
  causes **IR drop** (`V = I × R`), so local supply voltage can be
  lower than intended. This flow estimates static rail drop and uses
  **vectorless** estimates of switching activity for power. The
  Chipyard tutorial also discusses activity-based analysis using
  **SAIF**, a file summarizing signal switching from simulation.
- **Gate-level simulation** runs a mapped netlist. **SDF** is a format
  for annotating timing delays onto such a simulation. The repo uses
  RTL simulation for functional testing and static timing analysis
  with SPEF for timing; it does not report SDF gate-level simulation.
- **Sign-off** is a decision based on meeting timing, physical, and
  electrical requirements. The current design produced GDS and
  estimates, but missed the setup target, has unresolved GDS DRC
  markers, and has no LVS result.

## 5. Interpret the benchmark and timing results

**CoreMark** is a benchmark from EEMBC that exercises linked-list
operations, matrix arithmetic, and a state machine that recognizes
text patterns. A **port** adapts the benchmark to a new environment.
The upstream code in [`sw/coremark/`](sw/coremark/) includes operating
system ports and its own run rules. The VerCore port in
[`sw/coremark_port/`](sw/coremark_port/) uses stores to `0x14` to mark
the timed region and writes the result words into RAM for the
testbench. A **CRC** is a compact checksum; expected CRCs help
check that the kernels computed the right results. The **2K** run uses
2,000 bytes of benchmark data and the prescribed seeds (initial input
values). Agreement with the expected CRCs does not measure speed by itself.

- **Cycles per instruction (CPI)** = cycles ÷ instructions. The
  testbench counts instructions entering EX and reports 1.2497 for the
  v2 timed region. Spike is the functional reference, not the source of
  this timing count.
- **CoreMark iterations per second** = iterations × assumed clock in
  Hz ÷ timed cycles. Ten v2 iterations take 3,930,554 simulated cycles:
  `10 × 1.48e9 / 3,930,554 ≈ 3,765`. That uses the paper's 1.48 GHz
  as a common comparison clock and is not a measurement on real hardware.
  **CoreMark/MHz** removes the assumed frequency from that score.
- **Static timing analysis (STA)** calculates delays along paths from
  timing models and constraints without running a benchmark. A
  **setup check** asks whether data reaches the receiving register
  early enough before its clock edge; a **hold check** asks whether the
  old data remains there long enough after the edge. **Capacitance**
  is electrical load, **fanout** is the number of recipients a net
  drives, and **slew** is how quickly a signal rises or falls.
- **Slack** is how much timing margin a path has. Negative setup slack
  means the arrival missed the deadline. **WNS** is worst negative slack;
  **TNS** is the sum of negative slacks across violating endpoints.
  A **critical path** is a path that limits the clock under the chosen
  constraints. A **corner** specifies assumptions about process,
  voltage, and temperature; estimates depend on those assumptions.
- **Fmax** is an estimated maximum frequency obtained from the
  reported minimum clock period. The 676 ps target is about 1.479 GHz.
  In v2 the worst setup slack was −180.20 ps and the minimum
  reported period was about 856.2 ps, corresponding to 1,167.9 MHz.
  The path in the [finish report](pnr/runs/v2/6_finish.rpt) runs between
  registers in the second multiplier stage. The
  [v1/v2 comparison](results/paper_comparison.md) shows how pipelining
  helped timing while increasing the cycle count.

## 6. Find your way around the repository

| Files | How to read them |
| --- | --- |
| [`spec/requirements.txt`](spec/requirements.txt) and [`design_proposal.md`](spec/design_proposal.md) | The first is the assignment from the paper; the second is a plan for implementing it. Compare the proposal with the current RTL when studying changes such as the v2 multiplier. |
| [`COMPANION_BOOK.md`](COMPANION_BOOK.md) | The detailed narrative: environment and tools, design and verification, bugs found, and the physical-design experiment. Appendices provide reproduction commands, stage timings, and figures. |
| [`rtl/README.md`](rtl/README.md), [RTL](rtl/), [`tb/`](tb/) | The module map, the actual hardware description, and its simulation harness. Follow top-level wiring in `vercore.v` before reading the multiplier's arithmetic. |
| [`example/`](example/), [`sw/`](sw/) | The worked example, test programs, bare-metal startup, and benchmark port. The upstream CoreMark platform ports and generated documentation describe portability to other systems. |
| [`pnr/README.md`](pnr/README.md), [`pnr/config/`](pnr/config/), [`pnr/runs/`](pnr/runs/) | The physical-design inputs, flow instructions, and run outputs. Start with `6_finish.rpt` for the final timing verdict. Use the flow log to locate when a stage ran or failed. |
| [`results/README.md`](results/README.md), [`results/paper_comparison.md`](results/paper_comparison.md) | Simulation artifacts, GTKWave views, and the measured comparison with the paper, including differences between the two runs. |
| [`run_test.sh`](tools/run_test.sh), [`run_all_tests.sh`](tools/run_all_tests.sh), [`run_coremark_test.sh`](tools/run_coremark_test.sh) | The normal software-to-RTL entry points. `cm_score.py` converts cycles and clock frequency into a rate; `cm_v1v2_check.py` compares recorded results. |
| [`synth_hier.sh`](tools/synth_hier.sh), [`run_synth.sh`](../../tools/run_synth.sh), [`flow_stage_times.py`](../../tools/flow_stage_times.py) | The hierarchy-preserving area study, the actual implementation flow, and the runtime-log reader. The installer, build, compatibility, and diagnostic scripts in `tools/` help reproduce the pinned environment or investigate failures. |
| [`arch_diagram.py`](tools/arch_diagram.py), [`floorplan_modules.py`](tools/floorplan_modules.py), [`floorplan_stages.py`](tools/floorplan_stages.py), [`def_layer_images.py`](../../tools/def_layer_images.py) | Four different views: architectural connectivity, module area, actual placed-instance locations classified by name, and routed layers parsed from DEF. Only the latter two use placed or routed coordinates. |
| [`waveform_shots.sh`](tools/waveform_shots.sh), `tools/vcd_*.py`, `tools/t_mul.gtkw`, `tools/t_mul_export.tcl` | Waveform export and inspection. The `.gtkw` file saves the viewer setup; the Tcl script drives the export. Slicing a VCD shortens what the viewer has to load. |
| [`HANDOVER.md`](HANDOVER.md), [`.gitattributes`](../../.gitattributes), [`.gitignore`](../../.gitignore) | The handover records development state. Git LFS stores selected large artifacts separately from small Git pointer files; `git lfs pull` fetches their contents. Ignored build files are local, disposable outputs. |
