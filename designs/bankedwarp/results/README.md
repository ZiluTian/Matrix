# BankedWarp simulation results

[`simulation.log.txt`](simulation.log.txt) records a passing RTL run.
The batch observations distinguish a contiguous four-bank access from
a split-line access and a same-bank stride.

To regenerate the log from the repository root:

```bash
mkdir -p build
bash tools/run_sim.sh bankedwarp build/bankedwarp.vvp > build/bankedwarp.run.log
grep 'bankedwarp: PASS' build/bankedwarp.run.log
```

The expected batch counts and checks are in the
[testbench walkthrough](../tb/README.md).
