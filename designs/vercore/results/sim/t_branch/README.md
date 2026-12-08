# Branch test artifacts

`t_branch.elf` and `t_branch.hex` are the executable and memory image
for [`t_branch.c`](../../../sw/tests/t_branch.c). `t_branch.commit.log`,
`t_branch.trace`, and `t_branch.run.log` record Spike execution,
expected register writes, and the RTL verdict.

Generate all five files in `sw/build/` from the VerCore design directory in WSL:

```bash
mkdir -p sw/build
bash tools/run_test.sh t_branch > sw/build/t_branch.run.log 2>&1
```

See the [per-file commands](../README.md#generate-the-artifacts).
[`t_branch.run.log`](t_branch.run.log) and the rerun should show
`RESULT: PASS`, `cycles=139 insns=120 writes=96 CPI=1.1583`, and
`mismatches=0`. See [artifact replay](../README.md#inspect-replay-and-verify).
