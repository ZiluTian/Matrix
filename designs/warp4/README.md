# Warp4: one four-lane SIMT warp

Warp4 runs four threads through one instruction stream. This is
**SIMT** (single instruction, multiple threads). A **warp** is the
group of threads; a **lane** is one thread's slot. The warp shares a
program counter and decoder, but each lane has its own registers and
arithmetic logic. One `add` can therefore produce four different sums.

The **active mask** has one bit per lane and controls which lanes can
write registers or access memory. For example, `0b1011` enables lanes
0, 1, and 3; bit 0 is at the right. The
[`gpu_warp_tile`](rtl/gpu_warp_tile.v) also contains 128 bytes of local
memory, called a **scratchpad**, shared by all four lanes.

![Warp4 logical floorplan: shared instruction control, four ALU/register-file lanes, and one scratchpad](images/warp4_tile.svg)

### Physical floorplan

![Warp4 placement colored by named lanes, warp control, and scratchpad, with measured cell areas](images/physical_floorplan.png)

The lane and scratchpad colors follow the retained logic names across
the placed cells. On the 112.16 × 112.16 µm die, each lane occupies
**419.44 µm²**, warp control **30.87 µm²**, the scratchpad
**373.25 µm²**, and clock-tree cells **129.91 µm²**. Cells without a
reliable lane or scratchpad name make up the **2,866.65 µm²** gray
group. The plotted groups total **5,078.42 µm²** and exclude filler,
tap, and endcap cells. See [how the areas were measured](images/README.md#physical-floorplan).
The plotter reads [`placement_groups.json`](placement_groups.json) to
identify the four lanes, warp control, and scratchpad.

## Results at a glance

| Metric | Result | Where it comes from |
| --- | --- | --- |
| RTL simulation | `warp4: PASS (vector add, mask, shared scratchpad, faults)`; independent Python oracle: 8/8 lane outputs match | [results/simulation.log.txt](results/simulation.log.txt), rerun with [`run_sim.sh`](../../tools/README.md) |
| Timing target | 2,000 ps `core_clock` period with 200 ps input/output delays ([constraint.sdc](constraint.sdc)) | met: 0 setup and 0 hold violations, WNS and TNS both 0.00 ps |
| Worst setup slack | **+195.27 ps** (`u_warp.instr_q[21]` → `host_rdata_o[19]`; arrival 1,604.73 ps vs required 1,800.00 ps) | [6_finish.rpt](pnr/runs/initial/6_finish.rpt) |
| Estimated Fmax | **554.10 MHz** (minimum period 1,804.73 ps) | `core_clock period_min` in 6_finish.rpt |
| Detailed routing | 0 router violations after convergence; 267,532 µm of wire, 467,059 vias | [warp4_flow.log](pnr/runs/initial/warp4_flow.log) |
| Max slew | **90 violations**; worst pin 376.95 ps against the 320.00 ps limit | 6_finish.rpt; [diagnosis and fix levers](pnr/README.md#the-90-max-slew-violations) |
| Cell area | **4,882.40 µm²** synthesized; **5,123.44 µm²** of standard cells after CTS and routing | [synth_stat.txt](pnr/runs/initial/synth_stat.txt); `finish__design__instance__area__stdcell` in [6_report.json](pnr/runs/initial/6_report.json) |
| Die and utilization | 112.162 × 112.162 µm die (12,580.3 µm²); 47.3% utilization | 6_report.json |
| Power (vectorless estimate) | **35.3 mW** (77.8% combinational, 11.3% sequential, 10.8% clock) | power section of 6_finish.rpt |
| Static IR drop | worst VDD drop 10.15 mV, 1.3% of the 0.77 V supply (worst node 0.7598 V) | `finish__design_powergrid__drop__worst__net:VDD` in 6_report.json |

Read the rows as three different checks. Simulation proves the **values**
the tile computes; static timing analysis (STA) estimates **how fast** the
routed layout can run; slew and IR are **electrical** checks on individual
nets and pins. Meeting setup and hold does not make the electrical checks
pass: the 90 max-slew violations are real measured pins, documented with
their composition, flow history, and diagnosis starting points in the
[physical-design guide](pnr/README.md#the-90-max-slew-violations). The
Fmax and power figures are timing-model and vectorless estimates under the
archived conditions, not silicon measurements.

Start with the [beginner's guide](BEGINNERS_GUIDE.md) or follow the
[vector add from instruction words to lane outputs](example/README.md).
The [microarchitecture page](MICROARCH.md) documents the FSM, lane
datapath, and protocols behind the figure. The [figure guide](images/README.md) explains the diagram and shows
the [physical floorplan](images/README.md#physical-floorplan).
The [SIMT waveform](images/README.md#simt-in-a-simulation-waveform)
shows the four lane registers at the same ADD writeback edge.

Read the figure from top to bottom: fetch and decode are shared, the
four lanes compute in parallel, and the scratchpad serves one lane slot
at a time. Warp4 runs straight-line integer kernels (small GPU programs).
See the [instruction list](rtl/README.md#supported-instruction-encodings)
for the supported encodings. [Warp2x4](../warp2x4/README.md) adds
branches and a second warp.

| Folder or file | Role |
| --- | --- |
| [`MICROARCH.md`](MICROARCH.md) | Module hierarchy, control FSM, lane datapath, memory/host protocols, and resources. |
| [`rtl/`](rtl/README.md) | Warp decoder, shared PC, lane instances, and scratchpad tile. |
| [`tb/`](tb/README.md) | Self-checking vector-add kernel, masked-memory and fault tests, and independent Python result checker. |
| [`example/`](example/README.md) | Annotated kernel, scratchpad map, lane-by-lane results, and the same kernel read as generated CUDA/PTX. |
| [`results/`](results/README.md) | Recorded simulation output and Python cross-check. |
| [`pnr/`](pnr/README.md) | ASAP7 artifact recipes, timing checks, and instructions for inspecting the routed layout. |
| [`BEGINNERS_GUIDE.md`](BEGINNERS_GUIDE.md) | First tour of SIMT, the lane mask, and what happens at each clock edge. |

## Files the runners read

The shared runners look directly in `designs/warp4/` for the profile
entry files. Those files select the code in `rtl/`, `tb/`, and the
reused parts of VerCore.

| File | What it contains and who uses it |
| --- | --- |
| [`rtl.f`](rtl.f) | The stand-alone warp tile, shared warp core and decoder, and VerCore's `rv32_alu` and `regfile`. Both Icarus and ORFS compile these hardware sources. |
| [`sim.f`](sim.f) | Header search paths for Warp4 and VerCore, plus `tb/warp4_tb.v`. The simulation runner adds it so Icarus can find the instruction definitions and the testbench. |
| [`sim.top`](sim.top) | `warp4_tb`, the testbench module Icarus starts from. That module drives and checks the tile. |
| [`config.mk`](config.mk) | `run_synth.sh --design warp4` gives this file to ORFS. It selects the hardware top `gpu_warp_tile`, ASAP7, the `warp4` output nickname, the RTL and include paths, and the floorplan and timing settings. |
| [`constraint.sdc`](constraint.sdc) | Timing constraints selected in `config.mk`: a 2,000 ps clock period and 200 ps input/output delays. ORFS uses these for physical design and timing analysis. |

## Run and verify in simulation

From the repository root in WSL:

```bash
mkdir -p build
bash tools/run_sim.sh warp4 build/warp4.vvp > build/warp4.run.log
grep 'warp4: PASS' build/warp4.run.log
python3 designs/warp4/tb/check_vectors.py build/warp4.run.log
```

Expect `warp4: PASS (vector add, mask, shared scratchpad, faults)` and
`Python reference: 8/8 lane outputs match`. For the fully active warp,
lanes 0–3 produce `0000000e`, `00000001`, `0000002a`, and `80000000`.
With mask `0xb`, lane 2 leaves its output word at `deadbeef`.
For a second functional reference, the
[GPGPU-Sim adapter](../../tools/benchmarks/gpgpu_sim/README.md) translates the
same ROM words into PTX and compares those eight outputs.
The [tutorial](../../tools/benchmarks/gpgpu_sim/TUTORIAL.md) walks through the
offline comparison and a live simulator run.

## Put the warp on the floorplan

```bash
bash tools/run_synth.sh --design warp4 synth
bash tools/run_synth.sh --design warp4
```

ORFS synthesizes **the whole tile**, including `u_warp` and its four
`lanes[...]` instances, from RTL. The warp is a soft core, not an imported
GDS or a hardened macro. The standard-cell placer decides the locations;
the RTL hierarchy does not reserve separate lane regions.

See the [physical-design walkthrough](pnr/README.md) for the exact output
paths, what to read in the reports, and how to render the layout.
The [initial ASAP7 run](pnr/runs/initial/README.md) is archived through
final GDS.
