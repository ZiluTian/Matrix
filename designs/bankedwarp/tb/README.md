# Test BankedWarp

[`banked_warp_tb.v`](banked_warp_tb.v) runs programs through the two
instruction ports and checks results through the host port. It also
counts batches from the bank masks. Final data alone would not catch a
regression back to one-lane-at-a-time accesses.

Start with the [worked split-line load](../example/README.md) for the
actual ROM instructions, input words, addresses, and observed bank masks.

| Test | What to expect |
| --- | --- |
| Contiguous access and overlap | Warp 0 executes a four-bank load at the same edge as warp 1 executes a four-bank store. On a same-line access, warp 0 captures the old values. With different lines, the read and write each use their own row. |
| Split line | A load starting at byte 12 uses bank mask `0x8` for the first line and `0x7` for the next. The load overwrites its source register, exercising pending-lane tracking. |
| Duplicate word | Four lanes load a single word using one bank, then a same-word store leaves the highest lane's value. |
| Masks and faults | An invalid active lane stops the whole store before any write. Masked invalid lanes cause no fault; an all-zero mask causes no memory access. |
| Two contending stores | Independent warps store across two lines each. When both have a store pending, the grant alternates and all four batches finish. |
| Same-bank stride | A stride of 16 bytes yields four batches, all using bank 0. |

From the repository root:

```bash
bash tools/run_sim.sh bankedwarp build/bankedwarp.vvp
```

Expect the contiguous, split-line, and strided observations followed
by `bankedwarp: PASS`. The [recorded simulation](../results/README.md)
contains the pass line and batch observations.
