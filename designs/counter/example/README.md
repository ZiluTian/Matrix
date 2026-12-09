# Worked example: from reset to wraparound

The [testbench](../tb/counter_tb.v) drives the inputs and checks `count`
on the falling edge, after the rising-edge update has settled.

## Follow the first clock edges

[`counter_tb.v`](../tb/counter_tb.v#L3-L10) starts the clock at `0` and
flips it every 5 ns, giving a 10 ns period. In
[`demo_counter.v`](../rtl/demo_counter.v#L7-L12), the
`always @(posedge clk)` block acts on each rising edge. It gives reset
priority, otherwise either adds 1 or leaves the register alone. The
[datapath figure](../images/README.md#logical-datapath) shows where the
old value feeds back into the calculation.

| Check | Rising edge | `reset`, `enable` | New `count` | Testbench checks at |
| --- | --- | --- | --- | --- |
| Reset | 5 ns | `1`, `0` | `0` | 10 ns |
| Hold | 15 ns | `0`, `0` | `0` | 20 ns |
| First enabled tick | 25 ns | `0`, `1` | `1` | 30 ns |
| 255th enabled tick | 2565 ns | `0`, `1` | `255` (`0xff`) | 2570 ns |
| 256th enabled tick | 2575 ns | `0`, `1` | `0` (`0x00`) | 2580 ns |

The loop checks every enabled tick. At tick 256 the eight-bit result
drops the carry out of bit 7. A mismatch exits with `$fatal`; the pass
line appears only after all checks complete.

Try tracing one edge yourself: if `count` is `0x2a` and `enable` drops
to zero before the next rising edge, what should `count` be afterward?
It should still be `0x2a`, because neither branch updates the register
when both inputs are low. The supplied testbench checks hold at zero;
this example lets you reason about hold at a nonzero value.

## Check the simulation

From the repository root in WSL:

```bash
bash tools/run_sim.sh counter build/counter.vvp
```

Expect `counter: PASS (reset, hold, increment, wrap)`. The testbench
checks `count` against `step[7:0]`, so at `step=256` the expected
eight-bit value is zero. A passing run prints the summary without
listing all 258 checks. In the [recorded log](../results/simulation.log.txt),
`2580000 (1ps)` is 2580 ns, the last falling-edge check. Then see the
[physical-design archive](../pnr/runs/smoke/README.md) for how the same
RTL maps to cells and routes to GDS. To check that synthesis preserved
the logic before looking at the layout, continue with the
[gate-level equivalence lab](gate-level.md).

## Where this example lands in silicon

The archived [ASAP7 smoke run](../pnr/runs/smoke/README.md) is the same
hardware as the testbench above. In its synthesis statistics,
`count[7:0]` appears as exactly eight `DFFHQx4_ASAP7_75t_R` flip-flops —
one per bit, clocked by the same rising edge the table above follows —
plus the combinational increment logic; the whole design is 6.62 µm² of
cells. The routed run met its 1,000 ps constraint with zero setup and
hold violations (`wns max 0.00`), and the extracted minimum period of
201.41 ps shows the margin a small counter has: the same flow on
VerCore's multiplier misses its target instead. The placed cells are
in [final_placement.webp.png](../pnr/runs/smoke/final_placement.webp.png).
The flat KLayout check still flagged 553 markers on the archived GDS,
so read the archive as a teaching run, not a sign-off.
