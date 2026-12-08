# CoreMark v2 artifacts

[`coremark.elf`](coremark.elf) is the linked ten-iteration benchmark.
[`coremark.hex`](coremark.hex) is its testbench memory image. Both are
stored in Git LFS. Use `riscv64-unknown-elf-objdump -d` on the ELF to
inspect the instructions.

## Rebuild, replay, and verify

From the repository root in WSL:

```bash
bash tools/run_coremark_test.sh 10
vvp build/coremark.vvp +hex=results/sim/coremark/coremark.hex \
  +trace=none +max=6000000
```

Expect `[TB] RESULT: PASS`, timed cycles `3930554`, CPI `1.2497`,
and list, matrix, and state CRCs `0000e714`, `00001fd7`, `00008e3a`.
This benchmark uses CRC validation; the directed tests use the
Spike trace comparison. See the [port](../../../sw/coremark_port/README.md).
