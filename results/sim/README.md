# Committed simulation artifacts

The directed-test folders contain a linked `.elf`, simulator byte `.hex`,
Spike `.commit.log`, filtered `.trace`, and RTL `.run.log`.
[`coremark/`](coremark/README.md) holds the benchmark ELF and HEX.
Use `git lfs pull` from the repository root to download large artifacts.

| Folder | Test |
| --- | --- |
| [`hello/`](hello/README.md) | C-to-pipeline worked example |
| [`t_alu/`](t_alu/README.md) | Integer ALU and shifts |
| [`t_branch/`](t_branch/README.md) | Branch and jump control |
| [`t_md5/`](t_md5/README.md) | MD5 known vectors |
| [`t_mem/`](t_mem/README.md) | Loads and stores |
| [`t_mul/`](t_mul/README.md) | Signed and unsigned multiplication |
| [`coremark/`](coremark/README.md) | EEMBC benchmark |

## Inspect, replay, and verify

From the repository root in WSL, choose a directed-test basename:

```bash
test_name=t_alu
grep -E 'RESULT|cycles=|mismatches=' "results/sim/$test_name/$test_name.run.log"
bash tools/run_test.sh "$test_name"
vvp "build/$test_name.vvp" \
  "+hex=results/sim/$test_name/$test_name.hex" \
  "+trace=results/sim/$test_name/$test_name.trace" +max=5000000
```

This first reads the archived verdict, then rebuilds and runs the test,
then replays the committed software inputs against the current RTL.
Expect `RESULT: PASS` and `mismatches=0` from each, with counts given
in the test-specific README.
