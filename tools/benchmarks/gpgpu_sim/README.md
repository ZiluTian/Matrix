# GPGPU-Sim functional reference

This adapter translates the actual ROM instruction words from the
[Warp4](../../../designs/warp4/README.md) and
[Warp2x4](../../../designs/warp2x4/README.md) Icarus testbenches. It feeds
the translated PTX to execution-driven [GPGPU-Sim](https://github.com/gpgpu-sim/gpgpu-sim_distribution)
through its CUDA runtime. The comparator checks the eight masked
vector-add observations and sixteen branch observations by lane.

New to GPGPU-Sim? Start with the [step-by-step tutorial](TUTORIAL.md).
It starts with an offline comparison, traces a divergent RISC-V branch
into PTX, and shows how to run the simulator live and read its log.

## Run the comparison

Build GPGPU-Sim and install a compatible CUDA toolkit using the upstream
instructions. In a Linux or WSL Bash shell, source the simulator's
`setup_environment` with the same build type used to build it. Then
run from this repository's root:

```bash
bash tools/benchmarks/gpgpu_sim/run.sh "$GPGPUSIM_ROOT/configs/tested-cfgs/SM7_QV100" compute_70
```

Use the directory containing your `gpgpusim.config` and the matching
PTX target if using another configuration. The runner checks that the
executable resolves `libcudart` to the simulator before launching.
It writes the two RTL logs, `translated.cuh`, and `reference.log` under
`build/gpgpu-sim/`. A successful run ends with
`Reference comparison: 24/24 lane outputs match`.

The [recorded comparison](reference-results.txt) passed all 24 checks
on GPGPU-Sim 4.2.0 (`c3eeb6d19016960ab66789efdd8a3200cc30222a`)
with CUDA 12.4.131 and the `SM7_QV100` configuration. The file
contains the lane-result rows extracted from the simulator log. It can
also serve as an offline baseline with fresh RTL logs:

```bash
python3 tools/benchmarks/gpgpu_sim/compare.py tools/benchmarks/gpgpu_sim/reference-results.txt \
  build/gpgpu-sim/{warp4,warp2x4}.log
```

### Generate the translated kernels without CUDA

```bash
mkdir -p build/gpgpu-sim
bash tools/run_sim.sh warp4 build/warp4.vvp +reference_rom > build/gpgpu-sim/warp4.log
bash tools/run_sim.sh warp2x4 build/warp2x4.vvp +reference_rom > build/gpgpu-sim/warp2x4.log
python3 tools/benchmarks/gpgpu_sim/translate.py build/gpgpu-sim/{warp4,warp2x4}.log \
  --output build/gpgpu-sim/translated.cuh
```

The testbenches emit `rom SCENARIO WARP PC WORD` records. The translator
checks the expected programs and their contiguous addresses and rejects
unsupported encodings or invalid direct targets. It emits CUDA kernels
with inline PTX. `BEQ`/`BNE` lower to a per-thread predicate and a PTX
branch; the two `join` instructions lower to jumps to a common target,
where GPGPU-Sim uses its own reconvergence model. Masked ALU and memory
effects use PTX predication.

## What the comparison covers

Each RTL warp maps to lanes 0–3 of a separate 32-thread CUDA warp. The
reference maps the scratchpad to a shared device allocation. The two
warps write to disjoint regions in the branch test. It checks
final data for valid programs: vector addition, mask preservation, both
branch directions, and the post-join stores. The RTL test separately
checks fetch stalls, issue fairness, fault isolation, and shared-memory
ordering. The PTX adapter models neither the RTL scheduler nor RTL fault
semantics; it is a functional reference for these ROMs rather than an
arbitrary RISC-V binary translator or a cycle-accurate comparison.
