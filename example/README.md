# example/ — the worked example: C → ISA → pipeline → silicon

One tiny C program, the RISC-V instructions it compiles to, and what
VerCore's five pipeline stages do to execute them. This is the "hello
world" tour of the whole reproduction: the same `rtl/*.v` files that
execute this example are the ones synthesized and placed-and-routed in
`pnr/` (§5).

If ISA, ELF, or pipeline stages are new to you, start with
[C programs and the CPU that runs them](../BEGINNERS_GUIDE.md#1-turn-a-c-program-into-bytes).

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

(`get_b()` is a separate function reading `0x408` through a volatile
pointer — see §2 for why that matters.)

## 2. What the compiler did

Tour build (1:1 statement-to-instruction mapping; `-O0`):

```bash
riscv64-unknown-elf-gcc -march=rv32izmmul -mabi=ilp32 -O0 -g -nostdlib \
    -nostartfiles -ffreestanding -fno-builtin -T sw/vercore.ld -Isw \
    sw/crt0.S example/hello.c -o build/t_hello_O0.elf
```

Disassembly (`objdump -d`, dataflow only; `-O0` spills pointers to the
stack, the tour reads the dataflow):

```
20c4:  00e7a023  sw   a4,0(a5)      # io[0] = 41
20d4:  00e7a023  sw   a4,0(a5)      # io[2] = 3
20dc:  0007a783  lw   a5,0(a5)      # a = io[0]
20e8:  00178793  addi a5,a5,1       # a = a + 1      (depends on the lw)
20fc:  00e7a023  sw   a4,0(a5)      # io[1] = a
2108:  00f70863  beq  a4,a5,2118    # if (a == 42)   -> taken here
2118:  f69ff0ef  jal  2080 <get_b>  # call: b = io[2]
2124:  02e787b3  mul  a5,a5,a4      # m = a * b      <- a real ZMMUL mul
```

Two compiler lessons worth keeping:

- **Constant multiplies vanish.** At `-O2` (the regression build) gcc
  strength-reduces `x * 3` into shift+add chains — no `mul` instruction
  exists in the image, so the core would never exercise the multiplier.
  With one operand constant the reduction happens regardless of opacity.
- **Both operands must be runtime values.** Hence `get_b()` (a function
  call boundary defeats constant propagation at `-O0`) and the multiply
  as `a * b` with both in registers: the image then contains `mul`, and
  the core really stalls on the ZMMUL handshake (§3, moment 4). The
  `-O2` regression build still verifies the same *semantics* (Spike
  compares every write), it just folds the multiply away.

## 3. What the five stages do

Specimen instruction `lw a5,0(a5)` (load `a`):

| Stage | What happens |
| --- | --- |
| IF | `pc_q` drives the instruction-memory read; `pc_plus4` computed in `if_stage.v` |
| ID | decode LOAD; `regfile` read of `rs1`; immediate generated; the operand arrives **already forwarded** (EX > MEM > WB network in `vercore.v`); latched into ID/EX |
| EX | ALU adds `rs1 + imm` (`alu_src` selects the immediate); address latched into EX/MEM |
| MEM | data-cache model reads the address; load data latched into MEM/WB |
| WB | writeback mux (`wb_sel = MEM`) writes `rd` on the next clock edge; `x0` reads 0 from the regfile |

The hazard moments this example actually hits:

1. **Load-use stall.** `lw` (EX/MEM) is followed by `addi a5,a5,1` which
   reads `rs1 = a5` in ID: `load_use_stall_o` (`id_stage.v:218`) holds
   IF/ID + PC and injects a bubble into EX; after the bubble the addi's
   operand is forwarded from the MEM boundary. This is the one case the
   flop regfile's write-first bypass cannot cover.
2. **ALU forwarding, no stall.** `addi` → `sw`/`beq` dependencies are
   covered by the EX > MEM > WB forwarding network: results ride the
   pipeline without bubbles.
3. **Branch in ID.** `beq` compares its operands in ID (on forwarded
   values, `id_stage.v:66`); when taken, `vercore.v` redirects PC and
   discards the instruction fetched alongside the branch — nothing has
   executed, so no EX/MEM/WB flush is needed.
4. **The mul stall.** `mul a5,a5,a4` asserts `mul_en`; the pipelined
   multiplier (`riscv_zmmul_mul.v`, 2-stage Wallace, latency 2) answers
   with the `mul_start` / `mul_out_valid` / `mul_out_ready` handshake
   while `mul_stall = valid_idex && mulen_idex && !mul_out_valid`
   (`vercore.v:159`) globally stalls the pipeline for exactly those two
   cycles. The handshake in silicon:
   `results/waveforms/gtkwave_t_mul_products.png`.

## 4. Verify it

The example can be rerun as a directed regression test. On each RTL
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

## 5. Where this example lands in silicon

The same `rtl/*.v` files that execute this example are what
[VerCore profile](../designs/vercore/README.md) supplies to ORFS: the
`mul` instruction runs in `u_mul`, the 1,008 µm² (40.9 %) block in
`../images/floorplan_modules.png`, and the worst setup path in
`pnr/runs/v2/6_finish.rpt` terminates inside it (`u_mul.lv3_q[2][28] →
u_mul.result_q[31]`). The stall/forwarding control that §3 describes
lives in the top level — the 14.3 % "TOP" block of the module floorplan.
C → ISA → pipeline → GDS is one chain, and this example walks all of it.
