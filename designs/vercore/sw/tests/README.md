# Directed test programs

| Source | What it exercises | Expected cycles / instructions / writes |
| --- | --- | --- |
| [`t_alu.c`](t_alu.c) | Integer arithmetic, logic, and shifts | 97 / 77 / 54 |
| [`t_branch.c`](t_branch.c) | Branches, jumps, and dependent operands | 139 / 120 / 96 |
| [`t_mem.c`](t_mem.c) | Load/store widths and dependent loads | 90 / 67 / 42 |
| [`t_mul.c`](t_mul.c) | Zmmul signed and unsigned variants, edge cases | 9295 / 6365 / 5642 |
| [`t_md5.c`](t_md5.c) | MD5 against four known answers | 63795 / 58167 / 47390 |

## Run and verify

From the VerCore design directory in WSL, use `bash tools/run_test.sh t_mul` (replace
`t_mul` with the desired basename) or run `bash tools/run_all_tests.sh`.
Each run must end with `[TB] RESULT: PASS` and `[TB] mismatches=0`.
Compare with the [committed logs](../../results/sim/README.md).
