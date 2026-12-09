# example/ — the worked example: C → ISA → pipeline → silicon

One tiny C program, the RISC-V instructions it compiles to, and what
VerCore's five pipeline stages do to execute them. This is the "hello
world" tour of the whole reproduction: the core RTL that executes
this example also supplies the physical run in `pnr/` (§5).

If ISA, ELF, or pipeline stages are new to you, start with the
[beginner's guide](../../../BEGINNERS_GUIDE.md) for the shared hardware
concepts, then follow the CPU tour below.

| File | Role |
| --- | --- |
| `hello.c` | the example program (also runs as part of the regression) |

It builds against the same bare-metal infrastructure as the directed
suite in `sw/tests/`: `sw/crt0.S` (reset vector + stack), `sw/vercore.ld`
(linker script), `sw/test_util.h` (`CHECK` / `test_pass` / `test_fail`,
magic-word handshake at `0x10`).

## 1. The C source

```c
io[0] = 41u;            /* store 41             */
io[2] = 3u;             /* the other mul operand lives in memory  */
unsigned a = io[0];     /* load it back         */
a = a + 1u;             /* dependent add        */
io[1] = a;              /* store the result     */
if (a != 42u) {         /* branch on the value  */
    test_fail();
    return 1;
}
unsigned m = a * get_b();   /* ZMMUL: 42 * 3 */
CHECK(m == 126u);
```

[`hello.c`](hello.c) sets `io` to byte address `0x400`. Its three
32-bit words are at `0x400`, `0x404`, and `0x408`. `get_b()` reads
the last word through a volatile pointer.

## 2. What the compiler did

Build the teaching version with optimizations disabled (`-O0`). From
`designs/vercore/` in WSL, with the RISC-V toolchain on `PATH`:

```bash
mkdir -p build
riscv64-unknown-elf-gcc -march=rv32izmmul -mabi=ilp32 -O0 -g -nostdlib \
    -nostartfiles -ffreestanding -fno-builtin -T sw/vercore.ld -Isw \
    sw/crt0.S example/hello.c -o build/t_hello_O0.elf
riscv64-unknown-elf-objdump -d build/t_hello_O0.elf
```

Selected lines from the GCC 13.2.0 disassembly are below. Omitted
instructions include stack spills and reloads. The stack reload
at `0x20e4` is shown because the next instruction uses its result:

```
20c4:  00e7a023  sw   a4,0(a5)      # io[0] = 41
20d4:  00e7a023  sw   a4,0(a5)      # io[2] = 3
20dc:  0007a783  lw   a5,0(a5)      # a = io[0]
20e4:  fe842783  lw   a5,-24(s0)    # reload a = 41 from the stack
20e8:  00178793  addi a5,a5,1       # a = 42; depends on the reload at 20e4
20fc:  00e7a023  sw   a4,0(a5)      # io[1] = a
2108:  00f70863  beq  a4,a5,2118    # if (a == 42)   -> taken here
2118:  f69ff0ef  jal  2080 <get_b>  # call: b = io[2]
2124:  02e787b3  mul  a5,a5,a4      # m = a * b      <- a real ZMMUL mul
```

The two builds run the same C program but use different instructions.
In this `-O0` build, `get_b()` returns the word `3` in `a0`. The caller
moves it to `a4`, reloads `42` into `a5`, and executes `mul` at `0x2124`.
In the `-O2` regression build, the taken branch establishes that `a`
equals `42`. GCC still reads the volatile word at `0x408`, but computes
`42 * b` using shifts and additions. Inspect that build separately
with `riscv64-unknown-elf-objdump -d sw/build/hello.elf` after running
the regression below. The [directed multiply test](../sw/tests/t_mul.c)
checks the hardware multiplier independently of either compiler choice.

## 3. What the five stages do

Specimen instruction `lw a5,0(a5)` (load `a`):

| Stage | What happens |
| --- | --- |
| IF | `pc_q` drives the instruction-memory read; `pc_plus4` computed in `if_stage.v` |
| ID | decode LOAD; `regfile` read of `rs1`; immediate generated; the operand arrives **already forwarded** (EX > MEM > WB network in `vercore.v`); latched into ID/EX |
| EX | ALU adds `rs1 + imm` (`alu_src` selects the immediate); address latched into EX/MEM |
| MEM | data-cache model reads the address; load data latched into MEM/WB |
| WB | writeback mux (`wb_sel = MEM`) writes `rd` on the next clock edge; `x0` reads 0 from the regfile |

Follow these dependencies in the `-O0` listing:

1. **Load-use stall.** The stack reload at `0x20e4` is immediately
   followed by the `addi` at `0x20e8`. The core holds fetch and decode
   for one cycle and inserts an empty slot into execute. The load can
   then supply `41` to the add.
2. **ALU forwarding.** The next instruction, `sw a5,-24(s0)` at
   `0x20ec`, needs the new `42`. The core forwards the ALU result
   instead of waiting for the register-file write.
3. **Branch in decode.** At `0x2108`, `beq` compares the computed `42`
   against the expected `42`. Fetch redirects to `0x2118` and discards
   the instruction fetched from the fall-through path.
4. **The mul stall.** `mul a5,a5,a4` asserts `mul_en`; the pipelined
   multiplier (`riscv_zmmul_mul.v`, 2-stage Wallace, latency 2) answers
   with the `mul_start` / `mul_out_valid` / `mul_out_ready` handshake
   while [`vercore.v`](../rtl/vercore.v) holds the pipeline until the
   result is ready. The [RTL waveform guide](../results/waveforms/README.md)
   shows this handshake in the directed multiplier test.

## 4. Verify it

From `designs/vercore/` in WSL, run the `-O2` regression. On each RTL
register-write event, the testbench checks the instruction address,
destination register, and value against the next write in Spike's commit log:

```bash
bash tools/run_test.sh hello
```

Expected output (tail):

```
[TB] RESULT: PASS
[TB] cycles=29 insns=24 writes=16 CPI=1.2083
[TB] mismatches=0
```

To run the `-O0` image from section 2 against Spike as well, use the
same testbench executable built by `run_test.sh hello`:

```bash
spike --no-dm --disable-dtb --isa=rv32izmmul -m0:65536 \
  --instructions=2000 --log-commits --log=build/t_hello_O0.commit.log \
  build/t_hello_O0.elf
awk '{print} /mem 0x00000010/{exit}' build/t_hello_O0.commit.log \
  > build/t_hello_O0.commit.trunc
python3 tools/spike_trace2txt.py build/t_hello_O0.commit.trunc build/t_hello_O0.trace
python3 tools/elf2hex.py build/t_hello_O0.elf build/t_hello_O0.hex
vvp build/hello.vvp +hex=build/t_hello_O0.hex +trace=build/t_hello_O0.trace +max=1000
```

The trace stops at the store to `0x10`, where the program signals its
result. On the GCC 13.2.0 build above, expect `RESULT: PASS`,
`cycles=84 insns=65 writes=43 CPI=1.2923`, and `mismatches=0`.
In the Spike commit log, the `mul` at `0x00002124` writes
`0x0000007e` (126) to `a5` (`x15`).

## 5. Where this example lands in silicon

The [VerCore profile](../PROFILE.md) supplies the core RTL to ORFS.
The testbench and its memory model are simulation inputs. The
`mul` instruction runs in `u_mul`, the 1,008 µm² (40.9 %) block in
`../images/floorplan_modules.png`, and the worst setup path in
`pnr/runs/v2/6_finish.rpt` terminates inside it (`u_mul.lv3_q[2][28] →
u_mul.result_q[31]`). The stall/forwarding control that §3 describes
lives in the top level — the 14.3 % "TOP" block of the module floorplan.
C → ISA → pipeline → GDS is one chain, and this example walks all of it.
