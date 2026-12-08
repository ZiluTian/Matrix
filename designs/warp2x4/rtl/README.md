# Warp2x4 RTL and interface

[`dual_warp_tile.v`](dual_warp_tile.v) instantiates two copies of
[Warp4's core](../../warp4/rtl/warp_core.v) with divergence enabled. The
original Warp4 tile holds its own issue grant high and leaves divergence
disabled. The dual tile owns the grant logic and scratchpad; each
instance owns its PC, fetched word, registers, lane mask, memory slot,
and pending split state.

## Ports

- `start_i[w]` launches idle warp `w`. The entry addresses are `0x000`
  and `0x100`. Each warp starts with mask `0xf`. The asynchronous
  active-low reset clears lane registers; a relaunch retains register
  and scratchpad contents. Completion and fault bits are sticky per warp
  until it restarts or is reset.
- Respond to `instr_req_o[w]` with `instr_valid_i[w]` and a word in
  `instr_data_i[32*w +: 32]`. The requested byte address is in
  `instr_addr_o[32*w +: 32]`. Each channel holds its request and address
  until its response is sampled, independently of the other channel.
- `issue_o[w]` indicates the execute slot granted at the next rising
  edge. It includes control instructions and masked-off memory slots.
- The scratchpad host port is ready only when both warps are idle and
  neither is starting. The aligned byte address range is `0x00`–`0x7c`.
  Reads are combinational and writes commit on the rising edge.
  Initialize words before reading them. Warps sharing an address see
  stores in grant order.

## Branch and reconvergence

`BEQ` (`funct3=0`) and `BNE` (`funct3=1`) use the standard RISC-V B-type
encoding (`opcode=0x63`). Only active lanes vote. If all active lanes
agree, the branch follows that direction with the same mask. If no lanes
are active, it falls through. If they disagree, the taken lanes run
first. The core saves the fallthrough mask and PC and the original mask.

Both paths must end in a `join` and name the **same** reconvergence PC.
`join` uses opcode `0x0b`, `funct3=3`, zero `rs1` and `rd`, and a signed
12-bit byte offset in bits `[31:20]`, relative to the `join` instruction.
For example, `0x0040300b` means `join +4`:

1. The taken path's `join` saves its target and switches to the deferred
   fallthrough PC and mask.
2. The fallthrough path's `join` checks that its target matches and
   restores the original mask at that PC.
3. With no pending split, `join` simply jumps to its target. This lets
   the same program run when the branch is uniform.

Each warp supports one open split. A second divergent branch inside
that split, mismatched join targets, misaligned taken or join targets,
or `halt`/`set_mask` before reconvergence faults that warp. The other
warp can continue. Earlier stores are not rolled back. This is a
structured, explicit join protocol; it does not infer reconvergence
from arbitrary RISC-V control flow.
