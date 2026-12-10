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

## The wraparound edge, end to end

This is the example the [book](../../../MATRIX_BOOK.md#3-the-smallest-complete-chip)
follows as the whole method in miniature: the one moment the eight-bit
register is hardest to get right.

1. **Before the edge.** The check at 2570 ns passed with `step = 255`,
   so `count = 0xff = 255`, and `enable` has been `1` since 20 ns.
2. **The rising edge at 2575 ns.** [`demo_counter.v`](../rtl/demo_counter.v#L10-L11)
   takes the `enable` branch: `count <= count + 8'd1`. The adder computes
   `0xff + 1 = 0x100`, but the register is eight bits wide and the design
   has no carry flag, so bit 8 is dropped and the next value is `8'd0`.
3. **The check at 2580 ns.** The testbench loop
   ([`counter_tb.v`](../tb/counter_tb.v#L26-L27)) calls
   `expect_count(step[7:0])` with `step = 256`; `256` masked to eight
   bits is `0`, so the task waits for the falling edge and fails with
   `$fatal` unless `count === 8'd0`.
4. **The log.** The run ends with `$finish called at 2580000 (1ps)`,
   2,580 ns, the same falling edge, in the
   [recorded log](../results/simulation.log.txt).

A passing run therefore proves the wrap and not just the increments: all
258 checks (two setup checks plus 256 loop iterations) complete without
`$fatal`. [MICROARCH.md](../MICROARCH.md#trace-one-edge) repeats the
trace in one paragraph.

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
