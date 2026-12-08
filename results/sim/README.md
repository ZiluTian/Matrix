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

## Generate the artifacts

From the repository root in WSL, run the test wrapper and save its
combined output. For example, to recreate the `t_alu/` artifacts:

```bash
mkdir -p sw/build
bash tools/run_test.sh t_alu > sw/build/t_alu.run.log 2>&1
```

Use the same command with `t_branch`, `t_md5`, `t_mem`, `t_mul`, or `hello`
in both places. `bash tools/run_all_tests.sh` runs the five `t_*` tests
and captures their logs the same way; it does not run `hello`.

| Artifact | Command or stage that writes it |
| --- | --- |
| `sw/build/t_alu.elf` | The wrapper runs `riscv64-unknown-elf-gcc` from `sw/`, with `-march=rv32izmmul -mabi=ilp32 -O2 -g`, compiling `crt0.S` and `tests/t_alu.c` and linking with `vercore.ld`. [Exact compiler invocation](../../tools/run_test.sh#L26-L30). |
| `sw/build/t_alu.commit.log` | The wrapper runs `spike --no-dm --disable-dtb --isa=rv32izmmul -m0:65536 --instructions=2000000 --log-commits --log=t_alu.commit.log t_alu.elf` from `sw/build/`, then truncates the log after the first `mem 0x00000010` line. [Spike and truncation commands](../../tools/run_test.sh#L32-L40). |
| `sw/build/t_alu.trace` | `python3 tools/spike_trace2txt.py sw/build/t_alu.commit.log sw/build/t_alu.trace` |
| `sw/build/t_alu.hex` | `python3 tools/elf2hex.py sw/build/t_alu.elf sw/build/t_alu.hex` |
| `sw/build/t_alu.run.log` | The `> sw/build/t_alu.run.log 2>&1` redirection saves the wrapper's build messages and `vvp` output. The wrapper compiles `build/t_alu.vvp` with Icarus, then runs `vvp build/t_alu.vvp +hex=sw/build/t_alu.hex +trace=sw/build/t_alu.trace +max=5000000`. [Compile and run commands](../../tools/run_test.sh#L45-L53). |

The generated files stay in `sw/build/`; the matching `results/sim/<test>/`
folder contains the archived copies. `build/<test>.vvp` is an intermediate
simulation executable. Rebuild it when replaying against a different RTL
revision. For benchmark images and VCDs, see the
[CoreMark](coremark/README.md#generate-and-replay) and
[waveform](../waveforms/README.md#generate-the-waveform-artifacts) commands.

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
