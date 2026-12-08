# Warp2x4: two resident four-lane warps

Warp2x4 extends [Warp4](../warp4/README.md) with per-lane conditional
branches, reconvergence, and a second resident warp. Each warp reuses
the original four-lane core. The tile grants one execution slot per
clock and shares a 128-byte scratchpad:

```text
instruction channel 0 → warp 0: PC, mask, pending split, four lanes ─┐
instruction channel 1 → warp 1: PC, mask, pending split, four lanes ─┤
                                          one round-robin grant ────┘
                                                        ↓
                                          shared scratchpad port
```

A warp waiting for an instruction is ineligible for a grant. The other
warp can execute and finish while that fetch is held. When both are
eligible, grants alternate. A load or store uses four grants to visit
its four lane slots; the other warp can issue between those slots.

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

From the repository root in WSL:

```bash
bash tools/run_sim.sh warp2x4 build/warp2x4.vvp
bash tools/run_sim.sh warp4 build/warp4.vvp
bash tools/run_synth.sh --design warp2x4 synth
```

Expect `warp2x4: PASS (divergence, join, independent issue, fault isolation)`
and the original `warp4: PASS`. The [worked test](tb/README.md) explains
the kernel, expected lane outputs, and how the test proves one warp
finishes while the other waits.

The shared ORFS runner maps `dual_warp_tile` to ASAP7 with a 2,000 ps clock
target. Synthesis writes `1_2_yosys.v` in
`/root/ORFS-may/flow/results/asap7/warp2x4/base/` by default. Omit `synth`
to run through GDS. Check `6_finish.rpt` in the corresponding `reports/`
tree for achieved timing. Both warp datapaths are instantiated in RTL;
they share issue bandwidth and scratchpad, with no dedicated placement
regions.
