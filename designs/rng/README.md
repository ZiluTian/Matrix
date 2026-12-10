# RNG: a seedable 32-bit pseudorandom generator

This design turns a **seed** (a starting number) into a reproducible
sequence of 32-bit words. It uses **xorshift32**: on each enabled rising
clock edge, three shifts and bitwise XORs compute the next word. Loading
the same seed gives the same sequence. This makes it useful for
repeatable simulation stimulus; it does not collect entropy or provide
cryptographic randomness.

![Logical datapath: a state register feeds three shift-and-XOR blocks and the next-state selector](images/rng_datapath.svg)

### Physical floorplan

![RNG placement with generator state, XOR cells, and remaining selection logic labeled by measured cell area](images/physical_floorplan.png)

The placement legend separates state flip-flops and XOR/XNOR cells
from the remaining logic. On the 40 × 40 µm die, the 32 state
flip-flops occupy **11.66 µm²**, XOR/XNOR cells **13.37 µm²**, the
remaining selection logic **18.57 µm²**, and clock-tree cells
**0.87 µm²**. The plotted groups total **44.48 µm²**; filler, tap,
and endcap cells are excluded. See the
[figure guide](images/README.md#physical-floorplan) for the run and
area method.

Start with the [worked sequence](example/README.md): follow seed `1`
through the logic to `0x00042021`, then reload a different seed and
observe the sequence repeat. The [microarchitecture
page](MICROARCH.md) documents the module structure, the
reset-over-seed-load priority, and the three shift-and-XOR stages
behind the figure.

## Results at a glance

| Metric | Recorded result |
| --- | --- |
| Simulation | `rng: PASS (reset, known sequence, hold, reseed, zero seed)` — 13 checks |
| Clock target | 2,000 ps (500 MHz) from [`constraint.sdc`](constraint.sdc) |
| Setup / hold violations | 0 / 0 (extracted STA on the routed layout) |
| Worst slack | WNS 0.00 ps, TNS 0.00 ps; worst setup path +1,612.30 ps |
| Minimum period / Fmax estimate | 387.70 ps / 2,579.33 MHz |
| Slew violations | 0 |
| Standard-cell area | 54.14 µm² on the 40 × 40 µm die |
| DRC | Router 0; 2,870 flat KLayout markers |
| Power / IR | 0.125 mW estimate; 0.05–0.06% static IR |

Read the rows as two different checks. The simulation line proves the
generator produces the right words at every edge the testbench checks.
The physical lines are static timing analysis (STA) and area estimates
on the routed layout: the 2,000 ps target is the design constraint, and
the 387.70 ps minimum period is the tool's estimate of how short the
clock could be on this particular layout, so the target is met with a
wide margin. Every number is from the archived
[initial run](pnr/runs/initial/README.md) and agrees with the
[status ledger](../STATUS.md); the [timing diagnosis](pnr/README.md#timing-diagnosis)
re-reads the finish report line by line.

| Folder or file | What to find there |
| --- | --- |
| [`MICROARCH.md`](MICROARCH.md) | Module hierarchy, control priority, xorshift datapath, and resources. |
| [`rtl/`](rtl/README.md) | Generator, input priority, and clock behavior. |
| [`tb/`](tb/README.md) | Self-checking simulation with known output words. |
| [`example/`](example/README.md) | Shift-by-shift calculation and clock-by-clock readback. |
| [`images/`](images/README.md) | State and feedback diagram and [physical floorplan](images/README.md#physical-floorplan). |
| [`results/`](results/README.md) | Recorded simulator output and the command to reproduce it. |
| [`pnr/`](pnr/README.md) | ASAP7 synthesis and layout commands and report locations. |

## Files the runners read

The shared launchers look immediately inside `designs/rng/` for
these profile entry files. The hardware and testbench live in `rtl/`
and `tb/`.

| File | What it contains and who uses it |
| --- | --- |
| [`rtl.f`](rtl.f) | The path to `rtl/xorshift32_rng.v`, relative to the repository root. Icarus and ORFS build the same hardware from this list. |
| [`sim.f`](sim.f) | The path to `tb/rng_tb.v`. Icarus adds it to get the stimulus and assertions. |
| [`sim.top`](sim.top) | `rng_tb`, the testbench module `run_sim.sh` passes to Icarus as its simulation entry point. |
| [`config.mk`](config.mk) | The file `run_synth.sh --design rng` passes to ORFS. It selects `xorshift32_rng` as the hardware top, ASAP7 as the technology, and `rng` as the output nickname, and supplies the RTL, timing constraints, and floorplan. |
| [`constraint.sdc`](constraint.sdc) | The physical timing constraints selected by `config.mk`: a 2,000 ps period on `clk` and 200 ps I/O delays. The simulator uses the testbench's own clock. |

## Run and verify

From the repository root in WSL with Icarus Verilog:

```bash
bash tools/run_sim.sh rng build/rng.vvp
```

Expect `rng: PASS (reset, known sequence, hold, reseed, zero seed)`.
With the [physical-design tools](../../tools/README.md) installed,
`bash tools/run_synth.sh --design rng` runs the same RTL through the
[layout flow](pnr/README.md).
