# VerCore microarchitecture

VerCore is the repository's deepest design, and its microarchitecture
already has a dedicated narrative: **[§2 From Words to
Microarchitecture](VERCORE_REPRODUCTION.md#2-from-words-to-microarchitecture)**
of the reproduction guide walks every spec sentence to a hardware
decision (pipeline shape, the multiplier, the cache boundary, the
termination protocol), and the [RTL guide](rtl/README.md) documents
every file. This page is the quick-reference map: the hierarchy, the
stage-by-stage datapath, and where each deep topic lives, so a reader
can find the level of detail they need.

![VerCore microarchitecture: a five-stage in-order pipeline IF, ID, EX, MEM, WB with all pipeline registers in vercore.v; branches resolve in ID, a forwarding bus returns EX/MEM/WB operands to ID so ALU dependencies never stall, EX holds the ALU and the ZMMUL multiplier, and the flat 64 KB RAM sits outside the core](images/microarchitecture.svg)

## Module hierarchy

```text
vercore                            rtl/vercore.v  (top: PC, pipeline
│                                                registers, hazard and
│                                                stall control, operand
│                                                forwarding, ZMMUL handshake)
├── if_stage u_stage_if            IF: fetch interface, PC + 4
├── id_stage u_stage_id            ID: decode, immediates, branch/jump
│   │                              decision, load-use detection
├── ex_stage u_stage_ex            EX: ALU + mul-result selection
│   ├── rv32_alu                   shared integer ALU (also used by the
│   │                              warp tiles' lanes)
│   └── riscv_zmmul_mul u_mul      ZMMUL v2: 2-stage pipelined Wallace
│                                  tree, latency 2, mul_start /
│                                  mul_out_valid / mul_out_ready handshake
├── mem_stage u_stage_mem          MEM: load/store path, byte enables,
│                                  load-to-use forwarding
├── wb_stage u_stage_wb            WB: writeback mux
└── regfile u_regfile              32 × 32 flop register file, 2 read
                                   ports, 1 write port, write-first bypass
```

`cache_model.v` is **testbench-side only** — it is not part of the
core and not synthesized; the physical runs synthesize `vercore`
alone, which is what makes the archived area number the paper's
"ex-cache" metric ([RTL guide](rtl/README.md)).

## The pipeline at a glance

Five stages, in order, one instruction per stage per cycle in the
ideal case; `RESET_PC = 0x2000`
([`vercore_defs.vh`](rtl/vercore_defs.vh)):

| Stage | File | What happens |
| --- | --- | --- |
| IF | `if_stage.v` | instruction fetch against the cache interface; PC + 4 |
| ID | `id_stage.v` | decode, register reads, immediate generation, branch/jump decision, load-use hazard detection |
| EX | `ex_stage.v` | ALU operation; multiplication result substituted when `mul_out_valid` (`alu_result` is the canonical EX result) |
| MEM | `mem_stage.v` | load/store data path with byte enables; load-to-use forwarding |
| WB | `wb_stage.v` | writeback source selection into the register file |

The hazard machinery — stalls, operand forwarding, and the ZMMUL
start/valid/ready handshake that holds the pipeline while a multiply
is pending — lives in the top (`vercore.v`), not in the stages, so
each stage file stays close to its datapath.

## Where each deep topic is documented

| Topic | Where |
| --- | --- |
| Spec sentence → microarchitecture decision, one by one | [reproduction guide §2.1](VERCORE_REPRODUCTION.md#21-spec-sentence--decision) |
| The pipeline, concretely | [§2.2](VERCORE_REPRODUCTION.md#22-the-pipeline-concretely) |
| The multiplier (Wallace tree, the v1 → v2 redesign) | [§2.3](VERCORE_REPRODUCTION.md#23-the-multiplier) and [§7.5](VERCORE_REPRODUCTION.md#75-the-timing-verdict--and-the-v2-redesign) |
| The cache boundary and why it matters for area | [§2.4](VERCORE_REPRODUCTION.md#24-the-cache-boundary--and-why-it-matters-for-area) |
| Termination protocol | [§2.5](VERCORE_REPRODUCTION.md#25-termination-protocol) |
| Bugs the verification harness caught (shift-amount mux, MD5 padding) | [§5](VERCORE_REPRODUCTION.md#5-the-bugs-the-harness-caught) |
| Cycle-exact comparison against Spike | [§4](VERCORE_REPRODUCTION.md#4-the-verification-harness-cycle-exact-against-spike) |
| CoreMark/MD5 results and CPI | [§6](VERCORE_REPRODUCTION.md#6-benchmarks-md5-and-coremark) |
| Waveform renders of the mul handshake | [results README](results/README.md) and [`rtl/README.md`](rtl/README.md#how-to-verify-correctness) |

## Resources (pointers)

The archived physical runs and the hierarchy-preserving synthesis are
summarized in the [RTL guide](rtl/README.md#where-the-rtl-shows-up-downstream):
EX-MUL is 40.9 % of the core area, the register file 33.0 %, the top
14.3 %, and the EX ALU 6.8 % — the multiplier dominates, which is
exactly the trade-off §2.3 and the v2 redesign discuss. VerCore is
also the one design whose P&R run *missed* its timing target with the
single-cycle multiplier and needed the pipelined redesign; the honest
account is [§7.4–§7.6](VERCORE_REPRODUCTION.md#74-stage-results-run-v1--single-cycle-multiplier).

## Trace one instruction

For a runnable trace with real numbers, the
[worked example](example/README.md) walks a program from C source
through GCC, Spike, the HEX image, and the testbench comparison to
the register-write stream; the multiplication corner cases in
`sw/tests/t_mul.c` (14 directed cases plus a 200-case sweep) are the
sharpest microarchitecture exercise because they exercise the
handshake stall directly. The [beginner's guide](../../BEGINNERS_GUIDE.md)
traces a simpler instruction through the same pipeline for a first
read.

## Related pages

- [Reproduction guide](VERCORE_REPRODUCTION.md) — the full narrative,
  paper comparison, and physical-design journey.
- [RTL guide](rtl/README.md) — file-by-file contracts and run
  commands.
- [Spec](spec/README.md) — the requirements the microarchitecture
  implements.