# Counter simulation results

[`simulation.log.txt`](simulation.log.txt) is the recorded Icarus run.
The self-checking [testbench](../tb/README.md) asserts reset and checks
that the count holds when disabled, increments when enabled, and wraps
after 255.

From the repository root in WSL, regenerate the log:

```bash
mkdir -p build
bash tools/run_sim.sh counter build/counter.vvp > build/counter.run.log
grep -Fx 'counter: PASS (reset, hold, increment, wrap)' build/counter.run.log
```

Expect the PASS line and a zero exit status. The simulator's `$finish`
diagnostic may vary by version. For layout and timing, see the
[archived physical-design run](../pnr/runs/smoke/README.md).
