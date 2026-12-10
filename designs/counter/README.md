# Counter: an eight-bit register that counts

[`demo_counter.v`](rtl/demo_counter.v) stores a number from 0 to 255.
At each rising clock edge, `reset` sets it to zero. Otherwise, `enable`
decides whether to add one or keep the old value. The result wraps from
255 to 0 because the register has only eight bits.

Start with the [worked example](example/README.md) and the short
[testbench](tb/counter_tb.v). The
[microarchitecture page](MICROARCH.md) collects the structure,
resources, and timing facts in one place. Think of a testbench as a
program that drives the hardware inputs, then checks the outputs. In
the diagram, the feedback arrow is the old value used to compute the
next one.

See the [recorded simulation](results/README.md) and the
[physical-design archive](pnr/runs/smoke/README.md) for the final
placement image, timing reports, netlists, and GDS.

## Results at a glance

| Check | Archived smoke run | Source |
| --- | --- | --- |
| Simulation | `counter: PASS (reset, hold, increment, wrap)`, 258 self-checks from reset through wrap | [testbench](tb/counter_tb.v); re-run from the repository root |
| Timing target | 1,000 ps `clk` period, 100 ps I/O delays (a deliberate smoke target) | [`constraint.sdc`](constraint.sdc) |
| Setup / hold violations | 0 / 0 at the 1,000 ps target | [`6_finish.rpt`](pnr/runs/smoke/6_finish.rpt) |
| Worst slack | +798.59 ps (worst path: the `count[4]` flop to the `count[4]` output port) | [`6_finish.rpt`](pnr/runs/smoke/6_finish.rpt) |
| Minimum period / Fmax estimate | 201.41 ps → 4,964.95 MHz ([STATUS.md](../STATUS.md) rounds to 4,965 MHz) | [`6_finish.rpt`](pnr/runs/smoke/6_finish.rpt) |
| DRC | Router 0 violations; 553 flat KLayout markers on the GDS (teaching deck; not sign-off) | [`5_route_drc.rpt`](pnr/runs/smoke/5_route_drc.rpt), [`6_drc_count.rpt`](pnr/runs/smoke/6_drc_count.rpt) |
| Cell area | 6.62 µm² synthesized (46 cells; 8 state flops) | [`synth_stat.txt`](pnr/runs/smoke/synth_stat.txt) |
| Power | 0.027 mW vectorless estimate; IR drop not archived for this run | [`6_finish.rpt`](pnr/runs/smoke/6_finish.rpt), [STATUS.md](../STATUS.md) |

