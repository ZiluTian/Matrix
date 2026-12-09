# BankedWarp: two warps with parallel, coalesced memory

BankedWarp keeps [Warp2x4](../warp2x4/README.md)'s two four-lane warps,
branch divergence, and reconvergence. It replaces the one-lane-at-a-time
memory port with four banks of **shared memory**: either warp can read
or write the same 128-byte scratchpad.

Think of a **bank** as a small memory with its own read and write port.
Four consecutive 32-bit words go to four different banks. A
**coalescer** groups active lanes that address the same aligned
16-byte line so those banks can serve the lanes on the same clock edge.

```text
warp 0: four lane addresses → group pending lanes by line ─┐
warp 1: four lane addresses → group pending lanes by line ─┤
                                                           ↓
                                         one load batch + one store batch
                                                           ↓
                                       bank 0 │ bank 1 │ bank 2 │ bank 3
```

| Four lane addresses (bytes) | What the tile does |
| --- | --- |
| `0, 4, 8, 12` | One batch: all four banks take part. Warp2x4 would use four execute grants for the same access. |
| `12, 16, 20, 24` | Two batches: address 12 first, then addresses 16–24 on the next load or store grant. |
| `0, 16, 32, 48` | Four batches: each address uses bank 0 in a different line. |
| `4, 4, 4, 4` | One bank: a load broadcasts its word to four lanes; a store uses the highest active lane's data. |

A warp's `LW` or `SW` stays in flight until all its active lanes are
served. A load from one warp and a store from the other can use the
banks on the same clock edge. When both access the same word on that
edge, the load sees the old word. Two loads or two stores share their
respective port and alternate when both request it.

The [memory waveform](images/README.md) shows the actual grants, bank
masks, and replay cycles from the testbench.

## Run the worked test

From the repository root in WSL with Icarus Verilog:

```bash
bash tools/run_sim.sh bankedwarp build/bankedwarp.vvp
```

Expect `bankedwarp: PASS (coalescing, split lines, broadcast, overlap, masking, faults)`.
The [test walkthrough](tb/README.md) shows how to tell that the
parallel accesses really occurred. The [RTL guide](rtl/README.md)
explains bank addressing, grant timing, and the host port.

This uses the existing warp instruction encodings; no new instructions
are needed. The memory banks are on the tile and use local byte
addresses. There is no external memory controller, cache, or coherence
protocol in this profile. See the [ASAP7 flow](pnr/README.md) for the
synthesis and layout commands.
