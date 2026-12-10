# Matrix Lab

[![RTL simulation checks](https://github.com/ZiluTian/Matrix/actions/workflows/ci.yml/badge.svg)](https://github.com/ZiluTian/Matrix/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE)

Start with a matrix multiply you can check by hand. Run it on a **4 × 4
tensor tile** in RTL simulation, count the clock cycles, then reuse the
same tile to run **Pico-LLM**, a tiny trained Transformer. Matrix uses that
same workflow to test designs ranging from a counter to GPU warps and a
RISC-V CPU: give the hardware an input, predict the result, and check
what it actually does.

[Setup](#setup) ·
[Try the matrix lab](#1-run-a-matrix-multiply) ·
[Run Pico-LLM](#2-run-pico-llm) ·
[Try other RTL designs](#3-try-other-rtl-designs)

![Logical view of the 4 × 4 tensor tile: A moves right, B moves down, and each cell accumulates one dot product](designs/tpu/images/tpu_array.svg)

## Setup

Clone Matrix from a Bash shell. The examples run without the Git LFS
layout archives, so you can skip those on the first clone:

```bash
GIT_LFS_SKIP_SMUDGE=1 git clone https://github.com/ZiluTian/Matrix.git
cd Matrix
```

### Use your Linux or WSL tools

The matrix lab and Pico-LLM need Python 3 and Icarus Verilog
(`sudo apt install python3 iverilog` on Ubuntu).

### Use Docker

The [Dockerfile](Dockerfile) builds an Ubuntu 24.04 environment with
Python and Icarus for the labs, plus ORFS, OpenROAD, Yosys, and the KLayout
Python module for physical design. It uses an x86-64 OpenROAD package, so
the commands target `linux/amd64`. On an ARM host, Docker needs x86-64
emulation to build and run it.

From the checkout in a Bash shell with Docker running:

```bash
docker build --platform linux/amd64 --build-arg FLOW_UID="$(id -u)" -t matrix-lab .
docker run --platform linux/amd64 --rm -it -v "$PWD:/work" matrix-lab
```

Build from your regular user account so `FLOW_UID` matches the user that
owns the checkout. The container opens a shell in `/work`: run the lab
commands below there. Files written to `build/` stay in your checkout;
ORFS results under `/opt/ORFS/flow/` stay inside the container, so copy
out any reports you want to keep before exiting.

In VS Code, **Dev Containers: Reopen in Container** uses the
[devcontainer configuration](.devcontainer/devcontainer.json) to open
the checkout with the same Dockerfile.

## 1. Run a matrix multiply

From the repository root or the Docker shell:

```bash
bash tools/run_sim.sh tpu build/tpu.vvp
python3 designs/tpu/example/run_matmul.py designs/tpu/example/edge_tiles.json \
  --vvp build/tpu.vvp --profile build/matmul.csv
```

The testbench prints `tpu: PASS`. The matrix runner then multiplies
a [5 × 3 input by a 3 × 5 input](designs/tpu/example/edge_tiles.json)
across four hardware launches and checks every output against a CPU
reference. The first output row is `[-24, -28, 14, -13, 378]`.
`build/matmul.csv` shows **9 busy cycles per launch**: three accepted
input beats and six cycles for the operands to finish moving through
the array.

In the [matrix profiling lab](designs/tpu/example/MATMUL_LAB.md), bring
your own signed 8-bit matrices or insert two idle cycles per tile.
Predict which numbers change: the matrix result stays the same, while
each launch takes 11 busy cycles.

## 2. Run Pico-LLM

Reuse the compiled `build/tpu.vvp` from the first experiment:

```bash
python3 designs/tpu/example/run_pico_llm.py --vvp build/tpu.vvp \
  --prompt 'At night, a little cat can'
```

```text
Pico-LLM: PASS (135 RTL tiles; INT32 products and final logits match CPU)
prompt: At night, a little cat can
generated: purr . <eos>
```

Python handles tokenization, quantization, and the rest of the model;
the simulated tensor tile computes the matrix products. The
[Pico-LLM walkthrough](designs/tpu/example/README.md) traces a dot
product from the model to the hardware and explains how the next token
is picked. The bundled checkpoint was trained on 72 synthetic
sentences, so the demo uses a small vocabulary of familiar words.

## 3. Try other RTL designs

The same runner selects a design by name. Try changing `counter` to
`warp4`, `warp2x4`, or `bankedwarp` in both arguments:

```bash
bash tools/run_sim.sh counter build/counter.vvp
```

| Design | What to test |
| --- | --- |
| [Counter](designs/counter/example/README.md) | Predict the clock edge when an 8-bit count wraps to zero. |
| [Warp4](designs/warp4/example/README.md) | Run a vector add and check which lanes write when one is masked off. |
| [Warp2x4](designs/warp2x4/example/README.md) | Stall one warp's instruction fetch and watch the other finish. |
| [BankedWarp](designs/bankedwarp/example/README.md) | Predict why four addresses require two memory batches. |
| [VerCore](designs/vercore/example/README.md) | Follow a small C program into a five-stage RISC-V pipeline. The full example uses GCC and Spike. |
| [RNG](designs/rng/example/README.md) | Replay a known pseudorandom sequence from a fixed seed. |

The [warp tile guide](designs/GPU_GUIDE.md) compares the three GPU
designs side by side. Use [the profile guide](designs/README.md#reuse-a-design-with-your-own-testbench)
to supply your own testbench, or run `bash tools/new_design.sh my_accel`
to start a profile for your own RTL.

## From RTL to layout

The [physical-design archive for the tensor tile](designs/tpu/pnr/README.md)
shows how the same RTL maps to placed standard cells and routed metal
on ASAP7. The measured floorplan labels the logic groups whose names
survived synthesis.

![Measured post-route placement of the tensor tile, with named cell groups and measured areas](designs/tpu/images/physical_floorplan.png)

Use `git lfs pull` if you skipped downloading the archived physical
artifacts. For your own run, see [toolchain setup](tools/README.md#install-or-check-the-toolchain).
The [verification status table](designs/STATUS.md) shows which checks
and physical results are available for each design.

## Further reading

- [The Matrix Book](MATRIX_BOOK.md) — chip design is not gated: how to bring
  your own chip idea to life and prove it with real workloads, from a
  thirteen-line counter to a language model; published at
  [zilutian.github.io/Matrix](https://zilutian.github.io/Matrix/).
- [Beginner's guide](BEGINNERS_GUIDE.md) — follow signals from RTL to layout.
- [Shared tools](tools/README.md) — simulation, profiling, visualization, and verification.
- [Book Background section](MATRIX_BOOK.md#background-what-every-rung-assumes) — every idea the book assumes, including the toolchain and the physical-design flow.
- [Open-source hardware review](docs/OPEN_SOURCE_HARDWARE_REVIEW.md) — the projects that informed the labs.

## License

Apache-2.0, see [LICENSE](LICENSE). The vendored CoreMark sources under
`designs/vercore/sw/coremark/` are the EEMBC benchmark, also Apache-2.0.
