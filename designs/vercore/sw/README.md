# Bare-metal software

| Path | Purpose |
| --- | --- |
| [`Makefile`](Makefile) | Builds directed-test ELFs for RV32I + Zmmul. |
| [`crt0.S`](crt0.S), [`vercore.ld`](vercore.ld) | Initialize the stack and link code at VerCore's reset PC (`0x2000`). |
| [`test_util.h`](test_util.h) | Pass/fail handshake shared by the tests and testbench. |
| [`tests/`](tests/README.md) | Directed C tests. |
| [`coremark/`](coremark/README.md), [`coremark_port/`](coremark_port/README.md) | Upstream benchmark and VerCore's bare-metal port. |

## Build and inspect one program

From the VerCore design directory in WSL:

```bash
make -C sw build/t_alu.elf
riscv64-unknown-elf-objdump -d sw/build/t_alu.elf
python3 tools/elf2hex.py sw/build/t_alu.elf sw/build/t_alu.hex
```

The Makefile passes `-march=rv32izmmul -mabi=ilp32` to the cross-compiler
and links `tests/t_alu.c` with `crt0.S` under `vercore.ld`. The `.elf` is
the linked RISC-V executable; disassembly should show `_start` at
`0x2000`. `elf2hex.py` writes one byte per line in memory order into
`.hex`, including the zero padding before the program. The
[Icarus build and replay instructions](../rtl/README.md#compile-the-verilog-and-run-it)
show how that format is loaded into the RTL simulation.

## Verify the toolchain and software

From the VerCore design directory in WSL:

```bash
make -C sw check-div
bash tools/run_all_tests.sh
```

The first command builds into `sw/build/` and prints
`check-div: OK (no div/rem emitted)`. The second runs the same test programs
on Spike and the RTL; expect `SUMMARY: 5 passed, 0 failed`.
