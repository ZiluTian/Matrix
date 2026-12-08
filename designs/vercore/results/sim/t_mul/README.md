# Multiplier test artifacts

`t_mul.elf` and `t_mul.hex` are the executable and memory image for
[`t_mul.c`](../../../sw/tests/t_mul.c). `t_mul.commit.log`, `t_mul.trace`,
and `t_mul.run.log` record Spike execution, expected register writes,
and the RTL verdict.

Generate all five files in `sw/build/` from the VerCore design directory in WSL:

```bash
mkdir -p sw/build
bash tools/run_test.sh t_mul > sw/build/t_mul.run.log 2>&1
```

See the [per-file commands](../README.md#generate-the-artifacts).
[`t_mul.run.log`](t_mul.run.log) and the rerun should show `RESULT: PASS`,
`cycles=9295 insns=6365 writes=5642 CPI=1.4603`, and `mismatches=0`.
See [artifact replay](../README.md#inspect-replay-and-verify) and the
[multiplier waveforms](../../waveforms/README.md).
