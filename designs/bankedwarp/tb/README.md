# Test BankedWarp

[`banked_warp_tb.v`](banked_warp_tb.v) runs programs through the two
instruction ports and checks results through the host port. It also
counts batches from the bank masks. Final data alone would not catch a
regression back to one-lane-at-a-time accesses.

Start with the [worked split-line load](../example/README.md) for the
actual ROM instructions, input words, addresses, and observed bank masks.

## The six tests and what each one pins down

| Test (lines in `banked_warp_tb.v`) | What to expect |
| --- | --- |
| Contiguous access and overlap (L142–L171) | Warp 0 executes a four-bank load at the same edge as warp 1 executes a four-bank store. The two grants pair on one edge (`paired_batches = 1`); on the same line the load captures the **old** values (`10 + lane`), and the store's new values (`100 + 4 × lane`) are visible afterwards. A second pass moves the store to a different row and still overlaps. |
| Split line (L173–L184) | A load starting at byte 12 crosses a 16-byte line: exactly two load batches, bank-mask history `0x87` (`1000` then `0111`). The load overwrites its source register `x1`, so only completed lanes may advance their addresses; the store phase writes `[112, 111, 222, 333]` to bytes 64–76. |
| Duplicate word / broadcast (L186–L197) | Four lanes load a single word at byte 4 using **one** bank (mask `0b0010`, one batch). Then four lanes store to that same word: the highest-numbered lane's value wins, so byte 4 becomes `12` and the batch uses the word's own bank. |
| Masks and faults (L199–L211) | An invalid active lane (byte 77, not word-aligned) faults the whole store **before any write** — byte 124 keeps its old value `99`. With lane 0 masked out the same store is legal and writes `77` using one bank-3 batch (mask `0b1000`); an all-zero mask causes no memory access. |
| Two contending stores (L213–L243) | Both warps hold a two-line store pending. A `fork`/`join` watcher samples the grant port every half cycle: warp 1 wins the first grant (mask `0x8`), warp 0 the second, then warp 1 gets its replay grant (`0x7`) — and all four batches finish with the right data at bytes 12–24 and 44–56. |
| Same-bank stride (L245–L257) | A 16-byte stride hits four rows of bank 0: four batches, mask history `0x11` (`1` four times), data `500…503` at bytes 96–108. |

## The checks are independent of the design

- **Expected values are computed by the testbench itself**, from what
  the host put into scratch and what the ROM programs compute — there
  is no golden file that could drift with the RTL.
- **Schedule checks, not just data checks**: `load_batches` /
  `store_batches` / `paired_batches` count batches, and
  `load_history` / `store_history` shift registers keep the last two
  bank masks, so each test asserts the exact number of batches **and**
  their masks. Four one-lane accesses producing the same final data
  would fail the batch counts.
- **Every scratch word is read back** through the host port
  (`expect_word`) and compared.
- **Any mismatch calls `$fatal` immediately** with a message naming the
  broken property, and a `#10000` watchdog (L263–L264) fails a hung run
  instead of letting it spin forever.

## PASS for both RTL versions

The run passes on the current RTL (direct host read path). It also
passes on a scratch copy of the tile with the v1 muxed host-readback
path restored, at the same `$finish` time (1,891,000 ps) — the
function-preserving evidence for the v1 → v2 restructure. See
[results](../results/README.md#simulation-results).

## What PASS proves, and what it does not

PASS proves the coalescer, bank array, arbiters, and host port behave
as the six ROM programs require — coalescing, split-line replay,
same-word broadcast, load/store overlap, masking, and fault blocking —
at the schedule level the batch counters enforce. It does **not**
prove timing closure or anything physical; that is the job of the
[archived P&R runs](../pnr/runs/README.md), whose v1 → v2 story the
[results page](../results/README.md) summarizes.

From the repository root:

```bash
bash tools/run_sim.sh bankedwarp build/bankedwarp.vvp
```

Expect the contiguous, split-line, and strided observations followed
by `bankedwarp: PASS`. The [recorded simulation](../results/README.md)
contains the pass line and batch observations.
