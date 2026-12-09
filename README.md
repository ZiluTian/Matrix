# Modular RTL-to-GDS flow

This repository runs simulation and physical design for independent RTL
projects. Each project owns its RTL, testbench, constraints, and results;
the shared tools select a project by name.

| Design | Start here |
| --- | --- |
| [VerCore](designs/vercore/README.md) | Five-stage RV32I + Zmmul CPU and reproduction of the [Design Conductor paper](https://arxiv.org/abs/2603.08716v1). Start with the [C-to-pipeline worked example](designs/vercore/example/README.md), Spike and CoreMark tests, and [archived v1/v2 reports](designs/vercore/pnr/runs/README.md). |
| [Counter](designs/counter/README.md) | Eight-bit example with [simulation results](designs/counter/results/README.md) and an [archived ASAP7 run through GDS](designs/counter/pnr/runs/smoke/README.md). Start here to learn the profile format. |
| [RNG](designs/rng/README.md) | Seedable 32-bit xorshift pseudorandom generator with a [worked seed-to-output example](designs/rng/example/README.md). |
| [Warp4](designs/warp4/README.md) | Four-lane SIMT tile using VerCore's integer ALU and register-file RTL. See the [logical floorplan and beginner's guide](designs/warp4/BEGINNERS_GUIDE.md) and the [worked vector-add kernel](designs/warp4/example/README.md). |
| [Warp2x4](designs/warp2x4/README.md) | Two four-lane warps with divergent RISC-V branches, explicit reconvergence, and round-robin issue. |
| [BankedWarp](designs/bankedwarp/README.md) | Two four-lane warps with line coalescing, four shared-memory banks, and simultaneous load and store batches. |

For both GPU designs, the [GPGPU-Sim tutorial](tools/gpgpu_sim/TUTORIAL.md)
shows how to translate the test kernels to PTX and verify their lane outputs.

## A first pass through the designs

If you know basic programming and binary numbers, start with simulation.
Read one worked example, predict an output, and check it before looking
at synthesis or layout.

| Read in this order | Question to answer |
| --- | --- |
| [1. Counter: follow a clock edge](designs/counter/example/README.md) | Why does an eight-bit value become zero on the 256th enabled tick? |
| [2. VerCore: follow an instruction](designs/vercore/BEGINNERS_GUIDE.md) | How does a C load become a memory read and then a register write? |
| [3. Warp4: follow four lanes](designs/warp4/example/README.md) | How can one `add` produce four different results, and what changes when a lane is masked off? |
| [4. Warp2x4: follow a split and join](designs/warp2x4/example/README.md) | Why do lanes in the same warp take different paths, and which warp can run while the other waits? |
| [5. BankedWarp: follow four memory addresses](designs/bankedwarp/example/README.md) | Which addresses let four lanes access memory together, and which require separate batches? |
| [RNG: another small clocked design](designs/rng/example/README.md) | How do three XORs turn a seed of `1` into `0x00042021`, and why does reseeding replay the sequence? |

The counter is the smallest example of state changing on a clock edge.
VerCore introduces a CPU pipeline. Warp4 reuses VerCore's arithmetic
and register logic for four threads that execute the same instruction
together. Warp2x4 adds branch paths and a choice of which warp runs next.

## Run a design

From the repository root in WSL, with
[Icarus and ORFS configured](tools/README.md):

```bash
bash tools/run_sim.sh counter build/counter.vvp
bash tools/run_synth.sh --design counter
```

The first command prints `counter: PASS (reset, hold, increment, wrap)`.
The second runs synthesis, floorplanning, placement, clock-tree synthesis,
routing, and finishing. It writes a GDS and reports in the ORFS workspace
under the design's own name.

For the VerCore worked example and its archived inputs:

```bash
git lfs pull
bash designs/vercore/tools/run_test.sh hello
```

Expect `RESULT: PASS`, 29 cycles, and zero register-write mismatches.
VerCore's software tools are needed only for its CPU tests.

## Plug in your own RTL

Copy the [counter profile](designs/counter/) under `designs/<name>/`.
Point `rtl.f` at your sources, set the hardware top and technology in
`config.mk`, and supply your clock and I/O constraints. Add a testbench
and set `sim.f` and `sim.top` if you want to use the shared Icarus runner.
A GPU, accelerator, or other core uses the same two commands as the
counter, with its own name and correctness checks. See the
[full design profile guide](designs/README.md).

| Location | Contents |
| --- | --- |
| [`designs/`](designs/README.md) | Self-contained design profiles. [`default.profile`](designs/default.profile) selects the default physical-design project. |
| [`tools/`](tools/README.md) | Shared simulation, ORFS, ASAP7 DRC, and artifact-inspection tools. |
| `build/` | Ignored scratch space for shared tools; design-local builds also stay ignored. |

## Reference design: VerCore

VerCore is the [default physical-design profile](designs/default.profile).
Its integer ALU and register-file RTL are also reused in the Warp4 and
Warp2x4 execution lanes.

![Five-stage VerCore pipeline and testbench memory](designs/vercore/images/vercore_pipeline.png)

![VerCore module-level area diagram](designs/vercore/images/floorplan_modules.png)

See [how to read the figures](designs/vercore/images/README.md), the
[beginner’s guide](designs/vercore/BEGINNERS_GUIDE.md), and the
[timing-report walkthrough](designs/vercore/pnr/REPORTS.md).
