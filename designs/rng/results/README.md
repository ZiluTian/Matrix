# RNG simulation results

[`simulation.log.txt`](simulation.log.txt) is the output from the
[self-checking testbench](../tb/README.md). The first word after an
enabled advance from reset is `00042021`. The two `replay step` rows
match their corresponding `seeded step` rows.

From the repository root in WSL:

```bash
mkdir -p build
bash tools/run_sim.sh rng build/rng.vvp > build/rng.run.log
grep '^rng: PASS' build/rng.run.log
```

Expect `rng: PASS (reset, known sequence, hold, reseed, zero seed)`.
The [worked example](../example/README.md) shows how these words were
calculated. The [physical-design guide](../pnr/README.md) covers the
separate layout flow.
