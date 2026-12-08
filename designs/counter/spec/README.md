# Counter behavior and timing

`demo_counter` is an eight-bit modulo-256 counter. Its only clock is
`clk`. Inputs `reset` and `enable` are active high, and `count[7:0]`
is the registered output.

| `reset` at rising edge | `enable` at rising edge | Next `count` |
| --- | --- | --- |
| 1 | Either | 0 |
| 0 | 0 | Previous count |
| 0 | 1 | Previous count plus 1, modulo 256 |

Reset is synchronous and takes priority over enable. Hold reset high
through a rising edge to initialize the count. The output retains its
value between rising edges.

The [ASAP7 constraints](../constraint.sdc) specify a 1,000 ps clock
period and 100 ps input and output delays. These are implementation
targets; the [archived timing report](../pnr/runs/smoke/README.md)
records the observed result. See the [worked example](../example/README.md)
for how the RTL simulation checks the state transitions.
