# Counter testbench

[`counter_tb.v`](counter_tb.v) drives reset and enable, checks each count
through wraparound, and exits with `$fatal` on a mismatch. It is listed
only in [`../sim.f`](../sim.f), so ORFS never synthesizes it.

The clock starts at `0` and toggles every 5 ns, a 10 ns period. Every
check samples `count` on a falling edge, after the rising-edge update
has settled. The sequence is: reset check at 10 ns, hold check at 20 ns,
then 256 increment checks from 30 ns to 2580 ns comparing `count`
against `step[7:0]`; the last one is the wrap from 255 (`0xff`) to 0.
A passing run prints `counter: PASS (reset, hold, increment, wrap)` and
ends with `$finish` at 2580 ns; a mismatch prints `count=... expected=...`
and exits nonzero.

Two limits to remember. The testbench never asserts `reset` while
`enable` is high, so the reset-priority row of the spec is covered by
the [equivalence lab](../example/gate-level.md), which proves the
next-state function for every input combination; and it checks chosen
edges only, so [what the checks prove and do not prove](../results/README.md#what-the-checks-prove-and-what-they-do-not)
is worth reading before trusting a PASS.

From the repository root
run `bash tools/run_sim.sh counter build/counter.vvp`; it should print
`counter: PASS (reset, hold, increment, wrap)`.
