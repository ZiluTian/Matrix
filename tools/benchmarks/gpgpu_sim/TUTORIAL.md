# GPGPU-Sim tutorial: check a RISC-V warp against PTX

Use this tutorial to take a verified RISC-V instruction word from an RTL
testbench, see what it becomes in PTX, and compare the resulting GPU
outputs. You can do the first half with Icarus and Python alone.

## 1. What GPGPU-Sim is checking

GPGPU-Sim is a software model of a CUDA GPU. In its **execution-driven
PTX** mode, it runs the instructions in a CUDA kernel and models such
details as warps, instruction issue, and the memory hierarchy. PTX is
NVIDIA's virtual instruction set. The RTL in this repository implements
a subset of RV32 plus local SIMT instructions, so the same instruction
word cannot go directly into both simulators.

We use the **RISC-V ROM as the common input** and compare the final
results, not the cycle counts:

```text
                     ┌─ Icarus runs RISC-V/SIMT RTL ─────────── RTL log ─┐
testbench ROM words ─┤                                                  ├─ compare lane outputs
                     └─ translate to PTX → GPGPU-Sim runs it ─ PTX log ─┘
```

- **Warp4** uses one four-lane warp to add vectors and suppress writes
  from masked lanes.
- **Warp2x4** uses two four-lane warps. Some lanes take a branch while
  others fall through, then all active lanes store after reconvergence.
- In the CUDA reference, RTL lanes 0–3 occupy threads 0–3 of a CUDA
  warp. For the second RTL warp, they occupy threads 32–35 of the block.
  The other CUDA threads exit before executing the translated ROM.

The comparison tests whether both systems produce the same stored words
on the supplied programs. Icarus separately checks RTL-specific behavior:
when warp 0 waits for an instruction, warp 1 can still issue and finish;
a bad `join` faults only its own warp. GPGPU-Sim models a different GPU
with different scheduling and memory timing, so its timing stats do
not validate the RTL cycle counts, stalls, or throughput.

## 2. First run: use the recorded reference without CUDA

From a Bash shell in the repository root, with `iverilog`, `vvp`, and
Python 3 on `PATH`:

```bash
out=build/gpgpu-sim
mkdir -p "$out"
bash tools/run_sim.sh warp4 "$out/warp4.vvp" +reference_rom > "$out/warp4.log"
bash tools/run_sim.sh warp2x4 "$out/warp2x4.vvp" +reference_rom > "$out/warp2x4.log"
grep -E 'PASS|bypass grants' "$out"/{warp4,warp2x4}.log
python3 tools/benchmarks/gpgpu_sim/compare.py tools/benchmarks/gpgpu_sim/reference-results.txt \
  "$out"/{warp4,warp2x4}.log
```

Look for both RTL `PASS` lines and
`Reference comparison: 24/24 lane outputs match`. This uses the checked-in
GPGPU-Sim results as the baseline. It runs fresh RTL simulations only.

`+reference_rom` adds `rom SCENARIO WARP PC WORD` records to the normal
testbench log. For example, the first warp's `BEQ` case includes:

```text
rom beq 0 00000008 00008663
```

That is the RV32 word `0x00008663` at byte PC `0x08`:
`beq x1,x0,+12`. The comparison script reads the `vector` and `branch`
output rows. The translator reads the `rom` rows.

## 3. Follow a branch from RISC-V to PTX

Generate the CUDA header from those exact ROM dumps:

```bash
python3 tools/benchmarks/gpgpu_sim/translate.py "$out"/{warp4,warp2x4}.log \
  --output "$out/translated.cuh"
```

[`translate.py`](translate.py) maps RV32 registers to per-thread PTX
registers and each ROM PC to a PTX label. It emits inline PTX in CUDA
kernels, so an actual conditional branch reaches the simulator.
Here is the relevant path through the `beq` case for warp 0:

| RISC-V PC | RTL action | PTX equivalent |
| --- | --- | --- |
| `0x00`–`0x04` | Read `lane_id`, shift left by two. Now `x1` is 0, 4, 8, or 12. | Use the CUDA lane index and shift it to obtain the word's byte offset. |
| `0x08` | Compare `x1` with `x0`. Lane 0 takes the branch to `0x14`; lanes 1–3 fall through to `0x0c`. | Set a predicate from the register comparison and branch to `beq_0_pc_14` only where true. |
| `0x14`–`0x18` | The taken path sets `x4=10`; `join +4` names `0x1c` as the common continuation. | Assign 10 and branch to `beq_0_pc_1c`. |
| `0x0c`–`0x10` | The deferred path sets `x4=20`; `join +12` names the same continuation. | Assign 20 and branch to the same label. |
| `0x1c`–`0x20` | All four lanes store their own `x4` and then halt. | Each lane stores its own result, then the kernel ends. |

