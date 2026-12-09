# BankedWarp memory RTL

| File | Role |
| --- | --- |
| [`banked_warp_tile.v`](banked_warp_tile.v) | Instantiates the two warps, round-robin grants, and four shared banks. |
| [`coalesce_line.v`](coalesce_line.v) | Picks a line, groups matching active lanes, and routes their stores to banks. |
| [`warp_core.v`](../../warp4/rtl/warp_core.v) | Supplies the four lane addresses and write data in parallel when `PARALLEL_MEMORY=1`. Tracks which lanes still need service. |

## Address a bank

Each bank contains eight 32-bit words. Word addresses are interleaved:
byte address `[3:2]` picks a bank and `[6:4]` picks a row. The row
identifies a 16-byte line. For example, byte address `0x24` is in row 2,
bank 1. Only word-aligned addresses such as `0x24` are valid. The
scratchpad's final word is at `0x7c`.

On each memory grant, the lowest-numbered pending lane chooses the
row. Every pending lane asking for that row is served together.
Distinct word addresses in the row select distinct banks. Loads from
the same word share the read result. Concurrent stores to the same
word within a warp resolve in favor of the highest active lane.
Different rows are replayed on later grants, even if their bank
numbers do not overlap.

All active addresses are checked before the first batch for an
instruction. An unaligned or out-of-range lane faults the warp, and
that instruction makes no memory or register writes. Inactive lanes
do not participate in address checks. An all-zero lane mask completes
the instruction without reading or writing a bank.

## Read the interface

- `start_i`, the two fetch channels, and per-warp status bits have the
  [Warp2x4 interface](../../warp2x4/rtl/README.md#ports). The two
  reset-start PCs are `0x000` and `0x100`. The host can access the
  scratchpad only when both warps are idle and neither is starting.
  The scratchpad retains its contents across launches and must be
  initialized before use.
- `compute_issue_o`, `load_issue_o`, and `store_issue_o` indicate which
  warp receives each type of grant. Each class grants at most one warp
  per edge. A given warp can request only one class at a time.
- `load_banks_o` and `store_banks_o` show the banks used by the granted
  load and store. A zero bank mask can accompany a grant for a masked
  or faulting instruction. A nonzero mask denotes an actual batch.
- Each bank can supply one read and accept one write on the same edge.
  If they target the same word, the load captures the value before the
  write. Loads and stores in one warp finish before that warp fetches
  the next instruction. Cross-warp ordering follows the granted
  batches; a multi-line operation does not reserve all the banks
  through its last batch.
