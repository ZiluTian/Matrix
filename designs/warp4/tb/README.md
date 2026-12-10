# Warp4 verification

[`warp4_tb.v`](warp4_tb.v) loads two four-element vectors into scratchpad,
supplies a short instruction stream, and reads the outputs back. It is one
self-checking sequence: every check is a `$fatal(1, ...)` abort, so
reaching the PASS line proves every assertion up to that point. The input
vectors are `a` = 11, `0xffffffff`, 33, `0x7fffffff` and `b` = 3, 2, 9, 1
(lane 2: 33 + 9 = 42; lane 3: `0x7fffffff + 1` wraps to `0x80000000`).

## What each launch checks

| Step | Stimulus | Asserted |
| --- | --- | --- |
| `vector_add(4'b1111)` | The 12-word kernel, all lanes active | Each lane's output word; each lane's `x4` after unmasking (active lanes must hold `a+b`); the shared word at byte 64 equals 12, the last of four same-address stores in ascending lane order |
| `vector_add(4'b1011)` | The same kernel, lane 2 masked | Lane 2's output stays at the host's `0xdeadbeef` sentinel; after unmasking, lane 2's `x4` still holds the `addi` value 7, so the masked `add` wrote nothing |
| Masked out-of-range load | Mask `0b0001`; lane 0 loads byte 124 (`0xcafef00d`) and stores it at byte 68 | The load returns the active lane's word; the three masked lanes would address bytes 128–136 if they ever issued, yet the warp must not fault |
| Unaligned load | `lw x1, 2(x0)` at PC 0 | The launch ends with `fault_o` set |
| Unsupported encoding | Word `0x02000033` (MUL funct7) at PC 0 | The launch ends with `fault_o` set; the decoder rejects the reserved field |

In every launch the `launch` task first withholds the fetch response for
two cycles: the warp must hold `instr_req_o` at address 0, stay busy, and
keep `host_ready_o` low while it waits (the delayed-fetch behavior the
[beginner's guide](../BEGINNERS_GUIDE.md) describes). `host_put` and
`host_get` abort if the host port does not accept an access, and a 20 µs
watchdog kills a hung run.

## The independent Python checker

[`check_vectors.py`](check_vectors.py) parses the eight
`vector mask=...` lines the testbench prints, recomputes each result with
32-bit wrapping addition for active lanes and the sentinel for masked
ones, and prints `Python reference: 8/8 lane outputs match`. It reads
only the log, so it is a second implementation that must agree with the
RTL's own assertions. See the [results page](../results/README.md) for
the recorded output.

## Optional waveform and ROM dump

- `+simt_vcd=FILE` dumps the compact `simt` block (clock, PC, instruction,
  mask, `add_execute`, `lane_write`, and the four lane `x4` values) for
  the [figure guide](../images/README.md#simt-in-a-simulation-waveform).
- `+reference_rom` prints the ROM words that the
  [GPGPU-Sim adapter](../../../tools/benchmarks/gpgpu_sim/README.md)
  translates into PTX.

## What PASS does not prove

It proves functional RTL behavior only: no gate-level timing, no physical
behavior. The [physical-design guide](../pnr/README.md) carries the
layout verdict, including the documented slew residual. Spike is the
reference for the scalar VerCore regression; the warp's mask and lane
semantics are checked here.

## Run it

Run the [simulation commands](../README.md#run-and-verify-in-simulation)
from the repository root. Expect
`warp4: PASS (vector add, mask, shared scratchpad, faults)`.