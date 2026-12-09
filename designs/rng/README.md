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
observe the sequence repeat.

| Folder | What to find there |
| --- | --- |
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
