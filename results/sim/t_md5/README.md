# MD5 test artifacts

`t_md5.elf` and `t_md5.hex` are the executable and memory image for
[`t_md5.c`](../../../sw/tests/t_md5.c). `t_md5.commit.log`, `t_md5.trace`,
and `t_md5.run.log` record Spike execution, expected register writes,
and the RTL verdict.

From the repository root in WSL, run `bash tools/run_test.sh t_md5`.
[`t_md5.run.log`](t_md5.run.log) and the rerun should show `RESULT: PASS`,
`cycles=63795 insns=58167 writes=47390 CPI=1.0968`, and `mismatches=0`.
See [artifact replay](../README.md#inspect-replay-and-verify).
