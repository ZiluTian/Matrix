# Warp4 RTL

[`gpu_warp_tile.v`](gpu_warp_tile.v) is the synthesis top. It wraps
[`warp_core.v`](warp_core.v) with one 32-word scratchpad.
[`warp_decode.v`](warp_decode.v) decodes once per instruction; its
internal control codes live in [`warp_ops.vh`](warp_ops.vh).
Each of the four `lanes` instantiates VerCore's
[`rv32_alu`](../../vercore/rtl/rv32_alu.v) and
[`regfile`](../../vercore/rtl/regfile.v).

## Modules

| File | Role |
| --- | --- |
| [`gpu_warp_tile.v`](gpu_warp_tile.v) | Synthesis top: instantiates `warp_core` and the 32-word scratchpad; muxes the warp and host addresses onto the one memory port; raises `host_fault_o` and `mem_fault_i` on out-of-range or unaligned addresses; ties `issue_grant_i` to 1 because the tile has no arbiter. |
| [`warp_core.v`](warp_core.v) | The shared control: the `IDLE`/`FETCH`/`EXECUTE` FSM, program counter, instruction register, active mask, and memory-lane counter; the `lanes` generate block; the lane-sequential memory port. Parameters `ENTRY_PC=0`, `ENABLE_DIVERGENCE=0`, and `PARALLEL_MEMORY=0` fix the behavior this profile synthesizes. |
| [`warp_decode.v`](warp_decode.v) | One combinational decoder for the whole warp: opcode to instruction kind, ALU operation, and immediate; unsupported encodings come out as `W_BAD` and fault the warp. |
| [`warp_ops.vh`](warp_ops.vh) | The `W_*` instruction-kind constants shared by the decoder and the core. |
| VerCore [`rv32_alu`](../../vercore/rtl/rv32_alu.v) / [`regfile`](../../vercore/rtl/regfile.v) | Reused unchanged: the ten-operation integer ALU and the 32 × 32 flop register file (two asynchronous reads, one synchronous write, `x0` hardwired to zero). Each lane instantiates one of each. |

The [microarchitecture page](../MICROARCH.md) covers the FSM table, fault
rules, and datapath in detail; this page is the file and interface guide.

## What synthesis sees

The simulation runner and ORFS both read the same RTL source list
([`../rtl.f`](../rtl.f)): the three warp-specific files plus the two
VerCore modules. The runner also compiles the testbench list
([`../sim.f`](../sim.f)) with top module `warp4_tb`. ORFS maps the whole
tile, core, lanes, and scratchpad included, to standard cells; there is no
SRAM macro and no hardened block. The
[archived synthesis report](../pnr/runs/initial/synth_stat.txt) counts
34,086 cells and 4,882.40 µm², and flattening removes the module
boundaries, which is why placed cells carry names like `_55260_` instead
of `u_warp.lanes[...]`.

## Tile interface

- Pulse `start_i` for one clock while idle. Fetch starts at byte address
  0 with all four lanes active. `done_o` and `fault_o` stay latched until
  the next start or reset. Scratchpad storage is not reset; initialize
  its inputs from the host. Lane registers are cleared by `reset_n`
  and retain their contents across launches. A kernel should initialize
  registers before reading them, unless the host deliberately supplies
  their values through a preceding launch.
- While `instr_req_o` is high, return the word at `instr_addr_o` and
  pulse `instr_valid_i` when it can be captured. An address can be held
  across cycles while the warp waits for that response.
- The host accesses the scratchpad when `host_valid_i && host_ready_o`.
  Writes commit on a rising edge; reads are combinational. Starting a
  warp takes priority over host access, and the host port is unavailable
  while the warp runs. Addresses are byte addresses and must be aligned
  32-bit words in the range `0x00`–`0x7c`. A valid host access to an
  invalid address raises `host_fault_o` and does not modify scratchpad.
- A warp load or store visits lane slots in order 0–3, skipping
  masked-off lanes. If active lanes store to the same word, the last
  active lane wins. Unaligned or out-of-range active-lane accesses stop
  the warp with `fault_o`; writes by earlier lanes are not rolled back.

## Supported instruction encodings

| RV32 opcode | Operations |
| --- | --- |
| `OP` (`0x33`) | `ADD`, `SUB`, `SLL`, `SLT`, `SLTU`, `XOR`, `SRL`, `SRA`, `OR`, `AND` |
| `OP-IMM` (`0x13`) | `ADDI`, `SLLI`, `SLTI`, `SLTIU`, `XORI`, `SRLI`, `SRAI`, `ORI`, `ANDI` |
| `LUI` (`0x37`) | Write the upper immediate with the low 12 bits clear. |
| `LOAD` / `STORE` (`0x03` / `0x23`) | `LW` and `SW` only. The lane ALU adds the sign-extended immediate to `rs1`. |

The custom instructions use opcode `0x0b`:

| `funct3` | Instruction | Fields |
| --- | --- | --- |
| 0 | `lane_id rd` | `rd` at bits `[11:7]`; each active lane receives its own ID. |
| 1 | `set_mask mask` | Mask at bits `[23:20]`, bit 0 for lane 0. Applies to the whole warp, even if the old mask is zero. |
| 2 | `halt` | Sets `done_o` and returns to idle. |

Other fields are reserved and must be zero. Unsupported instruction
encodings fault rather than silently executing as an add. Verify
the core through the [tile testbench](../tb/README.md).