Read the rows as three different checks: simulation proves *what the
counter does* on chosen edges; static timing analysis (STA) estimates
*how short the clock period can be* in the routed layout; DRC checks
*geometry*, not timing. Power is an order-of-magnitude estimate. LVS was
not run for this profile. The [timing diagnosis](pnr/README.md#timing-diagnosis)
re-reads every timing number from the archived report.

![Counter logical datapath](images/counter_datapath.svg)

### Physical floorplan

![Counter placement with state, increment/control, and clock cells colored and measured in square micrometers](images/physical_floorplan.png)

The colored boxes are actual cells on the 20 × 20 µm ASAP7 die.
The eight state flip-flops occupy **2.92 µm²**, the increment and
control group **4.29 µm²**, and clock-tree cells **0.31 µm²**.
See [how the areas were measured](images/README.md#physical-floorplan).
The plotter reads [`placement_groups.json`](placement_groups.json) to
separate the state flip-flops from the increment and control logic.

| Folder | Contents |
| --- | --- |
| [`spec/`](spec/README.md) | Port behavior, reset priority, and timing targets. |
| [`rtl/`](rtl/README.md), [`tb/`](tb/README.md) | Synthesizable counter and self-checking testbench. |
| [`example/`](example/README.md) | Worked trace from reset through wraparound. |
| [`images/`](images/README.md) | Logical datapath and [physical floorplan](images/README.md#physical-floorplan). |
| [`results/`](results/README.md), [`pnr/`](pnr/README.md) | Simulation and physical-design archives. |

VerCore's `sw/` holds CPU workloads and runtime code, and its local
`tools/` holds Spike, CoreMark, and CPU-specific utilities. The counter
is driven entirely by its testbench and uses the repository's
[shared tools](../../tools/README.md).

## Files the runners read

These files describe the **counter profile**: the inputs the shared
tools need to build and test this design. The launchers look directly
in `designs/counter/` for the profile entry files; the lists point to
the actual code in `rtl/` and `tb/`. Each row was checked against the
file itself and against the runner that consumes it.

| File | What it contains and who uses it |
| --- | --- |
| [`rtl.f`](rtl.f) | A file list containing `designs/counter/rtl/demo_counter.v`. Icarus and synthesis both use it so they build the same hardware. Paths are relative to the repository root. |
| [`sim.f`](sim.f) | A file list containing `designs/counter/tb/counter_tb.v`. Icarus adds it to the hardware list so the simulation has a clock, stimulus, and assertions. Synthesis does not use it. |
| [`sim.top`](sim.top) | The single module name `counter_tb`. `run_sim.sh` reads it and compiles with `iverilog -g2012 -s counter_tb`, so the simulation starts at the testbench that instantiates `demo_counter`. |
| [`config.mk`](config.mk) | `run_synth.sh --design counter` passes this Make configuration to OpenROAD Flow Scripts (ORFS) as `DESIGN_CONFIG`. It selects `demo_counter` as the hardware top, ASAP7 as the technology, and `counter` as the output directory nickname. It also supplies `rtl.f`, the timing file, and the die/core dimensions and place density. |
| [`constraint.sdc`](constraint.sdc) | The timing file selected by `config.mk`. The physical flow uses it to analyze the 1,000 ps `clk` period and the 100 ps input and output delays. The testbench generates its own clock independently. |
| [`placement_groups.json`](placement_groups.json) | The two group rules (`Counter state` = DFF masters, `Increment, enable, and reset` = everything else) that the shared placement plotter reads to color the measured floorplan and write [`images/placement_areas.csv`](images/placement_areas.csv). The plotter adds a third group itself for clock-tree instances named `clkbuf*` / `clkinv*`. |

## Run and verify

From the repository root in WSL, run this with Icarus Verilog:

```bash
bash tools/run_sim.sh counter build/counter.vvp
```

Expect `counter: PASS (reset, hold, increment, wrap)`. Only the layout
step needs the [ORFS toolchain](../../MATRIX_BOOK.md#environment-and-tools):

```bash
bash tools/run_synth.sh --design counter
```

The physical flow's target module is `demo_counter`, but its output
nickname is `counter`. Under `/root/ORFS-may/flow/`, look for
`results/asap7/counter/base/6_final.gds` and
`reports/asap7/counter/base/6_finish.rpt`. The recorded smoke run reached
`finish` and reported zero setup and hold violations at the 1,000 ps
target. The [timing diagnosis](pnr/README.md#timing-diagnosis) re-reads
that verdict from the archived report; the
[VerCore report guide](../vercore/pnr/REPORTS.md) explains how to read
the same reports on a design that misses its target.

To reuse the ASAP7 layout tools on this design:

```bash
results=/root/ORFS-may/flow/results/asap7/counter/base
python3 tools/visualization/def_layer_images.py "$results/6_final.def" build/counter-layers --title Counter
bash tools/verification/run_gds_drc.sh "$results/6_final.gds" build/counter-drc
```

The first command draws the layers into `build/counter-layers/`. The
second stores a KLayout report and count in `build/counter-drc/`. The
smoke run had zero OpenROAD router violations, and the separate flat
KLayout check flagged 553 markers. That final-GDS result is not sign-off.

Use this folder as a starting point for [adding a different design](../README.md#add-an-accelerator-gpu-block-or-another-core).
