# Warp4 RTL

[`gpu_warp_tile.v`](gpu_warp_tile.v) is the synthesis top. It wraps
[`warp_core.v`](warp_core.v) with one 32-word scratchpad.
[`warp_decode.v`](warp_decode.v) decodes once per instruction; its
internal control codes live in [`warp_ops.vh`](warp_ops.vh).
Each of the four `lanes` instantiates VerCore's
[`rv32_alu`](../../vercore/rtl/rv32_alu.v) and
[`regfile`](../../vercore/rtl/regfile.v).

## Tile interface

- Pulse `start_i` for one clock while idle. Fetch starts at byte address
  0 with all four lanes active. `done_o` and `fault_o` stay latched until
  the next start or reset. Scratchpad storage is not reset; initialize
  its inputs from the host. Lane registers are cleared by `reset_n`.
- While `instr_req_o` is high, return the word at `instr_addr_o` and
  pulse `instr_valid_i` when it can be captured. An address can be held
  across cycles while the warp waits for that response.
- The host accesses the scratchpad when `host_valid_i && host_ready_o`.
  Writes commit on a rising edge; reads are combinational. Starting a
  warp takes priority over host access, and the host port is unavailable
  while the warp runs. Addresses are byte addresses and must be aligned
  32-bit words in the range `0x00`–`0x7c`.
- A warp load or store visits lane slots in order 0–3, skipping
  masked-off lanes. If active lanes store to the same word, the last
  active lane wins. Unaligned or out-of-range active-lane accesses stop
  the warp with `fault_o`; writes by earlier lanes are not rolled back.

The custom instructions use opcode `0x0b`:

| `funct3` | Instruction | Fields |
| --- | --- | --- |
| 0 | `lane_id rd` | `rd` at bits `[11:7]`; each active lane receives its own ID. |
| 1 | `set_mask mask` | Mask at bits `[23:20]`, bit 0 for lane 0. Applies to the whole warp, even if the old mask is zero. |
| 2 | `halt` | Sets `done_o` and returns to idle. |

Other fields are reserved and must be zero. Unsupported instruction
encodings fault rather than silently executing as an add. Verify
the core through the [tile testbench](../tb/README.md).
