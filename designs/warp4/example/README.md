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

## Follow the kernel from CUDA to PTX

The same kernel written as small CUDA programs — the shape a GPU
programmer would recognize — and the PTX (NVIDIA's virtual
instruction set) that [`translate.py`](../../../tools/benchmarks/gpgpu_sim/translate.py)
actually generates from the ROM words above. The full round trip,
including running it through GPGPU-Sim, is the
[GPGPU-Sim tutorial](../../../tools/benchmarks/gpgpu_sim/TUTORIAL.md).

```c
// Equivalent CUDA for the full-mask launch (scratch = the tile's
// 128-byte shared memory; mask 0xb is written with a predicated store):
unsigned lane = threadIdx.x % 32;        // the lane index
unsigned off  = lane * 4;               // byte offset into scratch
out[lane]     = a[lane] + b[lane];      // a at scratch+off, b at +16
```

Each translated ROM label is one PC. The excerpt below shows the
generated file's `vector_f_0_pc_N` labels unchanged but drops the
`vector_f_0_` prefix from the register and predicate names: `r<N>` is the
lane's register `x<N>`, and `active` is the predicate standing in for the
RTL's active mask:

```text
vector_f_0_pc_0:
    @active mov.u32 r1, lane;          // lane_id x1
vector_f_0_pc_4:
    @active shl.b32 r1, r1, 2;         // slli x1,x1,2  -> byte offset
vector_f_0_pc_8:
    add.u32 addr, r1, 0;               // lw x2,0(x1): address math
    cvt.u64.u32 ptr, addr;
    add.u64 ptr, %0, ptr;              // %0 = scratch base
    @active ld.global.u32 r2, [ptr];
vector_f_0_pc_c:
    ...                                // lw x3,16(x1), same shape
vector_f_0_pc_18:
    @active add.u32 r4, r2, r3;        // add x4,x2,x3
```

Two mapping facts worth keeping:

- **The active mask becomes a PTX predicate.** The RTL's `set_mask`
  emits `and.b32 temp, bit, <mask>; setp.ne.u32 active, temp, 0;`, and
  every lane-visible effect is guarded with `@active`. A masked lane
  still executes the instruction; the predicate suppresses only its
  writes. PTX calls this *predication*, and it is exactly what the
  `0xdeadbeef` sentinel checks.
- **The per-lane store unrolls.** The RTL's single `sw x4,32(x1)`
  becomes four `st.global.u32` instructions, one per lane, each
  additionally guarded by `lane == N` — because PTX stores go through
  one pointer register, while the RTL computes each lane's address in
  parallel.

The compiler-disassembly analogy holds: PTX is to a GPU what the ROM
dump is to this tile — a verifiable instruction-level view of the same
program — and the [instruction trace above](#instruction-trace) plays
the role of disassembly. With CUDA installed, the tutorial shows how to
compile `reference.cu` and grep the emitted PTX for the same
predicated branches.

## Follow lane 2 in both launches

The [testbench](../tb/warp4_tb.v) gives lane 2 `a=33` and `b=9`.
`lane_id` and `slli` make its byte offset `x1=8`. The two loads read
byte addresses `0x08` and `0x18` in the **scratchpad**, putting `33`
in `x2` and `9` in `x3`. The instruction at **PC** `0x18` is a separate
address: that's where `ADD` is fetched from the ROM.

| Where to look | All lanes active (`0xf`) | Lane 2 masked (`0xb`) |
| --- | --- | --- |
| Lane 2's `x4` before `ADD` | `7`, from `addi x4,x0,7` | `7`, from the same `addi` |
| Lane 2's `x4` after `ADD` | `42` (`0x2a`) | Still `7`; bit 2 of `0b1011` is zero |
| Output at `32 + 8 = 0x28` | `0x0000002a` | `0xdeadbeef`; the masked store leaves the host's initial word intact |
| Register snapshot at `48 + 8 = 0x38` | `0x0000002a` | `0x00000007`; the second store runs after unmasking |

The [SIMT waveform](../images/README.md#simt-in-a-simulation-waveform)
shows `x4` before and after the rising edge that commits the `ADD`.
This is how the test distinguishes a suppressed register write from
a suppressed scratchpad store.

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

## Disassemble and profile the trace

The [warp assembler](../../../tools/README.md#assemble-and-profile-warp-programs)
reads the same ROM words back as assembly, and the profiler turns a
waveform into per-instruction cycle counts. One command runs the
simulation with a trace and profiles it:

```bash
bash tools/benchmarks/run_profile.sh warp4
```

The profiler disassembles the ROM the testbench printed (excerpt —
the `vector_b` scenario differs from `vector_f` only at PC `0x14`):

```text
  scenario vector_f, warp 0:
    00000000  0000008b  lane_id x1
    00000004  00209093  slli x1, x1, 2
    00000008  0000a103  lw x2, 0(x1)
    0000000c  0100a183  lw x3, 16(x1)
    00000010  00700213  addi x4, x0, 7
    00000014  00f0100b  set_mask 0xf
    00000018  00310233  add x4, x2, x3
    0000001c  0240a023  sw x4, 32(x1)
    ...
```

and samples the waveform on every clock edge:

```text
  trace ends at 1930000 ps, 193 clock cycles sampled
  log $finish at 1930000 ps

Cycles per executed instruction (19 unique words):
  0000200b      63 cycles  halt
  0000a103      10 cycles  lw x2, 0(x1)
  0240a023      10 cycles  sw x4, 32(x1)
  0000008b       6 cycles  lane_id x1
  ...

Lane utilization: mask_q nonzero in 193 of 193 cycles, average
  3.72 of 4 lanes active (the mask holds between instructions)
  lane 0: active in 193 cycles, wrote x4 in 16
  lane 2: active in 169 cycles, wrote x4 in 14
```

Read the histogram against the
[microarchitecture](../MICROARCH.md#control-a-three-state-fsm): the
counts cover the whole run — three launches plus the host's
scratchpad reads — so they aggregate every execution of each word.
Per execution, an ALU or control word sits in `instr_q` for two
sampled cycles (EXECUTE, then the next FETCH); a `lw`/`sw` word sits
for four, because the lane-sequential memory port visits all four
slots before the instruction retires. `lane_id` (6 = 3 launches × 2
cycles) and the memory words follow that rule, while `halt` (63) and
the zero word (30) dominate: the testbench idles at `halt` and with
no instruction loaded while the host reads results back. Lane 2 wrote
`x4` fewer times than lane 0 because the `0xb` launch masks it out of
the `add`.

## Where this example lands in silicon

The [archived initial ASAP7 run](../pnr/runs/initial/README.md)
synthesizes the whole tile from this RTL, including the four lane
instances and the 128-byte scratchpad: every register the trace above
reads or writes is a flip-flop in the placed layout, and the scratchpad
words are flops too, not an SRAM macro. The run reports 5,123.44 µm² of
cells on a 112.162 µm die and met the 2,000 ps target (zero setup and
hold violations, minimum period 1,804.73 ps, about 554 MHz), while the
finish report still shows 90 max-slew violations, diagnosed in the
[physical-design guide](../pnr/README.md#the-90-max-slew-violations). The
four lanes have no reserved placement region: the partition in the
[logical floorplan](../images/warp4_tile.svg) is the RTL hierarchy, and
the placer chooses the real locations, visible in the
[placed view](../pnr/runs/initial/final_placement.webp.png).