The RTL saves the deferred PC and lane mask explicitly. The translator
turns both `join` instructions into jumps to the same target, letting
GPGPU-Sim handle divergence and reconvergence using the PTX control
flow. Matching output words does not require both systems to execute
the branch arms in the same order.

After installing CUDA, you can inspect the PTX that `nvcc` emits. Compile
[`reference.cu`](reference.cu), which includes the generated header:

```bash
nvcc -arch=compute_70 -ptx -I "$out" tools/benchmarks/gpgpu_sim/reference.cu \
  -o "$out/reference.ptx"
grep -E 'setp.eq.u32 beq_0_cond|bra beq_0_pc_(14|1c);' "$out/reference.ptx"
```

Look for a predicated `bra beq_0_pc_14;` and both arms branching to
`beq_0_pc_1c`. The shared scratchpad is represented by a device
allocation; the program still computes the original byte offsets.

## 4. Run GPGPU-Sim live

The recorded run used Linux under WSL, GPGPU-Sim 4.2.0
(`c3eeb6d19016960ab66789efdd8a3200cc30222a`), CUDA 12.4.131, and the
`SM7_QV100` configuration. An NVIDIA GPU is not required for this
execution-driven run; the CUDA toolkit supplies the compiler, headers,
and utilities. Follow the [upstream installation guide](https://github.com/gpgpu-sim/gpgpu-sim_distribution#installing-building-and-running-gpgpu-sim)
for your system. On Ubuntu, the simulator build uses tools including
Make, a C/C++ compiler, `bison`, `flex`, and `makedepend` (from
`xutils-dev`), plus development libraries such as zlib and OpenGL.
If you assembled CUDA from redistributable components, include the
profiler API headers as well as `nvcc`, `cuobjdump`, and the CUDA runtime.

For the pinned simulator revision, run the following in Bash. Set
`CUDA_INSTALL_PATH` to the directory that contains your CUDA toolkit:

```bash
export CUDA_INSTALL_PATH=/usr/local/cuda
sim_root="$HOME/gpgpu-sim-reference"
git clone https://github.com/gpgpu-sim/gpgpu-sim_distribution "$sim_root"
git -C "$sim_root" checkout c3eeb6d19016960ab66789efdd8a3200cc30222a
git -C "$sim_root" submodule update --init --recursive
source "$sim_root/setup_environment" release
make -C "$sim_root" -j4
```

In the same shell, from this repository's root:

```bash
bash tools/benchmarks/gpgpu_sim/run.sh "$GPGPUSIM_ROOT/configs/tested-cfgs/SM7_QV100" compute_70
```

The runner reruns Icarus, translates the ROMs, embeds PTX in a CUDA
executable, and checks that the executable loads **GPGPU-Sim's**
`libcudart.so`. It runs the executable with the simulator configuration
and prints `Reference comparison: 24/24 lane outputs match` on success.

## 5. Read the results and diagnose failures

| File under `build/gpgpu-sim/` | What to look for |
| --- | --- |
| `warp4.log`, `warp2x4.log` | RTL assertions, ROM words, `vector`/`branch` rows, and the Warp2x4 fetch-stall result. |
| `translated.cuh` | Per-PC PTX labels and the instruction lowering. This is generated from the ROMs. |
| `reference.log` | Simulator startup, kernel statistics, and reference `vector`/`branch` rows. |

For example, `vector mask=b lane=2 … out=deadbeef` means the inactive lane
left the initialized output word intact. The `beq` case produces
`[10, 20, 20, 20]` in both warps. The uniform branch gives
`[10, 10, 10, 10]`, and `bne` reverses the lane decisions to produce
`[20, 10, 10, 10]`. The comparator requires every expected row exactly
once and reports the case and lane if a value differs.

| Symptom | What to check |
| --- | --- |
| `nvcc` or `GPGPUSIM_ROOT` is missing | Set `CUDA_INSTALL_PATH` and source the simulator's `setup_environment` in the shell that runs the comparison. |
| Build stops at `cudaProfiler.h` or `-lGL` | Check the CUDA profiler API headers or the OpenGL development library, respectively. |
| `libcudart` resolves outside GPGPU-Sim | Run `ldd build/gpgpu-sim/reference` and check the library path. Use the environment for the same build type used by `make`. |
| Translator reports an unsupported word or missing PC | Inspect the `rom` row and instruction encoding in the RTL log. Check that both logs were generated with `+reference_rom`. |
| Simulator aborts before the comparison | Read the first assertion or CUDA error in `reference.log`; the runner does not compare an incomplete run. |

To change a kernel, start with its ROM in the
[Warp4 testbench](../../../designs/warp4/tb/warp4_tb.v) or
[Warp2x4 testbench](../../../designs/warp2x4/tb/dual_warp_tb.v). Update its
RTL assertions, regenerate the dump, and rerun both simulators. If you
add a new instruction, extend the translator to represent its visible
effect. A new output case also needs an expectation in
[`compare.py`](compare.py).
