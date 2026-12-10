# Warp2x4 microarchitecture

This page documents how [`dual_warp_tile`](rtl/dual_warp_tile.v) is
built around two copies of the
[Warp4 core](../warp4/MICROARCH.md): what the tile itself adds — the
issue arbiter, the second fetch channel, the shared scratchpad
arbitration — and what the resources look like after synthesis. The
[branch and reconvergence protocol](rtl/README.md#branch-and-reconvergence)
is documented in the RTL guide; the
[worked example](example/README.md) traces a runnable divergent branch.

![Warp2x4 microarchitecture: two independent warp cores, each with its own PC, instruction register, active mask, branch-split registers, and four lane register files, share one execute slot through a round-robin arbiter and one scratchpad through a priority mux](images/microarchitecture.svg)

## Module hierarchy

```text
dual_warp_tile                     rtl/dual_warp_tile.v
├── prefer_warp1                   1-bit round-robin state
├── scratchpad[0:31]               32 words = 128 bytes, flops
└── generate warps[0:1]
    └── warp_core u_warp           rtl/warp_core.v (Warp4's core)
        │   parameters: ENTRY_PC = warp * 0x100,
        │               ENABLE_DIVERGENCE = 1, PARALLEL_MEMORY = 0
        ├── warp_decode u_decode   shared per warp
        └── generate lanes[0:3]    regfile + rv32_alu per lane
```

The tile adds no new execution hardware. Everything new is **ownership
and arbitration**: each `warp_core` instance owns its `pc_q`, `instr_q`,
`mask_q`, register file, and split registers; the tile owns the single
execute grant, both fetch channels' routing, and the scratchpad mux.

## The issue arbiter

One execute slot per clock, two requesters
([dual_warp_tile.v](rtl/dual_warp_tile.v#L24-L31)):

```verilog
assign issue_o[0] = issue_req[0] && (!issue_req[1] || !prefer_warp1);
assign issue_o[1] = issue_req[1] && (!issue_req[0] || prefer_warp1);
always @(posedge clk or negedge reset_n)
    if (!reset_n)          prefer_warp1 <= 1'b0;
    else if (|issue_o)     prefer_warp1 <= issue_o[0];
```

- A warp alone gets the slot combinationally.
- When both request, `prefer_warp1` decides; after granting warp 0 the
  preference flips to warp 1, and vice versa — strict alternation
  (round-robin), so neither warp can starve the other.
- `issue_o[w]` is what the core sees as `issue_grant_i`; `executing`
  in the core FSM is `issue_req_o && issue_grant_i`, exactly as in
  Warp4, so an ungranted warp simply holds its `EXECUTE` state.

The profiled run in the [example](example/README.md#4-reproduce-and-read-the-outputs)
shows the arbitration in numbers: over 115 cycles the grant bus reads
`0b01` (warp 0) 41 times, `0b10` (warp 1) 12 times, idle 62 times.

## Two independent fetch channels

Each warp drives its own `instr_req_o[w]` / `instr_addr_o[32*w +: 32]`
and samples `instr_valid_i[w]` / `instr_data_i[32*w +: 32]`. The
request and address hold until the response is sampled, independently
of the other channel
([rtl guide, Ports](rtl/README.md#ports)). When a warp's fetch has not
been answered, its `FETCH` state persists — the profiler calls these
`fetch-stall cycles` (17 for warp 0 in the archived trace: the
testbench deliberately delays warp 0's first taken-path instruction so
warp 1 can run — see
[the waveform guide](images/README.md#simt-waveform-branch-split-join-and-a-waiting-warp)).

## Shared scratchpad arbitration

The 32-word flop array has one write port and one read path shared by
both warps and the host
([dual_warp_tile.v](rtl/dual_warp_tile.v#L33-L47)):

- **Address priority**: `mem_valid[1]` beats `mem_valid[0]`, which beats
  the host — but the host port is only *accepted* (`host_ready_o`) when
  both warps are idle and neither is starting, so host and warp never
  collide; the priority only orders the two warps.
- **Reads** are combinational: the selected warp (or host) sees the
  array content before the edge.
- **Writes** commit on the rising edge; when both warps store on the
  same edge to the same word, warp 1's data wins (priority order), and
  stores from the two warps are visible to each other in grant order.

## What the divergence hardware adds inside each core

With `ENABLE_DIVERGENCE=1`, the same `warp_core` FSM grows two
instruction kinds and five state registers (`split_q`, `saved_mask_q`,
`deferred_mask_q`, `deferred_pc_q`, `join_pc_q`). The full protocol —
taken-path-first execution, the `join` handshake, the fault rules for
protocol violations — is in the
[RTL guide](rtl/README.md#branch-and-reconvergence), including the
[table of the five registers](rtl/README.md#why-there-is-no-ipdom-stack-or-barrier-table)
and why there is no IPDOM stack or barrier table. From the microarch
point of view the key facts are:

- A divergent branch executes in a single `EXECUTE` cycle; the split
  state is registered on that same edge, and the taken path starts at
  the next fetch with `mask_q <= taken_mask`.
- The tile supports **one open split per warp**; a second divergent
  branch inside a split faults that warp only — the other warp keeps
  running (fault isolation is per `warp_core` instance).
- `halt` and `set_mask` while a split is open also fault
  (`split_control_fault`).

## Resources

From the archived ASAP7 synthesis report
([`pnr/runs/initial/synth_stat.txt`](pnr/runs/initial/synth_stat.txt)):

| Quantity | Value | Where it comes from |
| --- | --- | --- |
| Cell area | 9,054.53 µm² | `Chip area for module '\dual_warp_tile'` |
| Async-reset flops (`DFFASRHQNx1`) | 8,233 | 2 warps × 4 lanes × 1,024 register-file bits, plus both cores' control state |
| Plain flops (`DFFHQx4`) | 1,024 | the shared 32 × 32-bit scratchpad |
| Arbiter state | 0.42 µm² (2 cells) | `prefer_warp1`, measured in the [placed layout](images/README.md#physical-floorplan) |
| Placed groups | warps 1,740.33 µm², scratchpad 373.25 µm² | measured on the pre-route database of the [placement figure](images/README.md#physical-floorplan), whose title reads a 147.91 × 147.91 µm die; the [archived run](pnr/runs/initial/README.md) measures 149.849 × 149.849 µm |

Comparing with [Warp4](../warp4/MICROARCH.md#resources): the second
warp roughly doubles the flop count (register files dominate), while
the arbiter and its state cell are nearly free — the cost of
independent issue is the duplicated datapath, not the scheduling.

## Trace one divergence through the hardware

The [worked example](example/README.md) follows the testbench's `BEQ`
scenario instruction by instruction. The hardware sequence for the
split at PC `0x08` (only lane 0 takes it):

1. **Vote**: each active lane compares `a` vs `b`; `lane_equal` is 1
   only for lane 0. `taken_mask = 0b0001`, `fallthrough_mask = 0b1110`
   — both nonzero, so `divergent`.
2. **Split** (registered): `split_q <= TAKEN_PATH`, `saved_mask_q <=
   0xf`, `deferred_mask_q <= 0b1110`, `deferred_pc_q <= 0x0c`;
   `mask_q <= 0b0001`, `pc_q <= 0x14` (the taken target).
3. **Taken path**: lane 0 alone executes `addi x4,x0,10` and reaches
   `join 4` at `0x1c`. The join records `join_pc_q`, restores
   `mask_q <= 0b1110`, `pc_q <= 0x0c`, and moves to
   `FALLTHROUGH_PATH`.
4. **Fallthrough path**: lanes 1–3 execute `addi x4,x0,20`, reach
   `join 12` at `0x10`; its target equals `join_pc_q` (no fault), the
   original `0xf` mask is restored, `split_q <= NO_SPLIT`, and all
   lanes store together at `0x20`.

The [profiler](../../tools/README.md#assemble-and-profile-warp-programs)
output pasted in the [example](example/README.md#disassemble-and-profile-the-trace)
shows exactly this timeline: warp 0 spends 28 cycles in `TAKEN_PATH`
and 14 in `FALLTHROUGH_PATH`, and 17 cycles waiting on fetch while
warp 1 is granted.

## Related pages

- [Warp4 microarchitecture](../warp4/MICROARCH.md) — the core this
  tile instantiates twice.
- [RTL and interface guide](rtl/README.md) — ports, branch encoding,
  and the reconvergence rationale.
- [Worked example](example/README.md) — the divergent-branch run.
- [BankedWarp microarchitecture](../bankedwarp/MICROARCH.md) — the
  next step: parallel memory instead of one lane at a time.