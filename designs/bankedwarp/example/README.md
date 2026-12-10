# BankedWarp worked example: four addresses, two memory batches

Follow the split-line load in the [testbench](../tb/banked_warp_tb.v#L173-L184).
This case shows how the tile decides which lanes to serve together,
what it does with the remaining lanes, and how the host checks the
loaded words.

## 1. Find the inputs and instructions

An earlier test leaves `112` at byte address `12`: warp 1 writes
`100 + 4 × lane` to byte address `4 × lane`, and lane 3 writes that
word. Before this case, the host writes `111`, `222`, and `333` at
byte addresses `16`, `20`, and `24`.

| Warp 0 PC | Instruction | What each lane does |
| --- | --- | --- |
| `0x00` | `lane_id x1` | Put the lane number in `x1`: `[0, 1, 2, 3]`. |
| `0x04` | `slli x1,x1,2` | Turn the lane number into a byte offset: `[0, 4, 8, 12]`. |
| `0x08` | `lw x1,12(x1)` | Load four words at byte addresses `[12, 16, 20, 24]`. Each lane replaces its own `x1` with the word it reads. |
| `0x0c` and `0x10` | `lane_id x3`; `slli x3,x3,2` | Rebuild the lane offset in `x3`, since the load overwrote `x1`. |
| `0x14` | `sw x1,64(x3)` | Store the four results where the host can read them: byte addresses `[64, 68, 72, 76]`. |

## 2. Predict the bank and row

Each bank stores one 32-bit word from each 16-byte line. Divide the
byte address by 16 to find the **row**, dropping any remainder. Divide
the remainder by four to find the **bank**. For byte address `12`,
that's row 0, bank 3. At byte address `16`, the next line starts at
bank 0 of row 1.

| Lane | Byte address | Row | Bank | Word read |
| --- | --- | --- | --- | --- |
| 0 | `12` | 0 | 3 | `112` |
| 1 | `16` | 1 | 0 | `111` |
| 2 | `20` | 1 | 1 | `222` |
| 3 | `24` | 1 | 2 | `333` |

[`coalesce_line.v`](../rtl/coalesce_line.v) picks the line of the
lowest-numbered pending lane. At **695 ns**, lane 0 is served using bank
mask `1000` and the pending **lane** mask becomes `1110`. At **705 ns**,
lanes 1–3 are served together using bank mask `0111`; the instruction
finishes and the PC advances to `0x0c`. A bank mask describes memory
ports; a lane mask describes threads. Bit 0 is on the right in both.

## 3. Check both the data and the schedule

From the repository root in WSL, with Icarus Verilog:

```bash
mkdir -p build
bash tools/run_sim.sh bankedwarp build/bankedwarp-wave.vvp +memory_vcd=build/bankedwarp_memory.vcd
```

Look for `split line: two load batches with bank masks 8 then 7`,
followed by `bankedwarp: PASS`. The host checks `[112, 111, 222, 333]`
at addresses `[64, 68, 72, 76]`. These are assertions rather than
separate printed lines. The test also checks the two actual batches:
the same output words could otherwise come from four one-lane accesses.

In the [waveform guide](../images/README.md#memory-waveform), compare
these two edges with the contiguous load at 205 ns (one batch) and the
16-byte stride at 1735–1765 ns (four batches on bank 0).

## Follow the kernel from CUDA to PTX

The same loads written the way a CUDA programmer would write them — and
the part a compiler never sees:

```c
unsigned lane = threadIdx.x % 32;        // 0..3 here
unsigned off  = lane * 4;               // byte offset in scratch
value[lane]   = data[12 + off];         // the split-line load above
```

Each lane's load is one `ld.global.u32` in PTX (the
[GPGPU-Sim tutorial](../../../tools/benchmarks/gpgpu_sim/TUTORIAL.md) shows the
generator, [`translate.py`](../../../tools/benchmarks/gpgpu_sim/translate.py),
emitting exactly that shape from these ROM words; BankedWarp's memory
cases are not yet part of the recorded comparison set, so treat this as
the CUDA-level view rather than a verified run).

The point of the comparison is what is *missing*: nothing in the CUDA
program or the PTX mentions banks, rows, or batches. A compiler cannot
see the memory's port structure, so the split into two batches — bank
mask `1000` then `0111` at 695 ns and 705 ns above — is a
**microarchitectural decision the tile's coalescer makes in hardware**,
invisible at every layer above it. Verifying that decision needs the
RTL waveform, not a GPU simulator: the PTX comparison proves the same
*values*, while the [two-batch assertions](#3-check-both-the-data-and-the-schedule)
prove the same *schedule*.

## Disassemble and profile the trace

The [warp assembler and profiler](../../../tools/README.md#assemble-and-profile-warp-programs)
turn the same run into disassembly and cycle accounting. One command
simulates with a waveform trace and profiles it:

```bash
bash tools/benchmarks/run_profile.sh bankedwarp
```

The profiler's load-bank-mask histogram is the schedule check this
example has been doing by hand — the split-line load's two batches
appear exactly once each:

```text
  trace ends at 1891000 ps, 189 clock cycles sampled
  log $finish at 1891000 ps
  bankedwarp: PASS (coalescing, split lines, broadcast, overlap, masking, faults)

Load bank masks (nonzero):
  0b0001 (banks 0): 4 cycles
  0b0010 (banks 1): 1 cycles
  0b0111 (banks 0,1,2): 1 cycles
  0b1000 (banks 3): 1 cycles
  0b1111 (banks 0,1,2,3): 2 cycles

Warp 0:
  pending (memory-stall) cycles: 173
  per-lane pending cycles: lane 0: 164, lane 1: 163, lane 2: 164, lane 3: 166

Compute grants (idle rows omitted):
  0b01 (warp 0): 34 cycles
  0b10 (warp 1): 12 cycles
Load grants (idle rows omitted):
  0b01 (warp 0): 9 cycles
Store grants (idle rows omitted):
  0b01 (warp 0): 11 cycles
  0b10 (warp 1): 4 cycles
```

The nonzero load masks decompose into exactly the test programs'
accesses — 4 + 1 + 1 + 1 + 2 = **9**, the profiler's load-grant count:
`0b0001` ×4 is the 16-byte stride (four batches, all bank 0), `0b0010`
×1 is the broadcast load of the word at byte 4 (bank 1), `0b1000` then
`0b0111` are the two batches of the split-line load (address 12 on
row 0/bank 3, then addresses 16–24 on row 1/banks 0–2), and the two
`0b1111` entries are the fully coalesced contiguous loads. The pending
cycles are the lanes waiting for a later batch — the
[microarchitecture page](../MICROARCH.md#the-coalescer-one-row-per-grant)
explains why a lane never waits for a bank, only for its row's turn.
The grant counts show both warps sharing the three ports across the
run.

## Where this example lands in silicon

The archived [P&R runs](../pnr/runs/README.md) tell this example's
physical story twice. The v1 run missed the 2,000 ps target on the
host-readback output (17 setup violations); after a function-preserving
RTL fix that gave the host its own direct bank read, the v2 re-run
closed timing with 0 violations, worst slack +223.23 ps, and an
estimated Fmax of 562.82 MHz — see
[the run archives](../pnr/runs/v2/README.md). One fact is fixed by the
RTL regardless: the four banks and the 128-byte scratchpad are
synthesizable registers, not SRAM macros, so every word this example
reads or writes becomes a flip-flop in synthesis. When you run the
flow yourself, read `wns max` and the violation counts in
`6_finish.rpt` against the 2,000 ps target in
[constraint.sdc](../constraint.sdc), and compare the batches in your
waveform with what the coalescer in
[`coalesce_line.v`](../rtl/coalesce_line.v) must produce for the four
lane addresses above.
