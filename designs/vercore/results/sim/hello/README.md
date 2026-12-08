# Worked example artifacts

`hello.elf` and `hello.hex` are the executable and memory image for
[`hello.c`](../../../example/hello.c). `hello.commit.log`,
`hello.trace`, and `hello.run.log` hold the Spike execution, filtered
register writes, and RTL result.

Generate all five files from the VerCore design directory in WSL:

```bash
mkdir -p sw/build
bash tools/run_test.sh hello > sw/build/hello.run.log 2>&1
```

The wrapper uses [`example/hello.c`](../../../example/hello.c) and writes
the ELF, HEX, Spike log, and trace to `sw/build/`. The redirection saves
the run log there as well. See the [per-file commands](../README.md#generate-the-artifacts).
[`hello.run.log`](hello.run.log) and the rerun should show `RESULT: PASS`,
`cycles=29 insns=24 writes=16 CPI=1.2083`, and `mismatches=0`.
See [artifact replay](../README.md#inspect-replay-and-verify) to use
the committed HEX and trace.
