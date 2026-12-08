# Warp4: one four-lane SIMT warp

Warp4 adapts VerCore's integer execution RTL into a **GPU datapath**.
One PC fetches one instruction, one decoder controls four lanes, and
each lane has its own register file and ALU. The active mask decides
which lanes may write registers or access memory. [`gpu_warp_tile`](rtl/gpu_warp_tile.v)
combines the warp with a 128-byte scratchpad that all lanes share.

![Warp4 logical floorplan: shared instruction control, four ALU/register-file lanes, and one scratchpad](images/warp4_tile.svg)

Start with the [beginner's guide](BEGINNERS_GUIDE.md) or follow the
[vector add from instruction words to lane outputs](example/README.md).
The [figure guide](images/README.md) explains how to read the diagram.

The design supports straight-line integer kernels: register and immediate
arithmetic/logic, `LUI`, aligned `LW`/`SW`, and three local custom
instructions for lane ID, mask, and halt. This first tile has one
resident warp; it has no divergent branches, reconvergence, multiply,
or multi-warp scheduling. Its custom instructions are not Vortex
binary encodings.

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
