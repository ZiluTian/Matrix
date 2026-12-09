# Verify Warp2x4 in Icarus

[`dual_warp_tb.v`](dual_warp_tb.v) supplies a small ROM to each channel.
Start with the [worked example](../example/README.md) for the instruction
words, mask transitions, and host readback in the first `BEQ` case.

The test withholds warp 0's fetch response at `0x14` and waits for warp
1 to finish. It checks that warp 0 is still busy at that address and
that warp 1 received grants during the wait. It also checks one-hot,
round-robin issue on contention. Once both warps finish, it reads
`[10, 20, 20, 20]` from each of the two disjoint scratchpad regions:
warp 0 starts at byte address `0x20`, and warp 1 starts at `0x40`.
The lane's `x1` adds `0`, `4`, `8`, or `12` to its warp's base. This
is why `sw` can run on every lane after the join without the results
overwriting each other.

Additional launches cover a mismatched `join` (only warp 0 faults),
a uniform branch (all four lanes store `10`), and `BNE` (the outputs
become `[20, 10, 10, 10]`). The assertions reject unknown or incorrect
output words and a watchdog rejects a deadlock.

From the repository root run
`bash tools/run_sim.sh warp2x4 build/warp2x4.vvp`. Expect a message that
warp 1 finished with warp 0 stalled at `00000014`, followed by
`warp2x4: PASS (divergence, join, independent issue, fault isolation)`.
The `branch case=beq` rows show `out=0000000a` for lane 0 and
`out=00000014` for lanes 1–3 of each warp. Match those outputs to the
[branch instruction and join sequence](../example/README.md#2-follow-the-lane-mask-in-execution-order)
and the [timing in the VCD](../images/README.md#simt-waveform-branch-split-join-and-a-waiting-warp).
