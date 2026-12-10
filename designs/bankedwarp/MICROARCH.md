# BankedWarp microarchitecture

This page documents how [`banked_warp_tile`](rtl/banked_warp_tile.v)
extends [Warp2x4](../warp2x4/MICROARCH.md) with parallel memory: three
grant arbiters, the coalescer, the four-bank scratchpad, and the host
port fix that closed the v1 timing violations. The
[user overview](README.md#a-first-tour-why-one-port-is-not-enough)
explains banks and conflicts; the [worked example](example/README.md)
follows one split-line load.

![BankedWarp microarchitecture: two warp cores with combinational coalescers send compute, load, and store requests to three independent round-robin arbiters; load and store grants reach four banks of eight 32-bit words, one row per grant, while the host reads through its own per-bank direct decode](images/microarchitecture.svg)

## Module hierarchy

```text
banked_warp_tile                   rtl/banked_warp_tile.v
├── arbitration[0:2]               three round-robin arbiters:
│   │                              compute, load, store grants
├── generate banks[0:3]            four bank arrays words[0:7]
│   │                              (8 rows × 32 bits = 32 B per bank,
│   │                               128 B total) + host_word read path
└── generate warps[0:1]
    ├── warp_core u_warp           ENABLE_DIVERGENCE=1, PARALLEL_MEMORY=1
    └── coalesce_line u_coalesce   rtl/coalesce_line.v
```

The core change versus Warp2x4 is the `PARALLEL_MEMORY=1` parameter:
the core's memory port becomes a **vector** interface —
`vector_pending_o` (lanes still unserved), `vector_addr_o`/
`vector_wdata_o` (128 bits = four lane addresses/data), and
`vector_served_i`/`vector_rdata_i` coming back from the tile.

## Three grant paths, three arbiters

A warp's memory instruction issues as one of three request kinds
([banked_warp_tile.v](rtl/banked_warp_tile.v#L25-L30)):

```verilog
assign request[0] = issue_req & ~vector_req;              // compute
assign request[1] = vector_req & ~vector_write;           // load
assign request[2] = vector_req & vector_write;            // store
```

Each request kind has its own round-robin arbiter (the same
`prefer_warp1` pattern as [Warp2x4](../warp2x4/MICROARCH.md#the-issue-arbiter),
instantiated three times). Consequences:

- A warp's ALU instruction and the other warp's load can be granted on
  the **same edge** — the compute and load ports are independent.
- A load from one warp and a store from the other use different ports
  too; the core sees `issue_grant_i = compute || load || store` for
  its own warp.
- Two loads contend for the load port and alternate; same for stores.

The profiled run reports the counts: 34 compute grants for warp 0, 12
for warp 1; 9 load grants for warp 0; 11 + 4 store grants
([example profile](example/README.md#disassemble-and-profile-the-trace)).

## The coalescer: one row per grant

`coalesce_line` is purely combinational
([coalesce_line.v](rtl/coalesce_line.v)):

1. **Fault check**: any pending lane with `addr[31:7] != 0` or
   `addr[1:0] != 0` raises `fault_o`, which faults the warp.
2. **Row select**: the lowest-numbered pending lane chooses the 16-byte
   line — implemented as a descending-priority loop, so the last
   assignment (lowest pending slot) wins. `row_o = addr[6:4]` of that
   lane.
3. **Bank mask**: every pending lane whose address is on the chosen
   row sets `bank_mask_o[addr[3:2]]`; lanes on other rows are **not**
   served and stay pending.
4. **Store data**: for stores, ascending lane order means the
   highest-numbered lane supplying a bank's word overwrites the others
   in `bank_wdata_o` — the same-word broadcast rule.

A load's `served_o` clears those lanes from the core's
`pending_lanes_q` (`remaining_lanes = pending & ~served`); the
instruction stays in `EXECUTE` until all active lanes are served.
Lanes left on other rows are served by a later grant — that is the
**replay** the [overview](README.md) describes. In the archived
trace the split-line load `12, 16, 20, 24` produces bank masks
`0b1000` (bank 3, row 0) then `0b0111` (banks 0–2, row 1), exactly the
two batches the [worked example](example/README.md) predicts.

## The four banks

Each bank is `reg [31:0] words [0:7]` — 8 rows of 32 bits
([banked_warp_tile.v](rtl/banked_warp_tile.v#L72-L85)):

- **Warp reads** come from `words[read_row]`, where `read_row` is the
  granted warp's coalescer row (warp 1's grant wins the mux, matching
  the store priority).
- **Writes** commit on the rising edge when `store_banks_o[bank]` is
  set, at `write_row`, from the corresponding 32-bit slice of
  `store_data`.
- **Read-during-write** on the same word: reads are combinational and
  sample the pre-edge value, so a load on the same edge as a store to
  the same word sees the **old** word; the new word is visible from
  the next edge. The testbench checks this overlap rule.
- **Lane routing on load**: `load_data[32*lane +: 32] =
  read_word[lane_addr[lane][3:2]]` — each lane picks its own bank's
  result, so several lanes may read the same bank's word (broadcast).

## The host port and the v2 timing fix

The host may touch the banks only when `host_ready_o` is high: both
warps idle and no start pending. The v1 routing put the full warp
row/address decode in front of `host_rdata_o`, and the routed design
missed its 2,000 ps target on that output (17 setup violations,
archived as [`pnr/runs/v1/`](pnr/runs/v1/README.md)). The v2 fix gives
the host its own direct read path
([banked_warp_tile.v](rtl/banked_warp_tile.v#L62-L70)):

```verilog
assign host_word[bank] = words[host_row];   // per-bank direct decode
assign host_rdata_o   = host_read ? host_word[host_bank] : 32'b0;
```

Because `host_ready_o` requires every warp idle, no warp load can be
in flight during a host read, so `host_word[host_bank]` is identical to
the muxed `read_word[host_bank]` for every accepted host access —
function-preserving by mutual exclusion, verified by the unchanged
testbench. The re-run
([`pnr/runs/v2/`](pnr/runs/v2/README.md)) closes timing: 0 setup and
hold violations, worst slack +223.23 ps, estimated Fmax 562.82 MHz.

## Resources

From the archived v2 synthesis report
([`pnr/runs/v2/synth_stat.txt`](pnr/runs/v2/synth_stat.txt)):

| Quantity | Value | Where it comes from |
| --- | --- | --- |
| Cell area | 9,708.57 µm² | `Chip area for module '\banked_warp_tile'` |
| Async-reset flops (`DFFASRHQNx1`) | 8,239 | two warp register files + control; within 6 of [Warp2x4](../warp2x4/MICROARCH.md#resources)' 8,233 — the vectorized memory path changes a few control bits, the register files dominate |
| Plain flops (`DFFHQx4`) | 1,024 | the four banks: 4 × 8 rows × 32 bits |
| Arbiters | six cells, 1.27 µm² | three `prefer_warp1` pairs, measured in the [placed layout](images/README.md#physical-floorplan) |
| Die | 152.89 × 152.89 µm | pre-route `3_place.odb` |

Versus Warp2x4, the memory system grew by ~650 µm² of cells while the
warp datapaths stayed identical — the coalescer and extra arbiter are
cheap next to the register files, and the bank array is the same 1,024
flops as Warp2x4's scratchpad, reorganized into four independently
portable banks.

## Trace one split-line load

The [worked example](example/README.md) walks addresses
`12, 16, 20, 24` through both batches. In hardware terms:

1. `lw` fetches; the core latches `pending_lanes_q = mask_q` and
   raises `vector_req_o` with the four lane addresses.
2. Grant 1 (load port, warp 0): the coalescer picks row 0 (lowest
   pending lane, address 12), `bank_mask = 0b1000`, `served = 0b0001`.
   Bank 3 drives `words[0]`; lane 0 receives it via `load_data`.
3. `remaining_lanes = 0b1110` → the instruction stays in `EXECUTE`;
   the other warp may be granted in between.
4. Next load grant: row 1, `bank_mask = 0b0111`, `served = 0b1110`;
   lanes 1–3 receive `words[1]` slices; `remaining_lanes = 0` and the
   instruction completes.

The [profiler](../../tools/README.md#assemble-and-profile-warp-programs)
confirms the schedule from the trace: the two bank masks appear
exactly once each in the load-bank-mask histogram, and warp 0's
pending-lane count shows 173 stall cycles across the run.

## Related pages

- [Warp2x4 microarchitecture](../warp2x4/MICROARCH.md) — the tile this
  one extends.
- [RTL guide](rtl/README.md) — bank addressing and grant timing.
- [Worked example](example/README.md) — the split-line load.
- [Archived P&R runs](pnr/runs/README.md) — the v1 failure and v2 fix.