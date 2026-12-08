# A first tour of Warp4

Warp4 executes a small GPU kernel with four threads moving through the
same instruction stream. This guide follows one vector addition from
host setup to hardware writeback. The [worked kernel](example/README.md)
has the instruction words and expected output, and the
[physical-design guide](pnr/README.md) follows the same tile into ASAP7.

## 1. Warp, lane, and active mask

A **warp** is the group that shares one program counter (PC). A **lane**
is one thread's execution slot. Warp4 fetches and decodes `add x4,x2,x3`
once, but each lane reads its own `x2` and `x3`, calculates its own sum,
and may write its own `x4`. These are four different register files
with the same register numbers. In every lane `x0` reads zero.

The four-bit **active mask** controls which lanes may write back or touch
scratchpad. With `0b1011` (bit 0 is the rightmost bit), lanes 0, 1, and 3
are active. Lane 2 keeps its registers and memory output unchanged.
Its ALU can still evaluate combinationally; the mask suppresses the
effects of that evaluation.

## 2. Find those ideas in the RTL

![Warp4 logical floorplan: shared fetch and decode, four execution lanes, and a shared scratchpad](images/warp4_tile.svg)

| Where to look | What to follow |
| --- | --- |
| [`gpu_warp_tile.v`](rtl/gpu_warp_tile.v) | The instruction interface goes to `u_warp`. A separate address mux gives the idle host or the running warp access to the 32-word scratchpad. |
| [`warp_core.v`](rtl/warp_core.v) | The PC, instruction register, mask, memory-lane counter, and `IDLE` → `FETCH` → `EXECUTE` state machine are shared. Look for the `lanes` generate block and the `alu_write` and `load_write` enables. |
| [`warp_decode.v`](rtl/warp_decode.v) | One decoder selects the instruction kind, ALU operation, and immediate for all lanes. |
| [`rv32_alu.v`](../vercore/rtl/rv32_alu.v) and [`regfile.v`](../vercore/rtl/regfile.v) | Each lane instantiates these same VerCore modules. The scalar CPU top and its pipeline registers are outside this tile. |

The diagram shows the logical grouping. Physical placement and routing
come from the [ASAP7 flow](pnr/README.md).

## 3. Follow a load and an add across clock edges

The host first writes input words into scratchpad, then pulses `start_i`.
Warp4 requests the instruction at byte address zero. It holds a fetch
request and its address until a rising edge with `instr_valid_i` high.
The supplied testbench withholds the first response for two extra cycles
to exercise that wait.

The table starts when an `LW` instruction is accepted. Each row names
the action committed at a rising edge:

| Edge | What happens |
| --- | --- |
| 0 | Latch `LW` and select memory slot 0. |
| 1 | If lane 0 is active, read its scratchpad word and write its destination register. |
| 2–3 | Do the same for lanes 1 and 2. An inactive slot consumes its cycle without requesting memory. |
| 4 | Visit lane 3, then advance the PC by four and return to fetch. |

An `ADD` needs only one execute edge after fetch: the active lanes
write their results together. There is no overlap between instructions,
so the next instruction reads the already committed results. If every
fetch responds on its first available cycle, an ordinary ALU instruction
uses one fetch cycle and one execute cycle, and a successful `LW` or `SW`
uses one fetch cycle and four execute cycles.

## 4. Check the result

Run the [worked example](example/README.md). In the full-mask run, lane 2
adds `33 + 9` and stores `0x0000002a`. With mask `0xb`, its output stays
at the host's sentinel `0xdeadbeef`. The test then reenables every lane
and stores `x4` to a *different* address: lane 2 reports `7`, proving
its register write was suppressed as well as its output store.

The [testbench guide](tb/README.md) describes the other assertions.
The [RTL interface guide](rtl/README.md) covers supported encodings,
reset, and how to drive the ports from a larger design.
