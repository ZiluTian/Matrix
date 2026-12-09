# RNG testbench

[`rng_tb.v`](rng_tb.v) generates a 10 ns clock and checks the output
1 ns after each rising edge, once the register update has settled.
It lists expected words as hexadecimal constants so the test does
not reuse the DUT's shift logic as its checker.

| Check | What it demonstrates |
| --- | --- |
| Reset with both other controls asserted | Reset wins and sets the output to `1`. |
| Advance, hold, resume | Starting at `1` gives `00042021`, `04080601`, and `9dcca8c5` in order. A disabled edge leaves the second of those values intact. |
| Seed with both enable and seed load asserted | The edge writes `12345678`, followed by `87985aa5` and `155b24a3` on subsequent advances. |
| Reload while disabled | Seed loading still works, and enabling later replays the same two words. |
| Load zero | The state becomes `1`, and the next enabled edge produces `00042021` again. |

From the repository root run
`bash tools/run_sim.sh rng build/rng.vvp`. A mismatch calls `$fatal`
with the case name and both words. The [worked sequence](../example/README.md)
explains the first transition, and the [recorded log](../results/simulation.log.txt)
shows every check. These assertions verify the sequence and control
logic, not its statistical properties.
