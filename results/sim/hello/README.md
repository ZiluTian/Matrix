# Worked example artifacts

`hello.elf` and `hello.hex` are the executable and memory image for
[`hello.c`](../../../example/hello.c). `hello.commit.log`,
`hello.trace`, and `hello.run.log` hold the Spike execution, filtered
register writes, and RTL result.

From the repository root in WSL, run `bash tools/run_test.sh hello`.
[`hello.run.log`](hello.run.log) and the rerun should show `RESULT: PASS`,
`cycles=29 insns=24 writes=16 CPI=1.2083`, and `mismatches=0`.
See [artifact replay](../README.md#inspect-replay-and-verify) to use
the committed HEX and trace.
