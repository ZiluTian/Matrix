# ALU test artifacts

`t_alu.elf` and `t_alu.hex` are the executable and memory image for
[`t_alu.c`](../../../sw/tests/t_alu.c). `t_alu.commit.log`, `t_alu.trace`,
and `t_alu.run.log` record Spike execution, expected register writes,
and the RTL verdict.

From the repository root in WSL, run `bash tools/run_test.sh t_alu`.
[`t_alu.run.log`](t_alu.run.log) and the rerun should show `RESULT: PASS`,
`cycles=97 insns=77 writes=54 CPI=1.2597`, and `mismatches=0`.
See [artifact replay](../README.md#inspect-replay-and-verify).
