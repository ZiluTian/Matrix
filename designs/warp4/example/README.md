# Worked example: from vector add to lane writeback

The [testbench ROM](../tb/warp4_tb.v#L165-L176) supplies the instruction
words below. Each lane runs the same operations with its own registers.
For the full mask, the kernel computes the equivalent of:

```c
for (unsigned lane = 0; lane < 4; ++lane)
    out[lane] = a[lane] + b[lane];  /* uint32_t, wraps modulo 2^32 */
```

The host loads input vectors and fills the output region with
`0xdeadbeef` before each launch. Scratchpad addresses are bytes.

| Bytes | Purpose |
| --- | --- |
| `0x00`–`0x0f` | Four input words for `a` |
| `0x10`–`0x1f` | Four input words for `b` |
| `0x20`–`0x2f` | Four masked output words |
| `0x30`–`0x3f` | Four post-unmask snapshots of lane register `x4` |
| `0x40`–`0x43` | Shared word for checking store order |

## Instruction trace

This is an instruction listing for the ROM; the custom mnemonics label
the tile's encodings. They do not require a GPU compiler or a Vortex
assembler.

| PC | Instruction word | Operation |
| --- | --- | --- |
| `0x00` | `0000008b` | `lane_id x1` — write 0, 1, 2, or 3 into the corresponding lane. |
| `0x04` | `00209093` | `slli x1,x1,2` — turn the lane index into a byte offset: 0, 4, 8, or 12. |
| `0x08` | `0000a103` | `lw x2,0(x1)` — read `a[lane]`. |
| `0x0c` | `0100a183` | `lw x3,16(x1)` — read `b[lane]`. |
| `0x10` | `00700213` | `addi x4,x0,7` — initialize `x4` in all lanes. |
| `0x14` | `00f0100b` or `00b0100b` | `set_mask 0xf` or `set_mask 0xb`. |
| `0x18` | `00310233` | `add x4,x2,x3` — write only to active lanes. |
| `0x1c` | `0240a023` | `sw x4,32(x1)` — store only from active lanes. |
| `0x20` | `00f0100b` | `set_mask 0xf` — reactivate all lanes. |
| `0x24` | `0240a823` | `sw x4,48(x1)` — expose all four register values for inspection. |
| `0x28` | `04102023` | `sw x1,64(x0)` — all lanes write one address. Lane 3 goes last, leaving 12. |
| `0x2c` | `0000200b` | `halt` — complete the launch and let the host read scratchpad. |

## Generate and read the results

From the repository root in WSL, with Icarus Verilog and Python 3:

```bash
mkdir -p build
bash tools/run_sim.sh warp4 build/warp4.vvp > build/warp4.run.log
grep 'warp4: PASS' build/warp4.run.log
python3 designs/warp4/tb/check_vectors.py build/warp4.run.log
```

| Lane | `a` | `b` | Output (`0xf`) | Output (`0xb`) |
| --- | --- | --- | --- | --- |
| 0 | `0000000b` | `00000003` | `0000000e` | `0000000e` |
| 1 | `ffffffff` | `00000002` | `00000001` | `00000001` |
| 2 | `00000021` | `00000009` | `0000002a` | `deadbeef` |
| 3 | `7fffffff` | `00000001` | `80000000` | `80000000` |

`warp4: PASS` covers the output words, the register snapshots, the
shared-word ordering, and the additional [RTL tests](../tb/README.md).
The Python checker independently recomputes the eight printed lane
results, applying 32-bit wraparound. It should report
`Python reference: 8/8 lane outputs match`.
