# Counter: an eight-bit register that counts

[`demo_counter.v`](rtl/demo_counter.v) stores a number from 0 to 255.
At each rising clock edge, `reset` sets it to zero. Otherwise, `enable`
decides whether to add one or keep the old value. The result wraps from
255 to 0 because the register has only eight bits.

Start with the [worked example](example/README.md) and the short
[testbench](tb/counter_tb.v). Think of a testbench as a program that
drives the hardware inputs, then checks the outputs. In the diagram,
the feedback arrow is the old value used to compute the next one.

See the [recorded simulation](results/README.md) and the
[physical-design archive](pnr/runs/smoke/README.md) for the final
placement image, timing reports, netlists, and GDS.

![Counter logical datapath](images/counter_datapath.svg)

| Folder | Contents |
| --- | --- |
| [`spec/`](spec/README.md) | Port behavior, reset priority, and timing targets. |
| [`rtl/`](rtl/README.md), [`tb/`](tb/README.md) | Synthesizable counter and self-checking testbench. |
| [`example/`](example/README.md) | Worked trace from reset through wraparound. |
| [`images/`](images/README.md) | Logical datapath figure and how to read the placement view. |
| [`results/`](results/README.md), [`pnr/`](pnr/README.md) | Simulation and physical-design archives. |

VerCore's `sw/` holds CPU workloads and runtime code, and its local
`tools/` holds Spike, CoreMark, and CPU-specific utilities. The counter
is driven entirely by its testbench and uses the repository's
[shared tools](../../tools/README.md).

## Run and verify

From the repository root in WSL, run this with Icarus Verilog:

```bash
bash tools/run_sim.sh counter build/counter.vvp
```

Expect `counter: PASS (reset, hold, increment, wrap)`. Only the layout
step needs the [ORFS toolchain](../vercore/COMPANION_BOOK.md#2-setting-the-stage-environment-and-tools):

```bash
bash tools/run_synth.sh --design counter
```

The physical flow's target module is `demo_counter`, but its output
nickname is `counter`. Under `/root/ORFS-may/flow/`, look for
`results/asap7/counter/base/6_final.gds` and
`reports/asap7/counter/base/6_finish.rpt`. The recorded smoke run reached
`finish` and reported zero setup and hold violations at the 1,000 ps
target. See [how to read that verdict](../vercore/pnr/REPORTS.md).

To reuse the ASAP7 layout tools on this design:

```bash
results=/root/ORFS-may/flow/results/asap7/counter/base
python3 tools/def_layer_images.py "$results/6_final.def" build/counter-layers --title Counter
bash tools/run_gds_drc.sh "$results/6_final.gds" build/counter-drc
```

The first command draws the layers into `build/counter-layers/`. The
second stores a KLayout report and count in `build/counter-drc/`. The
smoke run had zero OpenROAD router violations, and the separate flat
KLayout check flagged 553 markers. That final-GDS result is not sign-off.

Use this folder as a starting point for [adding a different design](../README.md#add-an-accelerator-gpu-block-or-another-core).
