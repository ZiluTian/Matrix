# RNG simulation results

[`simulation.log.txt`](simulation.log.txt) is the output of the
[self-checking testbench](../tb/README.md), recorded from a passing run.
It is the design's functional evidence: every line is one check the
testbench made against a hand-listed expected word, so the log never
reuses the DUT's own shift logic as its checker.

## A tour of the log

The testbench drives a 10 ns clock and checks `random_word` 1 ns after
each rising edge, once the register update has settled. It makes thirteen
checks, then prints the verdict. Each row below is one labeled check in
the log:

| Check | What it proves |
| --- | --- |
| `reset priority` | Reset beats seed load and enable: the first edge loads `00000001` even though `seed` is held at `12345678`. |
| `default step 1`, `default step 2` | From seed `1`, the xorshift produces `00042021`, then `04080601`. |
| `hold` | With `enable=0`, the edge leaves `04080601` unchanged. |
| `resume` | With `enable=1` again, the sequence resumes at `9dcca8c5`. |
| `load seed` | `seed_load` writes `12345678` directly. |
| `seeded step 1`, `seeded step 2` | From that seed, the sequence is `87985aa5`, then `155b24a3`. |
| `reload while held` | Seed loading still works while `enable=0`. |
| `replay step 1`, `replay step 2` | Reloading the same seed replays `87985aa5`, `155b24a3` — the sequence is reproducible. |
| `zero seed` | A zero seed is normalized to `00000001`. |
| `after zero seed` | Advancing from `1` reproduces `00042021`. |

The run ends with the verdict line

```text
rng: PASS (reset, known sequence, hold, reseed, zero seed)
```

and the log's last line, `$finish called at 130000 (1ps)`, is 130 ns —
right after the final check. The [worked example](../example/README.md)
computes the first word by hand and tables the clock-by-clock readback;
the two `replay step` rows matching their `seeded step` rows is the
reproducibility claim made concrete.

## Reproduce it

From the repository root in WSL:

```bash
mkdir -p build
bash tools/run_sim.sh rng build/rng.vvp > build/rng.run.log
grep '^rng: PASS' build/rng.run.log
```

Expect `rng: PASS (reset, known sequence, hold, reseed, zero seed)`. A
mismatch calls `$fatal` with the case name and both words, so a failing
run exits non-zero; a passing run prints the thirteen lines above and
`$finish` at 130 ns. `build/rng.run.log` is scratch output, while
[`simulation.log.txt`](simulation.log.txt) is the tracked record.

## Where the physical results live

The layout numbers are not in this folder. They live under
[`../pnr/`](../pnr/README.md), which carries the
[stage-by-stage area and utilization](../pnr/README.md#the-archived-run-stage-by-stage),
the [timing diagnosis](../pnr/README.md#timing-diagnosis), and a
[report tour](../pnr/README.md#a-tour-of-the-archived-reports), all read
from the archived [initial run](../pnr/runs/initial/README.md). The
headline physical figures — 0 setup/hold violations at a 2,000 ps target,
a 387.70 ps minimum period, 54.14 µm² of standard cells, and a 0.125 mW
power estimate — agree with the [status ledger](../../STATUS.md) and the
[results table](../README.md#results-at-a-glance) in the design README.
Simulation proves the words; the physical reports prove the layout. The
[physical-design guide](../pnr/README.md) covers the separate flow.
