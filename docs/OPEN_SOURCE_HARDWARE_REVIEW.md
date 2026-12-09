# What five open hardware projects teach this RTL playground

**Reviewed 9 December 2026.** This is a source and documentation review of
public GitHub projects, with local experiments on this repository. The
external projects were not built or benchmarked. The comparison is about
how a learner can understand, run, and extend a design.

The biggest improvement here was to make a workload the entry point.
A reader can now bring a matrix, see exactly what the host sends, run
the same workload against a CPU reference and the RTL, then change the
feed schedule and quantify the effect. The GPU examples now have a
single map from architectural feature to RTL and observable evidence.

## What the projects do well

| Project | What stood out | What transfers here |
| --- | --- | --- |
| [Vortex GPGPU](https://github.com/vortexgpgpu/vortex) | **One workload across execution backends.** Its `blackbox.sh` runs applications like vector add or SGEMM on SimX or RTL and supports FPGA targets. The [simulation guide](https://github.com/vortexgpgpu/vortex/blob/master/docs/simulation.md) explains the performance flags and what each backend measures; the [debugging guide](https://github.com/vortexgpgpu/vortex/blob/master/docs/debugging.md) shows how instruction IDs line up in CSV traces. The README separately identifies VOLT, its LLVM-based SIMT compiler. | Keep the workload and result format stable when changing backend. Pair a cheap result check with a timed RTL run. For a compiler lesson, extend the local instruction format or use the existing ROM-to-PTX translator before taking on LLVM. |
| [Gemmini](https://github.com/ucb-bar/gemmini) | **Microarchitecture explained at successive scales.** The [architecture guide](https://github.com/ucb-bar/gemmini#architecture) moves from the host and DMA to private memory, controllers, and processing elements. The small 2×2 skew diagram explains why operands meet at the right cell. Its examples range from a scratchpad round trip and bare-metal template to ResNet50, with a clear distinction between Spike functional checks and cycle-accurate RTL simulation. | Put a small manually checkable matrix before the model demo. Show packing, skew, partial-tile padding, and the result for a named cell. |
| [NVDLA](https://github.com/nvdla/hw) | **An inspectable hardware/software boundary.** The [hardware spec](https://nvdla.org/hw/v1/hwarch.html) explains command/execute/completion, independent versus fused blocks, and why misaligned workload dimensions reduce useful MAC work. It supplies a trace-player testbench with sample workloads. The separate [software repo](https://github.com/nvdla/sw) and [compiler manual](https://nvdla.org/sw/compilation_tool.html) explain the mapping to a target-specific loadable and its runtime handoff. | Make the TPU mapper's output replayable as packed beats. Put both useful work and the array's peak capacity in the profile so the cost of padding is visible. |
| [CFU Playground](https://github.com/google/CFU-Playground) | **An experiment rather than a demo alone.** The [step-by-step lab](https://cfu-playground.readthedocs.io/en/latest/step-by-step.html) collects layer and loop counters, sets a baseline, changes one part of the kernel, and reruns golden checks before interpreting the cycle difference. It also provides a project template and a board-free simulation path. | Change one variable at a time. Keep matrix inputs and expected results fixed while inserting host idle edges, and explain the measured delta. |
| [OpenTitan](https://github.com/lowRISC/opentitan) | **Evidence attached to the IP.** The [UART verification guide](https://opentitan.org/book/hw/ip/uart/dv/index.html) links its spec, stimulus, scoreboard, coverage plan, smoke command, and reports. Its documentation distinguishes what the design does from how each claim is checked. | Apply the same structure without importing UVM: link features to their RTL, a named test or waveform, and an explicit coverage limit. |

## Applied to this repository

- **Bring your own workload.** The [matrix lab](../designs/tpu/example/MATMUL_LAB.md)
  accepts user-supplied INT8 JSON. The CPU and Icarus paths produce the same
  JSON output; the Icarus path also cross-checks against a scalar oracle.
  The shared host mapper, also used by Pico-LLM, can emit replayable input
  for each output tile. It lowers a matrix multiply to this tile's
  interface; it does not compile a neural-network graph or a GPU kernel.
- **Measure one trade-off with real edges.** The example uses four output
  tiles for a 5×5 result. With `K=3`, each launch takes nine busy
  cycles: three accepted beats and six drain edges. Two input idle edges
  raise this to eleven cycles without changing any result. Across the
  four launches, 75 useful MACs occupy 13.0% versus 10.7% of peak MAC slots
  in the measured windows. The profile excludes simulator process time and
  host work; it is separate from physical timing.
- **Connect claims to tests.** The [warp tile comparison](../designs/GPU_GUIDE.md)
  follows lane masking, warp arbitration, and memory coalescing with one
  test per topic. It explicitly distinguishes archived GPGPU-Sim output
  checks from BankedWarp's RTL-only memory schedule assertions.

## Next steps, in order

1. **Profile the existing GPU kernels.** Export issued instructions,
   active-lane slots, and granted bank batches with consistent units.
   First validate a masked Warp4 store and BankedWarp's one-/two-/four-batch
   cases against their waveforms. Separate cycle counters from reference
   checks so PTX output agreement never implies cycle equivalence.
2. **Make small custom GPU kernels easier to write.** Add a label-aware
   encoder for the documented local subset, with bit-exact checks
   against the current ROMs. Demonstrate an externally supplied masked
   vector program before expanding the instruction set.
3. **Follow a workload through larger layers only where it teaches
   something new.** If host-side accumulation over `K > 255` is added,
   show its extra launches and reduction cost. Add a batching experiment
   before introducing an SoC, DMA, or graph compiler; each would need
   its own correctness and performance evidence.
