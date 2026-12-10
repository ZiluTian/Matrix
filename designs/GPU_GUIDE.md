# Three warp tiles: lanes, scheduling, and shared memory

All three tiles reuse the [Warp4 decode and execution core](warp4/rtl/README.md).
A *lane* owns registers; lanes in a *warp* share a program counter and
an instruction. A lane mask selects which lanes participate. When two
warps are resident, an execution grant selects which warp advances.
BankedWarp additionally uses a bank mask to identify the memory ports
used by a batch. These masks and grants answer different questions.

| Profile | What changes | Follow the implementation | Evidence to look for |
| --- | --- | --- | --- |
| [Warp4](warp4/README.md) | One four-lane warp with a shared scratchpad. | [Tile wrapper](warp4/rtl/gpu_warp_tile.v) and [kernel walkthrough](warp4/example/README.md#instruction-trace). | With mask `0xb`, lane 2's output word remains `0xdeadbeef`. Its own `x4` also stays `7`, as shown by the separate post-unmask snapshot check. |
| [Warp2x4](warp2x4/README.md) | Two warps have independent PCs and lane masks, but share the execute slot. | [Dual-warp wrapper](warp2x4/rtl/dual_warp_tile.v) and [mask trace](warp2x4/example/README.md#2-follow-the-lane-mask-in-execution-order). | Warp 0 waits for PC `0x14`; warp 1 completes with 10 bypass grants. Both eventually store `[10,20,20,20]` after reconvergence. |
| [BankedWarp](bankedwarp/README.md) | Four shared-memory banks; coalescing combines same-line accesses, and pending lanes may need additional batches. | [Coalescer](bankedwarp/rtl/coalesce_line.v) and [bank/row calculation](bankedwarp/example/README.md#2-predict-the-bank-and-row). | Addresses `[12,16,20,24]` span two lines. Bank masks `0x8`, then `0x7`, produce readback `[112,111,222,333]`. |

## Run the evidence

From the repository root with Icarus Verilog and Python 3:

```bash
mkdir -p build
bash tools/run_sim.sh warp4 build/warp4-guide.vvp +reference_rom > build/warp4-guide.log
bash tools/run_sim.sh warp2x4 build/warp2x4-guide.vvp +reference_rom > build/warp2x4-guide.log
bash tools/run_sim.sh bankedwarp build/bankedwarp-guide.vvp +memory_vcd=build/bankedwarp-guide.vcd
python3 tools/benchmarks/gpgpu_sim/compare.py tools/benchmarks/gpgpu_sim/reference-results.txt \
  build/warp4-guide.log build/warp2x4-guide.log
```

The reference comparison reports `24/24 lane outputs match`. It compares
Warp4 and Warp2x4 against archived GPGPU-Sim results. For BankedWarp,
expect `split line: two load batches with bank masks 8 then 7`; its
testbench asserts both the returned words and the grant sequence.
The [BankedWarp waveform guide](bankedwarp/images/README.md#memory-waveform)
shows where to find those grants. The PTX comparison checks values for
its listed kernels; it does not validate BankedWarp or compare cycles
between GPU architectures.

Try predicting the bank and line for addresses `[0,16,32,48]`.
All four map to bank 0 on different lines, so they require four
batches. Compare this with `strided: four loads from different rows of
bank 0` in the same run. The [physical status table](STATUS.md) tracks
placement and routed evidence separately from these simulation checks.
