# Warp4 microarchitecture

This page documents how [`gpu_warp_tile`](rtl/gpu_warp_tile.v) is built:
its module hierarchy, control FSM, lane datapath, memory and host
protocols, and what the archived synthesis run mapped it to. The
[user-facing overview](README.md) explains what SIMT means; the
[worked example](example/README.md) traces a runnable kernel; this page
is the reference for *how the hardware is arranged*. All signal names
below are the actual names in [`rtl/warp_core.v`](rtl/warp_core.v) and
[`rtl/warp_decode.v`](rtl/warp_decode.v).

![Warp4 microarchitecture: the three-state control FSM on top; below, a shared decoder broadcasts controls and the active mask to four lanes with private register files and ALUs, one lane slot at a time reaching the shared scratchpad that the host may touch only while the warp is idle](images/microarchitecture.svg)

## Module hierarchy

```text
gpu_warp_tile                      rtl/gpu_warp_tile.v
├── scratchpad[0:31]               32 words = 128 bytes, flops (no SRAM macro)
└── warp_core u_warp               rtl/warp_core.v
    │   parameters: ENTRY_PC=0, ENABLE_DIVERGENCE=0, PARALLEL_MEMORY=0
    ├── warp_decode u_decode       rtl/warp_decode.v (shared by all four lanes)
    └── generate lanes[0:3]        one instance per lane
        ├── regfile u_regs         VerCore's 32×32 flop register file
        └── rv32_alu u_alu         VerCore's integer ALU
```

