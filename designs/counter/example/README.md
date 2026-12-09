# Worked example: from reset to wraparound

The [testbench](../tb/counter_tb.v) drives the inputs and checks `count`
on the falling edge, after the rising-edge update has settled.

| Check | Inputs at the preceding rising edge | Expected count |
| --- | --- | --- |
| Reset | `reset=1`, `enable=0` | `0` |
| Hold | `reset=0`, `enable=0` | `0` |
| First enabled tick | `reset=0`, `enable=1` | `1` |
| 255th enabled tick | `reset=0`, `enable=1` | `255` (`0xff`) |
| 256th enabled tick | `reset=0`, `enable=1` | `0` (`0x00`) |

The loop checks every enabled tick. At tick 256 the eight-bit result
drops the carry out of bit 7. A mismatch exits with `$fatal`; the pass
line appears only after all checks complete.

Try tracing one edge yourself: if `count` is `0x2a` and `enable` drops
to zero before the next rising edge, what should `count` be afterward?
It should still be `0x2a`, because neither branch updates the register
when both inputs are low. The supplied testbench checks hold at zero;
this example lets you reason about hold at a nonzero value.

From the repository root in WSL:

```bash
bash tools/run_sim.sh counter build/counter.vvp
```

Expect `counter: PASS (reset, hold, increment, wrap)`. Compare with the
[recorded log](../results/simulation.log.txt), then see the
[physical-design archive](../pnr/runs/smoke/README.md) for how the same
RTL maps to cells and routes to GDS.
