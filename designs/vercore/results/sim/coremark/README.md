# CoreMark v2 artifacts

[`coremark.elf`](coremark.elf) is the linked ten-iteration benchmark.
[`coremark.hex`](coremark.hex) is its testbench memory image. Both are
stored in Git LFS. Use `riscv64-unknown-elf-objdump -d` on the ELF to
inspect the instructions.

## Generate and replay

From the VerCore design directory in WSL:

```bash
bash tools/run_coremark_test.sh 10
```

The wrapper [cross-compiles and links](../../../tools/run_coremark_test.sh#L27-L36)
with `-DTOTAL_DATA_SIZE=2000 -DITERATIONS=10` to produce
`sw/build/coremark.elf`. It then runs
`python3 tools/elf2hex.py sw/build/coremark.elf sw/build/coremark.hex`.
The ELF and HEX under this directory are archived copies. To compare the
new image with the archive and replay the latter using the freshly
compiled testbench:

```bash
cmp sw/build/coremark.hex results/sim/coremark/coremark.hex
vvp build/coremark.vvp +hex=results/sim/coremark/coremark.hex \
  +trace=none +max=6000000
```

`cmp` should exit silently with status 0. Expect `[TB] RESULT: PASS`,
timed cycles `3930554`, CPI `1.2497`,
and list, matrix, and state CRCs `0000e714`, `00001fd7`, `00008e3a`.
This benchmark uses CRC validation; the directed tests use the
Spike trace comparison. See the [port](../../../sw/coremark_port/README.md).
