# Branch test artifacts

`t_branch.elf` and `t_branch.hex` are the executable and memory image
for [`t_branch.c`](../../../sw/tests/t_branch.c). `t_branch.commit.log`,
`t_branch.trace`, and `t_branch.run.log` record Spike execution,
expected register writes, and the RTL verdict.

From the repository root in WSL, run `bash tools/run_test.sh t_branch`.
[`t_branch.run.log`](t_branch.run.log) and the rerun should show
`RESULT: PASS`, `cycles=139 insns=120 writes=96 CPI=1.1583`, and
`mismatches=0`. See [artifact replay](../README.md#inspect-replay-and-verify).
