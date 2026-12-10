# Design Conductor Reproduction: VerCore RISC-V CPU

VerCore is a 32-bit RISC-V CPU that runs small C programs in simulation.
It uses a **five-stage pipeline**: while one instruction is being
executed, a later one can be decoded and another fetched.

The project reproduces the CPU design experiment from
[*Design Conductor: An agent autonomously builds a 1.5 GHz Linux-capable RISC-V CPU*](https://arxiv.org/abs/2603.08716v1).
Starting with the paper's [219-word requirements](spec/requirements.txt),
it implements the RV32I base integer instructions plus Zmmul, the
integer-multiply extension. The programs here run **bare metal**
(without an operating system). Spike provides a reference for checking
register writes, CoreMark measures benchmark work, and OpenROAD maps
the hardware to an ASAP7 layout.

Start with the [beginner's guide](../../BEGINNERS_GUIDE.md) for the
shared ideas, or go directly to the
[VerCore reproduction guide](VERCORE_REPRODUCTION.md) for the deep dive. The
[worked example](example/README.md) follows `41 + 1` from C into the
pipeline and checks that the result is `42`, then multiplies it by `3`.

Want to run the same flow on another RTL design? Start with the
[design profiles](../README.md) and the runnable non-CPU
[counter example](../counter/README.md).

## Results at a glance

| Metric | Reproduction (v2) | Paper |
| --- | --- | --- |
| Directed RTL tests | 5/5 passed; zero register-write mismatches against Spike | — |
| CoreMark at 1.48 GHz | **3,765 iter/s** from 3,930,554 simulated cycles; EEMBC CRCs passed | 3,261 iter/s |
| CoreMark CPI | 1.2497 | ≤ 1.5 requirement |
| Post-route frequency | **1,167.9 MHz** (STA estimate) | 1.48 GHz reported |
| Post-route cell area, excluding cache | **2,505 µm²** | 2,809 µm² |
| Setup slack at the 676 ps SDC target | **−180.20 ps**; target missed on the second multiplier stage | — |

The CoreMark rate uses 1.48 GHz as a common comparison clock. The routed
reproduction does not meet that clock. Pipelining the multiplier raised the
estimated Fmax from 834.9 MHz (v1) to 1,167.9 MHz (v2). See the
[full results and v1/v2 comparison](results/paper_comparison.md).

Read the rows as three different checks: Spike checks **what values the
CPU writes**; cycles per instruction (CPI) counts **how many clock
cycles each instruction costs on average**; static timing analysis
(STA) estimates **how short the clock period can be** in the routed layout. Negative setup slack
means a signal arrives too late for the chosen clock period.

## Run the worked example

Follow [`example/README.md`](example/README.md) from [C source](example/hello.c)
to RISC-V disassembly, pipeline execution, and the synthesized multiplier.
With the [toolchain installed](../../MATRIX_BOOK.md#environment-and-tools),
run from the VerCore design directory in WSL:

```bash
git lfs install
git lfs pull
bash tools/run_test.sh hello
```

Expected: `[TB] RESULT: PASS`, with `cycles=29 insns=24 writes=16 CPI=1.2083`.
For the full directed suite and the ten-iteration CoreMark run:

```bash
bash tools/run_all_tests.sh
bash tools/run_coremark_test.sh 10
```

See [simulation artifacts and expected outputs](results/README.md) and the
[physical-design verification steps](pnr/README.md#5-how-to-verify-correctness--exact-reproducible-steps).

## VerCore files

| Path | Contents |
| --- | --- |
| [`spec/`](spec/) | Paper requirements and design proposal |
| [`rtl/`](rtl/) | Core, pipeline stages, register file, multiplier, and testbench memory model |
| [`designs/`](../) | Selectable RTL, simulation, and ORFS profiles |
| [`example/`](example/) | Worked C-to-pipeline example |
| [`tb/`](tb/) | RTL integration testbench and Spike comparison harness |
| [`sw/`](sw/) | Bare-metal directed tests, MD5, and the CoreMark port |
| [`tools/`](tools/README.md) | VerCore software tests, trace conversion, and architecture figures |
| [`PROFILE.md`](PROFILE.md) | VerCore's RTL list, simulation top, and ORFS configuration |
| [`results/`](results/) | Paper comparison, simulation artifacts, and waveforms |
| [`pnr/`](pnr/) | ORFS configuration, timing constraints, physical-design runs, and layout images |
| [`images/`](images/README.md) | Architecture, logical floorplan, and [physical floorplan](images/README.md#physical-floorplan). |
| [`VERCORE_REPRODUCTION.md`](VERCORE_REPRODUCTION.md) | The reproduction narrative: paper, decisions, bugs, and the verdict. |
| [`MICROARCH.md`](MICROARCH.md) | Quick-reference map: hierarchy, pipeline stages, and where each deep microarchitecture topic lives. |
| [`../../MATRIX_BOOK.md`](../../MATRIX_BOOK.md), [`../../BEGINNERS_GUIDE.md`](../../BEGINNERS_GUIDE.md) | The book (its Background section: shared tool setup) and the repository's beginner tour. |

### Files the runners read

The shared runners select VerCore by looking in `designs/vercore/`.
The sources and detailed physical settings live in their own folders.

| File | What it contains and who uses it |
| --- | --- |
| [`rtl.f`](rtl.f) | The CPU's synthesizable sources, including pipeline stages, register file, ALU, and multiplier. Both the Icarus runner and ORFS build from this list. |
| [`sim.f`](sim.f) | The Verilog header search path, 64 KiB RAM model, and CPU testbench. The Icarus runner adds these simulation inputs to `rtl.f`. |
| [`sim.top`](sim.top) | The module `vercore_tb`. Icarus starts there so the RAM model and Spike-trace checker are included in the simulation. |
| [`config.mk`](config.mk) | The entry point for `run_synth.sh --design vercore`. It imports the [ASAP7 settings](pnr/config/vercore_config.mk) for the hardware module `vercore` and points ORFS to [`pnr/config/vercore.sdc`](pnr/config/vercore.sdc) for timing. |
| [`sim.requires-toolchain`](sim.requires-toolchain) | Marks the default testbench as needing program and trace inputs; CI passes its own tiny fixtures to exercise the CPU without GCC or Spike. |
| [`placement_groups.json`](placement_groups.json) | The plotter reads these name patterns to identify pipeline registers, multiplier, and register-file cells in the measured floorplan. |

From the repository root, the Icarus-only smoke test loads
[`smoke.mem`](tb/smoke.mem) at reset PC `0x2000`. It checks the
[`smoke.trace`](tb/smoke.trace) write `x5 = 1` and stores that value at the
testbench's result address `0x10`:

```bash
bash tools/run_sim.sh vercore build/vercore-smoke.vvp --timeout 180 \
  +hex=designs/vercore/tb/smoke.mem +trace=designs/vercore/tb/smoke.trace +max=100
```

Expect `RESULT: PASS`, one register write, and `mismatches=0`.

Each tracked directory has a README that describes its contents, how to
use them, and what to check. Run VerCore commands from the VerCore design directory
in WSL unless the local README says otherwise.

Git LFS stores the larger simulation images, VCDs, and physical-design
artifacts (DEF, GDS, SPEF, and selected netlists). Build directories
`build/` and `sw/build/` are local scratch space.

## Core architecture

The [design proposal](spec/design_proposal.md) follows the paper's
requirements-to-RTL workflow. The integration testbench compares the
sequence of RTL register writes (instruction PC, destination register,
and value) against Spike's commit log. CPI comes from RTL cycle and
instruction counts.

![VerCore pipeline and memory subsystem](images/vercore_pipeline.png)

*VerCore’s five pipeline stages, register file, forwarding and hazard
controls, and instruction/data memory interfaces. The 64 KiB RAM belongs
to the testbench, so the area, timing, and power figures cover the core
only (the paper calls this “ex-cache”). Regenerate with
`python3 tools/arch_diagram.py images/vercore_pipeline.png`.*

![Logical architectural floorplan](images/floorplan_modules.png)

*Logical floorplan sized by cell area from hierarchy-preserving synthesis.
The multiplier accounts for 1,008 µm² (40.9%) and the register file for
813 µm² (33.0%). Rectangle positions are illustrative. The
[floorplan generation commands and placed-instance view](pnr/README.md#42-floorplan-views)
are in the physical-design guide.*

See [how to read the images](images/README.md): start with the pipeline
and module-area figures, then read the
[layout renders](pnr/images/README.md) and
[simulation waveforms](results/waveforms/README.md).

## Physical design flow

### Physical floorplan

![VerCore's measured placement, with area labels for identifiable pipeline registers, multiplier, and register file](images/physical_floorplan.png)

The [figure guide](images/README.md#physical-floorplan) explains the
post-route cell groups and how to regenerate the image. On the
**68.15 × 68.15 µm** die, the placed register file occupies
**419.44 µm²**, the identifiable multiplier cells **120.08 µm²**, and
the clock tree **44.00 µm²**. Flattened cells without a reliable
group name make up the **1,690.78 µm²** gray area. The measured
groups total **2,484.45 µm²**; filler, tap, and endcap cells are
excluded. These post-route group areas differ from the
hierarchy-preserving synthesis areas above because mapping and
placement change which cells retain their instance names.

### The flow, mapped to the ASAP7 tutorial

The stage structure follows the [Chipyard ASAP7 tutorial](https://chipyard.readthedocs.io/en/latest/vlsi/asap7-tutorial/#tutorial):
synthesis → place-and-route → DRC & LVS → simulation → power/rail analysis.
The table maps the tutorial's steps to the checks performed here.

| Tutorial stage | Tutorial tool | This reproduction | Result |
| --- | --- | --- | --- |
| Synthesis | Genus | Yosys + ABC (`bash ../../tools/run_synth.sh --design vercore synth`) | [Flat netlist](pnr/runs/v2/1_2_yosys.v), ~2,260 µm² |
| Place-and-route | Innovus | OpenROAD (`floorplan`, `place`, `cts`, `route`) | [Placed cells and routed wiring](pnr/runs/v2/6_final.def) |
| DRC | Calibre + encrypted ASAP7 deck | OpenROAD detailed-route DRC and KLayout on the archived GDS (`bash ../../tools/verification/run_gds_drc.sh pnr/runs/v2/6_final.gds`) | Router: 0 violations. Flat ASAP7 KLayout check: [24,363 report markers](pnr/runs/v2/README.md#read-the-final-gds-drc-report). |
| LVS | Calibre + encrypted deck | ORFS ASAP7 does not ship the deck required by its `lvs` target | Not run |
| Simulation (RTL / post-synthesis / post-route) | VCS | Icarus Verilog for RTL; Spike for directed-test comparison | RTL directed suite and CoreMark CRCs passed. VCS was unavailable, and gate-level simulation was not run. |
| Power and rail analysis | Voltus | OpenROAD vectorless power and static IR drop (`finish`) | 16.2 mW estimated power and [0.51–0.59% IR drop](pnr/images/final_ir_drop.webp.png). Dynamic analysis with simulation activity was not run. |
| Sign-off | Calibre DRC/LVS and timing/power closure reports | [Final timing and physical reports](pnr/runs/v2/README.md) | No full sign-off: setup target missed, KLayout flagged final-GDS geometry, and LVS was not run. |

### What the timing and power numbers mean

Think of one register sending a bit through logic and wires to a second
register. The second register samples that bit at a clock edge. **Static
timing analysis (STA)** uses cell timing models and the resistance and
capacitance of routed wires (stored in SPEF) to check when the bit can
arrive. An RTL simulation can produce the right answer on every test
and still miss this physical deadline.

| Report term | What it means and why it matters |
| --- | --- |
| **Setup slack** | Time left before the receiving register's deadline: **required time − arrival time**. In v2 the worst path needed its data by **756.47 ps** and got it at **936.67 ps**, so slack was **−180.20 ps**. A negative value means the next register may sample before the data is stable. |
| **WNS and TNS** | Worst negative slack tells you how far the worst endpoint misses. Total negative slack sums misses across violating endpoints. Read them with the setup violation count: a single bad path calls for a different investigation from many paths missing by a little. |
| **Hold slack** | How long the old data remains stable after the sampling edge beyond the minimum required. Negative hold slack means the new value can arrive too soon. Many hold checks use the same clock edge at both registers, so slowing the clock alone generally does not fix them. v2 reports zero hold violations despite the setup miss. |
| **Clock skew** | The difference in arrival time of a clock edge at two registers. The clock travels through wires and buffers too, so the registers do not necessarily see the edge together. Skew can give one path more setup time while reducing its hold margin. |
| **Slew, capacitance, and fanout** | Slew measures how long a signal takes to change; capacitance is the electrical load; fanout counts the inputs being driven. Long wires or heavily loaded drivers can slow a transition. Check both the reported violations and whether a limit was actually set. |
| **Target clock and Fmax** | The target period is the design constraint (676 ps, about 1.48 GHz). The post-route minimum period is an estimate from the timing model (856.20 ps for v2), corresponding to **1,167.95 MHz** for `core_clock`. That estimate can change with manufacturing process, supply voltage, and temperature assumptions. |
| **Power and IR drop** | Power is estimated energy use per second. Current through the resistance of the power grid changes the local supply voltage (`V = I × R`); a large drop can slow cells or compromise operation. The v2 figures are 16.2 mW estimated power and 0.51–0.59% static rail deviation under the modeled conditions. |

The [annotated finish report](pnr/REPORTS.md) follows the −180.20 ps
multiplier path line by line. Meeting setup and hold is part of timing
closure; full physical sign-off also needs checks such as final-GDS
DRC and LVS.

### From synthesized netlist to final GDS

Synthesis produces the gate-level netlist that place-and-route consumes.
Place-and-route begins at `floorplan` and ends at `route`. The separate
`finish` stage analyzes the routed design and exports the final GDS.

```
synthesized netlist ──► [ floorplan → place → cts → route ] ──► finish
                                  place-and-route             STA, power, GDS
```

`bash ../../tools/run_synth.sh --design vercore` runs the full chain from RTL through GDS
(about 33 minutes in the recorded run).
`bash ../../tools/run_synth.sh --design vercore place cts route` requests only those targets;
ORFS builds any missing dependencies, including synthesis if the netlist
is absent.

| Stage | What it does | What to check |
| --- | --- | --- |
| `floorplan` | Set die/core dimensions, place pins, and build the power distribution network | `PSM-0040` power-grid connectivity |
| `place` | Place and legalize standard cells | Placement violations and pre-route slack |
| `cts` | Insert and balance the clock tree | Clock skew (v2: 17.60 ps setup skew) |
| `route` | Global and detailed routing | `DRT-0199` violations = 0, antenna = 0 |
| `finish` | final STA vs the SDC, power/IR analysis, GDS merge | `wns` vs the 676 ps target; GDS `No orphan cells` |

The driver reads the [VerCore profile](PROFILE.md) by
default. It supplies the RTL list, ORFS settings, and timing constraints.
Select another profile with `bash ../../tools/run_synth.sh --design counter`.
Archived VerCore logs, final reports,
and layout artifacts are under [`pnr/runs/`](pnr/runs/). The
[physical-design guide](pnr/README.md) explains the RTL-to-netlist
mapping, report checks, and [per-metal views](pnr/README.md#43-per-metal-layer-views).

## Toolchain references

| Tool or platform | Role in this reproduction | Reference |
| --- | --- | --- |
| OpenROAD and OpenROAD Flow Scripts (ORFS) | RTL-to-GDS flow orchestration, placement, clock-tree synthesis, routing, and power-grid analysis | T. Ajayi et al., [“Toward an Open-Source Digital Flow: First Learnings from the OpenROAD Project”](https://doi.org/10.1145/3316781.3326334), DAC 2019 ([ACM PDF](https://dl.acm.org/doi/epdf/10.1145/3316781.3326334)); [OpenROAD documentation](https://openroad.readthedocs.io/); [ORFS documentation](https://openroad-flow-scripts.readthedocs.io/) |
| ASAP7 | Predictive 7 nm PDK and standard-cell libraries used for synthesis and physical design | L. T. Clark et al., [“ASAP7: A 7-nm FinFET Predictive Process Design Kit”](https://doi.org/10.1016/j.mejo.2016.04.006), *Microelectronics Journal*, 2016; [ASAP7 repository](https://github.com/The-OpenROAD-Project/asap7) |
| Yosys and ABC | RTL synthesis, logic optimization, and technology mapping to ASAP7 cells | [Yosys documentation](https://yosyshq.readthedocs.io/); [Berkeley ABC](https://people.eecs.berkeley.edu/~alanmi/abc/) |
| OpenSTA | Static timing analysis of the routed core with extracted parasitics | [OpenSTA project](https://github.com/The-OpenROAD-Project/OpenSTA) |
| KLayout | Post-route GDS DRC with the ORFS ASAP7 rule deck in flat mode | [KLayout DRC documentation](https://www.klayout.de/doc/manual/drc_basic.html) |
| RISC-V GNU toolchain | Compiling, linking, and disassembling the bare-metal RV32 programs | [RISC-V GNU toolchain](https://github.com/riscv-collab/riscv-gnu-toolchain) |
| Icarus Verilog and Spike | RTL simulation and reference ISA execution for commit-log comparisons | [Icarus Verilog documentation](https://steveicarus.github.io/iverilog/); [Spike RISC-V ISA simulator](https://github.com/riscv-software-src/riscv-isa-sim) |
| EEMBC CoreMark | Processor benchmark and known-CRC validation | [CoreMark source and run rules](https://github.com/eembc/coremark) |
| GTKWave and Matplotlib | Waveform inspection and rendered layout and architecture figures | [GTKWave documentation](https://gtkwave.github.io/gtkwave/); [Matplotlib documentation](https://matplotlib.org/stable/) |

See the [book's Background section](../../MATRIX_BOOK.md#background-what-every-rung-assumes)
for the reproduction environment and [`../../tools/run_synth.sh`](../../tools/run_synth.sh)
for the pinned physical-design toolchain.
