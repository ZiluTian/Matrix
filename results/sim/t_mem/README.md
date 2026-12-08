# Memory test artifacts

`t_mem.elf` and `t_mem.hex` are the executable and memory image for
[`t_mem.c`](../../../sw/tests/t_mem.c). `t_mem.commit.log`, `t_mem.trace`,
and `t_mem.run.log` record Spike execution, expected register writes,
and the RTL verdict.

From the repository root in WSL, run `bash tools/run_test.sh t_mem`.
[`t_mem.run.log`](t_mem.run.log) and the rerun should show `RESULT: PASS`,
`cycles=90 insns=67 writes=42 CPI=1.3433`, and `mismatches=0`.
See [artifact replay](../README.md#inspect-replay-and-verify).