Everything except the register file and ALU is warp-specific. The tile
is a soft core: synthesis maps all of it to standard cells, there is no
imported macro or hardened memory (see
[Resources](#resources)).

## Control: a three-state FSM

`warp_core` has one FSM with states `IDLE=0`, `FETCH=1`, `EXECUTE=2`
(`state_q`, [warp_core.v](rtl/warp_core.v#L39-L40)):

| From | Condition (on a rising edge) | Action | To |
| --- | --- | --- | --- |
| `IDLE` | `start_i` | `pc_q <= ENTRY_PC`, `mask_q <= 4'b1111`, clear `done_o`/`fault_o` | `FETCH` |
| `FETCH` | `instr_valid_i` | latch `instr_q <= instr_data_i`, `pending_lanes_q <= mask_q`, `mem_lane_q <= 0` | `EXECUTE` |
| `EXECUTE` | `executing` and the instruction is `halt` | set `done_o` | `IDLE` |
| `EXECUTE` | `executing` and a fault rule fires (below) | set `done_o` and `fault_o` | `IDLE` |
| `EXECUTE` | `executing`, load/store, `mem_lane_q != 3` | `mem_lane_q <= mem_lane_q + 1` (stay in `EXECUTE`) | `EXECUTE` |
| `EXECUTE` | `executing`, everything else | `pc_q <= pc_q + 4` (or apply `set_mask`) | `FETCH` |

`executing` is `issue_req_o && issue_grant_i`. Warp4 has no arbiter, so
the tile ties `issue_grant_i` to `1'b1`
([gpu_warp_tile.v](rtl/gpu_warp_tile.v#L45)) — every `EXECUTE` cycle is
an executing cycle. The two sibling designs reuse the same FSM with a
real grant: [Warp2x4](../warp2x4/MICROARCH.md) arbitrates between two
warps, and the same core grows the branch/split states described in
[Warp2x4's branch protocol](../warp2x4/rtl/README.md#branch-and-reconvergence).

Because one fetched instruction stays resident until all four lane
slots are visited, a `lw`/`sw` holds the core in `EXECUTE` for four
cycles even when the active mask excludes some lanes; the
[profiler output in the worked example](example/README.md#disassemble-and-profile-the-trace)
shows four sampled cycles per memory-instruction execution, one per
lane slot.

## Fault rules

An instruction faults the warp (sticky `done_o` + `fault_o`, back to
`IDLE`) when any of these fires
([warp_core.v](rtl/warp_core.v#L159-L165)):

1. `warp_decode` returns `W_BAD` — an unsupported opcode or a
   non-zero reserved field. On Warp4 this includes `BEQ`/`BNE`
   (`0x63`): the decoder has no branch case, and `ENABLE_DIVERGENCE=0`
   means branches are not added anywhere else either.
2. A load or store whose address is outside the 128-byte scratchpad
   (`addr[31:7] != 0`) or unaligned (`addr[1:0] != 0`) —
   `mem_fault_i` at [gpu_warp_tile.v](rtl/gpu_warp_tile.v#L50).

The testbench exercises both: with mask `0b0001`, lanes 1–3 would
address bytes 128–136 (outside the 128-byte scratchpad) if they ever
issued, yet the warp must not fault because only lane 0's in-range
load at byte 124 runs
([tb/warp4_tb.v](tb/warp4_tb.v#L187-L199)).

## Datapath: one decoder, four lanes

The decode is shared; the compute is per lane
([warp_core.v](rtl/warp_core.v#L99-L125)):

- `warp_decode` turns `instr_q` into `kind` (`W_ALU`, `W_LOAD`, …, see
  [`warp_ops.vh`](rtl/warp_ops.vh)), an `alu_op`, and an immediate.
  Encodings are the RV32I subset plus the custom-0 controls; the full
  table is in the [RTL guide](rtl/README.md#supported-instruction-encodings).
- Each lane `l` reads its **own** register file: `a = u_regs.rd1`
  (source `rs1`) and `lane_rs2[l] = u_regs.rd2` (source `rs2`). One
  `add x4, x2, x3` therefore adds four different `x2`+`x3` pairs —
  one per lane — in the same cycle.
- The ALU input `b` is `imm` for I-type instructions or `lane_rs2[l]`
  for R-type.
- Writeback per lane is selected by `kind`:
  - `W_ALU`: `lane_result[l]`, gated by `mask_q[l]` (`alu_write`).
  - `W_LOAD`: the scratchpad word `mem_rdata_i`, only for the lane
    currently visited (`mem_lane_q == lane`) and only when the mask
    bit and no fault.
  - `W_LANE_ID`: the constant lane number (`LANE_ID = lane`).
  - `W_LUI`: the 20-bit immediate shifted into the top.
- Branch/jump logic exists in the same `always` block but is dead
  logic here: `is_branch` and `is_join` are guarded by
  `ENABLE_DIVERGENCE`, which is 0 for this tile.

`set_mask` is the only control that changes `mask_q` mid-program;
`halt` ends the program. There is no instruction that reads `mask_q` —
it only gates writes and memory slots.

## Memory and host protocols

**Lane-sequential memory.** With `PARALLEL_MEMORY=0` (this tile), a
load/store visits lanes in order: `mem_valid_o` is high only for
`mask_q[mem_lane_q]`, and `mem_addr_o`/`mem_wdata_o` come from
`lane_result[mem_lane_q]`/`lane_rs2[mem_lane_q]`
([warp_core.v](rtl/warp_core.v#L91-L94)). Masked-out lanes cost a slot
but never assert `mem_valid_o`.

**Scratchpad arbitration.** One physical 32×32-word flop array serves
both the warp's memory port and the host port
([gpu_warp_tile.v](rtl/gpu_warp_tile.v#L28-L40)):

- The address mux picks the warp's address while the warp is busy,
  otherwise the host's.
- The host port is accepted only when `host_ready_o = reset_n &&
  !busy_o && !start_i` — the warp is idle and not starting — so host
  and warp can never write the same word on the same edge.
- Reads are combinational; writes commit on the rising edge. All four
  lanes storing to the same word in one instruction write in ascending
  lane order, so the last writer (lane 3) wins — the testbench checks
  exactly this with the value 12 ([tb/warp4_tb.v](tb/warp4_tb.v#L157-L160)).

## Resources

From the archived ASAP7 synthesis report
([`pnr/runs/initial/synth_stat.txt`](pnr/runs/initial/synth_stat.txt)):

| Quantity | Value | Where it comes from |
| --- | --- | --- |
| Total cells | 34,086 | synthesis statistics |
| Cell area | 4,882.40 µm² | `Chip area for module '\gpu_warp_tile'` |
| Async-reset flops (`DFFASRHQNx1`) | 4,041 | the four register files plus shared control; each lane's constant-zero `x0` has its flops optimized away |
| Plain flops (`DFFHQx4`) | 1,024 | exactly the 32 × 32-bit scratchpad |
| Placed groups | lanes 4 × 419.44 µm², control 30.87 µm², scratchpad 373.25 µm² | [measured from the placed layout](images/README.md#physical-floorplan) on the 112.16 × 112.16 µm die |

The register file dominates: its 3,968 lane flops (4 lanes × 31
non-zero registers × 32 bits — each lane's constant-zero `x0` is
optimized away) are most of the 4,041 async-reset flops, the remainder
being shared control. The scratchpad is a flop array, not an SRAM macro,
which is why its 1,024 bits appear as 1,024 individual `DFFHQx4` cells.

## Trace one instruction through the hardware

The [worked example](example/README.md) follows the full vector-add
kernel from CUDA/PTX down to lane writeback. The shortest complete
trace is `add x4, x2, x3` (word `0x00310233` at PC `0x18` in the
[example's kernel](example/README.md#instruction-trace)):

1. **Fetch**: in `FETCH`, `instr_addr_o = pc_q` (say `0x18`); the
   testbench ROM answers with `instr_data_i`, latched into `instr_q`.
2. **Decode**: `opcode = 0x33`, `funct3 = 0`, `funct7 = 0` →
   `kind = W_ALU`, `alu_op = ALU_ADD`, `use_imm = 0`.
3. **Compute**: each lane reads `a = x2`, `b = x3` from its own
   register file; `rv32_alu` produces `lane_result[lane]`.
4. **Writeback**: `alu_write = executing && writes_lanes &&
   mask_q[lane]`; active lanes write `x4` on the same rising edge.
   With mask `0b1011`, lane 2 keeps its old `x4` (the `7` from the
   earlier `addi`), and its output word keeps the `deadbeef` sentinel
   — the testbench checks both
   ([tb/warp4_tb.v](tb/warp4_tb.v#L141-L156)).

The [profiler](../../tools/README.md#assemble-and-profile-warp-programs)
turns a whole run into these numbers automatically: the archived trace
profiles to 193 cycles, 19 unique instruction words, and the per-lane
write counts in the
[example's profile section](example/README.md#disassemble-and-profile-the-trace).

## Related pages

- [Design overview](README.md) — what the tile is for.
- [RTL and interface guide](rtl/README.md) — instruction encodings and ports.
- [Worked example](example/README.md) — the runnable kernel, end to end.
- [Warp2x4 microarchitecture](../warp2x4/MICROARCH.md) — the same core,
  two warps, plus branches and an arbiter.