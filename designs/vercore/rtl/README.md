# `rtl/` — VerCore design source (single source of truth)

RV32I + ZMMUL, 5-stage in-order pipeline, flop-based register file, no
compressed instructions — exactly the spec in `spec/requirements.txt`
(§3.1 verbatim). Every synthesis and simulation run in this repo reads
these files; nothing here is generated.

See the [reproduction guide](../VERCORE_REPRODUCTION.md) for the
microarchitecture decisions and the [beginner's guide](../../../BEGINNERS_GUIDE.md)
for clocked logic and RTL reading in general.

| File | Role |
| --- | --- |
| `vercore.v` | top: PC and pipeline registers, hazard and stall control, operand forwarding, ZMMUL handshake |
| `if_stage.v` | IF: instruction fetch interface and PC + 4 |
| `id_stage.v` | ID: decode, register addresses, immediate generation, branch/jump decision, load-use detection |
| `ex_stage.v` | EX: ALU + mul-result selection (`alu_result` is the canonical EX result; mul result substituted when `mul_out_valid`) |
| `rv32_alu.v`, `rv32_alu_ops.vh` | Shared integer ALU and its operation encodings, also used by the Warp4 lane datapath. |
| `riscv_zmmul_mul.v` | ZMMUL unit, v2: 2-stage pipelined Wallace tree (cut at level 3), latency 2, `mul_start`/`mul_out_valid`/`mul_out_ready` handshake; the pipeline stalls while a mul is pending (paper §3.2) |
| `mem_stage.v` | MEM: load/store data path, byte enables, load-to-use forwarding |
| `wb_stage.v` | WB: writeback mux select |
| `regfile.v` | 32×32 flop register file (2 read ports, 1 write port, write-first bypass) |
| `vercore_defs.vh` | shared encodings: ALU ops, WB source select, RV32I opcodes, `RESET_PC = 0x2000` |
| `cache_model.v` | **TB-side only** behavioral instruction/data cache model (not part of the core, not synthesized — `pnr/config/vercore_config.mk` synthesizes `vercore` alone, which is what makes the area number the paper's "ex-cache" metric) |

## Compile the Verilog and run it

Run the commands below from the VerCore design directory in WSL. You need Icarus
Verilog (`iverilog` and `vvp`). To check that the core sources parse and
that the `vercore` module and its instances resolve, start with:

```bash
iverilog -g2012 -I rtl -s vercore -t null rtl/*.v
```

Expect exit status 0 and no output file. `-I rtl` lets the compiler find
`vercore_defs.vh`, `-g2012` selects the language mode used by the test
scripts, `-s` chooses the top module, and `-t null` stops after the
compile check. This command does not exercise any instructions.

To run a program, compile the same RTL with the
[testbench](../tb/README.md) as the top. The testbench instantiates the
core and `cache_model.v`, supplies the clock and reset, and loads the
program into simulated RAM. The `.vh` header is included by the
RTL; it does not need to be passed as a source file.

```bash
mkdir -p build
iverilog -g2012 -I rtl -s vercore_tb -o build/hello.vvp \
  rtl/*.v tb/vercore_tb.v
```

This produces `build/hello.vvp`, a compiled simulation for `vvp`. It
contains the hardware model and testbench; the test program is loaded
separately. Replay the committed `hello` inputs with the following
commands. Git LFS is needed for the HEX image.

```bash
git lfs pull
vvp build/hello.vvp \
  +hex=results/sim/hello/hello.hex \
  +trace=results/sim/hello/hello.trace \
  +max=5000000 \
  +vcd=build/hello.vcd
```

`+hex` selects the RAM image, `+trace` selects Spike's expected
register-write stream, `+max` bounds the number of simulation cycles,
and `+vcd` optionally records signal transitions for GTKWave. Expect:

```text
[TB] RESULT: PASS
[TB] cycles=29 insns=24 writes=16 CPI=1.2083
[TB] mismatches=0
```

The HEX file need not fill the entire RAM. Icarus may warn about a
short `$readmemh` file; the testbench zeroes RAM before loading it.
Check for `[TB] opened trace file:` to confirm the reference was read.

### Generate fresh test inputs and artifacts

Run `bash tools/run_test.sh hello` to rebuild the program with
RISC-V GCC, run Spike, compile the Verilog, and execute `vvp`.
Use `t_mul` in place of `hello` to focus on multiplication.

| Output for `hello` | How it is produced and used |
| --- | --- |
| `sw/build/hello.elf` | GCC and the linker build the RISC-V executable from the C program, startup assembly, and linker script. Use `riscv64-unknown-elf-objdump -d` to read its instructions. |
| `sw/build/hello.hex` | `elf2hex.py` converts the ELF's loadable data to bytes for the testbench. |
| `sw/build/hello.commit.log` | Spike records the reference execution, trimmed at the completion store. |
| `sw/build/hello.trace` | `spike_trace2txt.py` extracts expected PC, destination register, and value triples. |
| `build/hello.vvp` | Icarus compiles the RTL and testbench into an executable simulation. |
| `build/hello.vcd` | Generated only when the simulation is run with `+vcd=`. Open it with `gtkwave build/hello.vcd`. |

The single-test script prints the verdict to the terminal. The suite
captures directed-test output in `sw/build/<test>.run.log`. The manual
simulation above can use archived program inputs without rerunning GCC
or Spike, which is useful when changing only RTL.

## How to verify correctness

1. Run `bash tools/run_all_tests.sh`. The testbench compares the ordered
   register-write events with Spike's reference stream. Expect
   `SUMMARY: 5 passed, 0 failed` and `mismatches=0` for every test.
2. **ZMMUL correctness**: `sw/tests/t_mul.c` — 14 directed corner cases
   (0, 1, 0x80000000, 0xDEADBEEF×0xCAFEBABE, …) × mul/mulh/mulhsu/mulhu
   plus a 200-case xorshift sweep, checked against a 64-bit scalar
   reference in the test program.
3. **System-level**: Run `bash tools/run_coremark_test.sh 10`. Expect
   CoreMark CRCs `0xe714`, `0x1fd7`, `0x8e3a` and measured CPI `1.2497`.
4. **Microarchitecture timing**: the mul handshake and stall behavior are
   visible in real GTKWave renders:
   `results/waveforms/gtkwave_t_mul_products.png` (operands →
   `mul_start` → `v1_q` → `valid_q` → `mul_out_valid/ready`, products
   landing in `result_q`) and `gtkwave_t_mul_window.png` (zero-product
   case). Regenerate with `tools/waveform_shots.sh` (see
   `results/README.md` §2).

## Where the RTL shows up downstream

`bash ../../tools/run_synth.sh --design vercore synth` runs Yosys and ABC on the design for
ASAP7 and generates a cell-level netlist, `1_2_yosys.v`, in the ORFS
results directory. The synthesis top is `vercore`; the simulator
testbench and its RAM are outside that hierarchy. For the subsequent
layout, use the [physical-design flow and verification guide](../pnr/README.md).

- **Silicon split**: `../images/floorplan_modules.png` — module-level
  floorplan from a hierarchy-preserving synthesis of exactly these files
  (`tools/synth_hier.sh`): EX-MUL 40.9 % of area, regfile 33.0 %, top
  14.3 %, EX-ALU 6.8 %.
- **Placement**: `pnr/images/floorplan_stages.png` — the same design
  post-P&R, instances colored by the stage they belong to.
- Verdicts: `results/paper_comparison.md`, book §3–§9.
