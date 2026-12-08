# Warp4 simulation results

[`simulation.log.txt`](simulation.log.txt) records the RTL regression.
It includes one result per lane for the full mask `0xf` and the partial
mask `0xb`. The PASS line also covers the register, scratchpad, fetch,
and fault assertions in the [testbench](../tb/README.md).

From the repository root in WSL, repeat the
[worked example](../example/README.md#generate-and-read-the-results).
Expect `warp4: PASS (vector add, mask, shared scratchpad, faults)` and
`Python reference: 8/8 lane outputs match`. The Python comparison can
also be run directly against the archived log:

```bash
python3 designs/warp4/tb/check_vectors.py designs/warp4/results/simulation.log.txt
```

For layout generation and timing reports, see the
[physical-design guide](../pnr/README.md).
