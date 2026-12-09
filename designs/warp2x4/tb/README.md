# Verify Warp2x4 in Icarus

[`dual_warp_tb.v`](dual_warp_tb.v) supplies a small ROM to each channel.
Both warps run the same instruction sequence at different entry PCs:

| Offset | Operation |
| --- | --- |
| `0x00`, `0x04` | Read the lane ID, then multiply by four to form a byte offset. |
| `0x08` | `beq x1,x0,+12` (`0x00008663`): lane 0 takes the branch, lanes 1–3 fall through. |
| `0x14`, `0x18` | The taken arm sets `x4=10`; `join +4` defers the common tail. |
| `0x0c`, `0x10` | The deferred arm sets `x4=20`; `join +12` restores the original mask at offset `0x1c`. |
| `0x1c`, `0x20` | All four lanes store their values and then halt. |

Follow the **active** mask of either warp as it goes through this
branch. The rightmost bit is lane 0:

| Phase | Mask | What changes |
| --- | --- | --- |
| Before `BEQ` | `1111` | Every lane compares its own `x1` with zero. |
| Taken path | `0001` | Only lane 0 writes `10` to its `x4`. The other lanes wait inside this warp's saved split state. |
| Other path | `1110` | The first `join` switches to lanes 1–3, which write `20` to their `x4`. |
| At the common continuation | `1111` | The second `join` restores the original mask; the store writes the result from each of the four lanes. |

The mask is about **lanes within a warp**. The scheduler's grant is
about **which warp can execute** at an edge. They track different things.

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
[branch instruction and join sequence](../README.md#worked-example-follow-one-branch)
and the [timing in the VCD](../images/README.md#simt-waveform-branch-split-join-and-a-waiting-warp).
