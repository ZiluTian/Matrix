# Warp2x4: two resident four-lane warps

Warp2x4 extends [Warp4](../warp4/README.md) to answer two questions:
**What if lanes in one warp disagree about a branch? What if one warp
is ready to run and the other is waiting?** There are two groups of
four lanes. Each group has its own instruction address (PC), active
mask, and lane registers. The tile grants one execute slot per clock
and shares a 128-byte scratchpad.

![Warp2x4 logical floorplan: two fetch ports, two four-lane warps, one issue arbiter, and a shared scratchpad](images/warp2x4_tile.svg)

See [how to read the figure](images/README.md) and the
[worked example](#worked-example-follow-one-branch) behind the `x4`
values at the bottom.

## Worked example: follow one branch

Follow warp 0 in the [testbench program](tb/README.md). Each lane first
sets `x1` to its lane number times four, so the four lanes hold
`[0, 4, 8, 12]`. All four then execute `beq x1,x0,+12` at PC `0x08`.
`BEQ` means “branch if equal,” and `x0` always reads as zero. Only lane 0
matches. The table follows the order the hardware executes the paths.

| Step | Active lanes (mask) | What executes |
| --- | --- | --- |
| Taken path at `0x14` | Lane 0 (`0001`) | `addi x4,x0,10` writes decimal `10` to lane 0's `x4`. The `join` at `0x18` switches to the lanes saved for the other path. |
| Deferred path at `0x0c` | Lanes 1–3 (`1110`) | `addi x4,x0,20` writes decimal `20` to each of their `x4` registers. The `join` at `0x10` brings all four lanes to `0x1c`. |
| Continue together at `0x1c` | Lanes 0–3 (`1111`) | `sw x4,32(x1)` stores the four results to byte addresses `32`, `36`, `40`, and `44`. |

The constants `10` and `20` come from the two `addi` instructions in
this test. Each lane has its own copy of `x4`, so the four stored
results are **`[10, 20, 20, 20]`**. **Reconvergence** means the lanes
share the next instruction again; their register values stay separate.
The simulation prints the values in hex: `0000000a` and `00000014`.

## What the other warp does

The round-robin arbiter alternates when both warps are ready. In the
same test, warp 0 waits for its first taken-path instruction. Warp 1
runs its own copy of the branch example and finishes while warp 0
waits. The [SIMT waveform](images/README.md#simt-waveform-branch-split-join-and-a-waiting-warp)
shows both lane masks and warp 1's grants during that wait.

One load or store visits four lane slots, and the other warp can
execute between slots. [BankedWarp](../bankedwarp/README.md) keeps the
two warps and adds parallel accesses to a four-bank scratchpad.

## RISC-V and GPU instructions

The tile inherits Warp4's RV32 integer ALU instructions, `LUI`, `LW`,
and `SW`. It adds standard RV32 `BEQ` and `BNE`; the warp evaluates the
comparison independently in each active lane. The SIMT controls use
RISC-V's reserved `custom-0` opcode (`0x0b`): Warp4's `lane_id`,
`set_mask`, and `halt`, plus Warp2x4's `join`. See the
[encoding and interface guide](rtl/README.md).

This is a SIMT extension of an RV32 subset. The custom encodings are
specific to this repository. The [GPGPU-Sim adapter](../../tools/gpgpu_sim/README.md)
translates the ROM words into PTX and compares the final lane values.
The [tutorial](../../tools/gpgpu_sim/TUTORIAL.md#3-follow-a-branch-from-risc-v-to-ptx)
traces the divergent `BEQ` and both `join` instructions through that
translation.

## Verify and build

From the repository root in WSL, with Icarus:

```bash
bash tools/run_sim.sh warp2x4 build/warp2x4.vvp
```

Look for `warp 1 finished with warp 0 stalled` and then `warp2x4: PASS`.
The [worked test](tb/README.md) shows the masks and explains how the
test proves one warp finishes while the other waits. The
[RTL guide](rtl/README.md) links to the scheduler and explains the
ports and branch encoding.

With the [physical-design tools](../../tools/README.md) installed:

```bash
bash tools/run_synth.sh --design warp2x4 synth
```

The shared ORFS runner maps `dual_warp_tile` to ASAP7 with a 2,000 ps clock
target. Synthesis writes `1_2_yosys.v` in
`/root/ORFS-may/flow/results/asap7/warp2x4/base/` by default. Omit `synth`
to run through GDS. Check `6_finish.rpt` in the corresponding `reports/`
tree for achieved timing. Both warp datapaths are instantiated in RTL;
they share issue bandwidth and scratchpad, with no dedicated placement
regions.
