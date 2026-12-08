# `rtl/` — VerCore design source (single source of truth)

RV32I + ZMMUL, 5-stage in-order pipeline, flop-based register file, no
compressed instructions — exactly the spec in `spec/requirements.txt`
(§3.1 verbatim). Every synthesis and simulation run in this repo reads
these files; nothing here is generated.

See [RTL and the five-stage pipeline explained](../BEGINNERS_GUIDE.md#2-read-the-cpu-as-hardware)
for clocked logic, forwarding, hazards, and the multiplier.

| File | Role |
| --- | --- |
| `vercore.v` | top: PC and pipeline registers, hazard and stall control, operand forwarding, ZMMUL handshake |
| `if_stage.v` | IF: instruction fetch interface and PC + 4 |
| `id_stage.v` | ID: decode, register addresses, immediate generation, branch/jump decision, load-use detection |
| `ex_stage.v` | EX: ALU + mul-result selection (`alu_result` is the canonical EX result; mul result substituted when `mul_out_valid`) |
| `riscv_zmmul_mul.v` | ZMMUL unit, v2: 2-stage pipelined Wallace tree (cut at level 3), latency 2, `mul_start`/`mul_out_valid`/`mul_out_ready` handshake; the pipeline stalls while a mul is pending (paper §3.2) |
| `mem_stage.v` | MEM: load/store data path, byte enables, load-to-use forwarding |
| `wb_stage.v` | WB: writeback mux select |
| `regfile.v` | 32×32 flop register file (2 read ports, 1 write port, write-first bypass) |
| `vercore_defs.vh` | shared encodings: ALU ops, WB source select, RV32I opcodes, `RESET_PC = 0x2000` |
| `cache_model.v` | **TB-side only** behavioral instruction/data cache model (not part of the core, not synthesized — `pnr/config/vercore_config.mk` synthesizes `vercore` alone, which is what makes the area number the paper's "ex-cache" metric) |

## What to do with these files

Edit here, then re-verify before anything expensive:

```bash
tools/run_all_tests.sh            # directed suite: 5/5 vs Spike, cycle-exact
tools/run_test.sh t_mul     # one test: build + Spike trace + sim compare
tools/run_coremark_test.sh 10    # CoreMark 2K run (EEMBC CRC check inside)
```

Only after the directed suite is green, re-run P&R (`tools/run_synth.sh`,
see `../pnr/README.md`). A functional bug caught post-route costs ~33 min
of flow time — the gate chain is spelled out in the book, Appendix D.

## How to verify correctness

1. **Cycle-exact vs Spike** on the directed suite (`tools/run_all_tests.sh`):
   every committed instruction compared against `spike --log-commits`.
   Current state: 5/5 PASS, 0 mismatches.
2. **ZMMUL correctness**: `sw/tests/t_mul.c` — 14 directed corner cases
   (0, 1, 0x80000000, 0xDEADBEEF×0xCAFEBABE, …) × mul/mulh/mulhsu/mulhu
   plus a 200-case xorshift sweep, checked against a 64-bit scalar
   reference in the test program.
3. **System-level**: CoreMark known-CRC check (0xe714/0x1fd7/0x8e3a) plus
   CPI ≤ 1.5 target; measured 1.2497.
4. **Microarchitecture timing**: the mul handshake and stall behavior are
   visible in real GTKWave renders:
   `results/waveforms/gtkwave_t_mul_products.png` (operands →
   `mul_start` → `v1_q` → `valid_q` → `mul_out_valid/ready`, products
   landing in `result_q`) and `gtkwave_t_mul_window.png` (zero-product
   case). Regenerate with `tools/waveform_shots.sh` (see
   `results/README.md` §2).

## Where the RTL shows up downstream

- **Silicon split**: `../images/floorplan_modules.png` — module-level
  floorplan from a hierarchy-preserving synthesis of exactly these files
  (`tools/synth_hier.sh`): EX-MUL 40.9 % of area, regfile 33.0 %, top
  14.3 %, EX-ALU 6.8 %.
- **Placement**: `pnr/images/floorplan_stages.png` — the same design
  post-P&R, instances colored by the stage they belong to.
- Verdicts: `results/paper_comparison.md`, book §3–§9.
