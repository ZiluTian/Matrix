# Warp2x4: two resident four-lane warps

Warp2x4 extends [Warp4](../warp4/README.md) to answer two questions:
**What if lanes in one warp disagree about a branch? What if one warp
is ready to run and the other is waiting?** There are two groups of
four lanes. Each group has its own instruction address (PC), active
mask, and lane registers. The tile grants one execute slot per clock
and shares a 128-byte scratchpad.

![Warp2x4 logical floorplan: two fetch ports, two four-lane warps, one issue arbiter, and a shared scratchpad](images/warp2x4_tile.svg)

See [how to read the figure](images/README.md).
The [SIMT waveform](images/README.md#simt-waveform-branch-split-join-and-a-waiting-warp)
shows both warps' active masks and when warp 1 executes while warp 0 waits.

**Within one warp:** In the worked kernel, lane 0 takes the branch and
sets `x4=10`; the core then runs lanes 1–3 on the other path, setting
their `x4=20`. The `join` instructions bring the lanes back to the
same PC with the original active mask. This is **reconvergence**. Each
lane still keeps its own `x4`.

**Between warps:** The round-robin arbiter (the logic that chooses
which warp runs) alternates when both are ready. If only one is ready
because the other's fetch is delayed, the ready warp can keep running.
One load or store visits four lane slots, so the other warp can issue
between those slots.

[BankedWarp](../bankedwarp/README.md) keeps these two warps and adds
parallel, coalesced accesses to a four-bank shared scratchpad.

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
