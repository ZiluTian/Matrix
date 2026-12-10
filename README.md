# RTL playground: run it, understand it, lay it out

[![RTL simulation checks](https://github.com/ZiluTian/design_conductor_reprod/actions/workflows/ci.yml/badge.svg)](https://github.com/ZiluTian/design_conductor_reprod/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE)

Plug your own RTL into a shared simulation-to-GDS flow, or follow a
guided path from an eight-bit counter to a five-stage RISC-V CPU, a
SIMT GPU tile, and a tensor tile running Pico-LLM.
Every design is a self-contained entry-point profile with a runnable
worked example, and every number in the documentation traces to a file,
a log, or a command you can rerun. You can also keep the DUT and supply
your own testbench with `run_sim.sh --sim-f`. Standalone RTL tests need
Icarus Verilog; the physical-design flow adds the open-source ORFS
toolchain.

![VerCore measured placement colored by pipeline logic group](designs/vercore/images/physical_floorplan.png)

*The reproduced [Design Conductor](https://arxiv.org/abs/2603.08716v1)
CPU placed on ASAP7. The floorplan uses real placed cell coordinates and
labels measured logic-group areas; the same flow takes any design profile in
[`designs/`](designs/README.md) through synthesis, placement, clock tree,
routing, and GDS export.*

| Design | Start here |
| --- | --- |
| [VerCore](designs/vercore/README.md) | Five-stage RV32I + Zmmul CPU and reproduction of the [Design Conductor paper](https://arxiv.org/abs/2603.08716v1). Start with the [C-to-pipeline worked example](designs/vercore/example/README.md), Spike and CoreMark tests, and [archived v1/v2 reports](designs/vercore/pnr/runs/README.md). |
| [Counter](designs/counter/README.md) | Eight-bit example with [simulation results](designs/counter/results/README.md) and an [archived ASAP7 run through GDS](designs/counter/pnr/runs/smoke/README.md). Start here to learn the profile format. |
| [RNG](designs/rng/README.md) | Seedable 32-bit xorshift pseudorandom generator with a [worked seed-to-output example](designs/rng/example/README.md). |
| [Warp4](designs/warp4/README.md) | Four-lane SIMT tile using VerCore's integer ALU and register-file RTL. See the [logical floorplan and beginner's guide](designs/warp4/BEGINNERS_GUIDE.md) and the [worked vector-add kernel](designs/warp4/example/README.md). |
| [Warp2x4](designs/warp2x4/README.md) | Two four-lane warps with divergent RISC-V branches, explicit reconvergence, and round-robin issue. |
| [BankedWarp](designs/bankedwarp/README.md) | Two four-lane warps with line coalescing, four shared-memory banks, and simultaneous load and store batches. |
| [TPU](designs/tpu/README.md) | Signed INT8 systolic matrix tile with a [Pico-LLM worked example](designs/tpu/example/README.md) running a trained toy Transformer. |

Compare the three GPU profiles in the [warp tile guide](designs/GPU_GUIDE.md).
The [GPGPU-Sim tutorial](tools/benchmarks/gpgpu_sim/TUTORIAL.md) shows the PTX reference
path used for Warp4 and Warp2x4. For the TPU, the
[matrix profiling lab](designs/tpu/example/MATMUL_LAB.md) accepts your own
matrix and measures its launches in RTL.

See the [open-source hardware review](docs/OPEN_SOURCE_HARDWARE_REVIEW.md)
for the projects that informed these labs and what to build next.

## A first pass through the designs

If you know basic programming and binary numbers, start with simulation.
The [beginner's guide](BEGINNERS_GUIDE.md) teaches the shared ideas —
RTL, simulation, CUDA-to-PTX compilation, and the physical-design flow —
using the smallest designs as examples. Read one worked example, predict
an output, and check it before looking at synthesis or layout. The
standalone RTL tests use Icarus Verilog; VerCore's C tests and the TPU's
Pico-LLM use the additional tools listed below.

| Read in this order | Question to answer | What you need |
| --- | --- | --- |
| [1. Counter: follow a clock edge](designs/counter/example/README.md) | Why does an eight-bit value become zero on the 256th enabled tick? | Icarus Verilog |
| [2. VerCore: follow an instruction](designs/vercore/VERCORE_REPRODUCTION.md) | How does a C load become a memory read and then a register write? | Icarus; RISC-V tools for the C tests |
| [3. Warp4: follow four lanes](designs/warp4/example/README.md) | How can one `add` produce four different results, and what changes when a lane is masked off? | Icarus Verilog |
| [4. Warp2x4: follow a split and join](designs/warp2x4/example/README.md) | Why do lanes in the same warp take different paths, and which warp can run while the other waits? | Icarus Verilog |
| [5. BankedWarp: follow four memory addresses](designs/bankedwarp/example/README.md) | Which addresses let four lanes access memory together, and which require separate batches? | Icarus Verilog |
| [RNG: another small clocked design](designs/rng/example/README.md) | How do three XORs turn a seed of `1` into `0x00042021`, and why does reseeding replay the sequence? | Icarus Verilog |
| [6. TPU: run Pico-LLM](designs/tpu/example/README.md) | How do the same matrix cells help predict `purr` or `bark` for sentence forms the model did not train on? | Icarus Verilog and Python 3 |

The counter is the smallest example of state changing on a clock edge.
VerCore introduces a CPU pipeline. Warp4 reuses VerCore's arithmetic
and register logic for four threads that execute the same instruction
together. Warp2x4 adds branch paths and a choice of which warp runs next.

## What you will learn here

| Concept | Where it is taught |
| --- | --- |
| Clock edges, reset, and registered state | [Counter example](designs/counter/example/README.md) and [beginner's guide §2](BEGINNERS_GUIDE.md#2-read-rtl-as-state-and-logic) |
| Five-stage pipeline, hazards, forwarding, flushes | [VerCore reproduction guide](designs/vercore/VERCORE_REPRODUCTION.md) |
| Multiplier arithmetic: Booth recoding, carry-save trees | [VerCore reproduction guide §2.3](designs/vercore/VERCORE_REPRODUCTION.md#23-the-multiplier) and [multiplier RTL](designs/vercore/rtl/riscv_zmmul_mul.v) |
| Bare metal, ELF images, linker scripts | [VerCore worked example §1–2](designs/vercore/example/README.md) |
| Simulation versus static timing: CPI, slack, Fmax | [VerCore results](designs/vercore/README.md#results-at-a-glance) and [report walkthrough](designs/vercore/pnr/REPORTS.md) |
| RTL to GDS: synthesis, floorplan, CTS, routing, DRC | [Beginner's guide §5](BEGINNERS_GUIDE.md#5-turn-rtl-into-a-layout), [VerCore P&R guide](designs/vercore/pnr/README.md), and the [counter smoke run](designs/counter/pnr/runs/smoke/README.md) |
| SIMT: warps, lanes, and active masks | [Warp4 beginner's guide](designs/warp4/BEGINNERS_GUIDE.md) |
| Branch divergence, reconvergence, warp arbitration | [Warp2x4 README](designs/warp2x4/README.md) and [worked example](designs/warp2x4/example/README.md) |
| Memory banks, conflicts, and coalescing | [BankedWarp README](designs/bankedwarp/README.md) and [worked example](designs/bankedwarp/example/README.md) |
| Cross-checking RTL against a GPU simulator in PTX | [GPGPU-Sim tutorial](tools/benchmarks/gpgpu_sim/TUTORIAL.md) and the CUDA-to-PTX sections of the [Warp4](designs/warp4/example/README.md#follow-the-kernel-from-cuda-to-ptx), [Warp2x4](designs/warp2x4/example/README.md#follow-the-kernel-from-cuda-to-ptx), and [BankedWarp](designs/bankedwarp/example/README.md#follow-the-kernel-from-cuda-to-ptx) examples |
| Reading waveforms and layout reports as evidence | [Waveform guides](designs/warp4/images/README.md#simt-in-a-simulation-waveform), [layer views](designs/vercore/pnr/images/layers/README.md) |

## Run a design

Simulation needs only Icarus Verilog (`sudo apt install iverilog` on
Ubuntu or WSL). From the repository root:

```bash
git lfs install && git lfs pull   # images and archived layouts are LFS
bash tools/run_sim.sh counter build/counter.vvp
```

The runner prints `counter: PASS (reset, hold, increment, wrap)`.
Continuous integration discovers every profile with a standalone
testbench, simulates it, runs a VerCore smoke program, and reruns the independent
Python and GPGPU-Sim comparisons on every push. See the
[verification status table](designs/STATUS.md) for what each profile has
actually been through.

Physical design needs the [ORFS toolchain](tools/README.md) and the
pinned environment in the [companion book](COMPANION_BOOK.md#2-setting-the-stage-environment-and-tools):

```bash
bash tools/run_synth.sh --design counter
```

A `Dockerfile` and [devcontainer](.devcontainer/devcontainer.json) carry the
same pinned, non-root environment if you would rather not install the tools
on the host:

```bash
docker build --build-arg FLOW_UID="$(id -u)" -t rtl-playground .
docker run --rm -it -v "$PWD:/work" rtl-playground
```

The [`Makefile`](Makefile) wraps the common commands: `make sim`,
`make synth`, `make floorplan`, `make check`, and `make sim-all`. Run
`make help` for the full list.

It runs synthesis, floorplanning, placement, clock-tree synthesis,
routing, and finishing. It writes a GDS and reports in the ORFS
workspace under the design's own name.

For the VerCore worked example and its archived inputs:

```bash
git lfs pull
bash designs/vercore/tools/run_test.sh hello
```

Expect `RESULT: PASS`, 29 cycles, and zero register-write mismatches.
VerCore's software tools are needed only for its CPU tests.

## Plug in your own RTL

Scaffold a new profile from the counter in one command:

```bash
bash tools/new_design.sh my_accel
```

It creates `designs/my_accel/` with placeholder RTL, a self-checking
testbench, and the profile files, then proves the placeholder with the
shared runner. Replace the hardware and testbench with your design, set
the top module and technology in `config.mk`, and supply your clock and
I/O constraints. A GPU, accelerator, or other core uses the same two
commands as the counter, with its own name and correctness checks. See
the [full design profile guide](designs/README.md).

To try a new testbench against an existing design without editing its
profile, override only the testbench side:

```bash
bash tools/run_sim.sh warp4 build/warp4-mine.vvp \
  --sim-f tests/warp4_add.f --top warp4_add_tb --seed 7 --timeout 60
```

`--rtl`, `--sim-f`, `--top`, `--define`, `--seed`, and `--timeout` are
documented in the [profile guide](designs/README.md#reuse-a-design-with-your-own-testbench).

| Location | Contents |
| --- | --- |
| [`designs/`](designs/README.md) | Self-contained entry-point profiles. [`default.profile`](designs/default.profile) selects the default physical-design project. |
| [`designs/STATUS.md`](designs/STATUS.md) | What each profile has actually been through: simulation, synthesis, place/route, DRC, STA, LVS. |
| [`tools/`](tools/README.md) | Shared simulation, ORFS, ASAP7 DRC, and artifact-inspection tools, plus the profile scaffold. |
| [`Makefile`](Makefile) | Thin convenience targets over the shared runners. |
| [`Dockerfile`](Dockerfile), [`.devcontainer/`](.devcontainer/devcontainer.json) | Pinned, non-root toolchain for hosts without WSL or a manual install. |
| [`.github/workflows/`](.github/workflows/ci.yml) | Continuous integration that discovers and simulates every standalone profile. |
| `build/` | Ignored scratch space for shared tools; design-local builds also stay ignored. |

## Reference design: VerCore

VerCore is the [default physical-design profile](designs/default.profile).
Its integer ALU and register-file RTL are also reused in the Warp4 and
Warp2x4 execution lanes.

![Five-stage VerCore pipeline and testbench memory](designs/vercore/images/vercore_pipeline.png)

![VerCore module-level area diagram](designs/vercore/images/floorplan_modules.png)

See [how to read the figures](designs/vercore/images/README.md), the
beginner's guide, and the [timing-report walkthrough](designs/vercore/pnr/REPORTS.md).

## License

Apache-2.0, see [LICENSE](LICENSE). The vendored CoreMark sources under
`designs/vercore/sw/coremark/` are the EEMBC benchmark, also Apache-2.0.
