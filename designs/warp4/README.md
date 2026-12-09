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

Start with the [beginner's guide](BEGINNERS_GUIDE.md) or follow the
[vector add from instruction words to lane outputs](example/README.md).
The [figure guide](images/README.md) explains how to read the diagram.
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
| [`rtl/`](rtl/README.md) | Warp decoder, shared PC, lane instances, and scratchpad tile. |
| [`tb/`](tb/README.md) | Self-checking vector-add kernel, masked-memory and fault tests, and independent Python result checker. |
| [`example/`](example/README.md) | Annotated kernel, scratchpad map, and lane-by-lane results. |
| [`results/`](results/README.md) | Recorded simulation output and Python cross-check. |
| [`pnr/`](pnr/README.md) | ASAP7 artifact recipes, timing checks, and instructions for inspecting the routed layout. |
| `rtl.f`, `sim.f`, `sim.top` | Sources and testbench entry point. `rtl.f` also includes VerCore's `rv32_alu` and `regfile` modules. |
| [`config.mk`](config.mk), [`constraint.sdc`](constraint.sdc) | ASAP7 physical-design profile for `gpu_warp_tile`; clock target 2,000 ps. |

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
[GPGPU-Sim adapter](../../tools/gpgpu_sim/README.md) translates the
same ROM words into PTX and compares those eight outputs.
The [tutorial](../../tools/gpgpu_sim/TUTORIAL.md) walks through the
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
