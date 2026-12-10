# Counter simulation results

[`simulation.log.txt`](simulation.log.txt) is the recorded Icarus run.
The self-checking [testbench](../tb/README.md) asserts reset and checks
that the count holds when disabled, increments when enabled, and wraps
after 255.

## The archived verdict

The log is two lines:

```text
counter: PASS (reset, hold, increment, wrap)
designs/counter/tb/counter_tb.v:29: $finish called at 2580000 (1ps)
```

The second line is Icarus's `$finish` diagnostic: 2,580,000 picoseconds,
that is 2,580 ns, the falling edge of the last check. Re-running the
command below reproduces both lines exactly, with exit status 0.

## What the checks prove, and what they do not

The testbench samples `count` on falling edges, after each rising-edge
update has settled, and compares it against `step[7:0]`:

| Time | Check | What it proves |
| --- | --- | --- |
| 10 ns | `count === 0` after the first rising edge with `reset = 1`, `enable = 0` | Reset loads zero. |
| 20 ns | `count === 0` with `reset = 0`, `enable = 0` | The register holds when nothing is enabled. |
| 30 ns … 2580 ns | `count === step[7:0]` for `step` 1 … 256 | Every enabled increment, and the wrap: at the 256th enabled edge `count` goes 255 (`0xff`) → 0, checked at 2580 ns. |

That is 258 checks in total (two setup checks plus 256 loop
iterations); a mismatch would exit with `$fatal` before the PASS line.

What the run does **not** prove:

- **Reset priority over enable.** The testbench never asserts `reset`
  while `enable` is high, so the spec's "reset beats enable" row is not
  exercised in simulation. The [equivalence lab](../example/gate-level.md)
  covers that gap: Yosys proves the next-state function equal for every
  reset/enable combination, both inputs high included.
- **Anything physical.** Simulation says nothing about timing, power,
  DRC, or the mapped netlist. Those live in the
  [physical archive](../pnr/runs/smoke/README.md), and "did synthesis
  preserve the logic?" is a separate check (the
  [gate-level lab](../example/gate-level.md)).
- **Other stimulus.** The testbench drives one clean 10 ns clock and
  defined values on chosen edges; it injects no X values and sweeps no
  other clock period.

## Where the artifacts live

- The compiled simulator and any redirected log are scratch:
  `build/counter.vvp` and `build/counter.run.log`. Neither is archived.
- The archived evidence is [`simulation.log.txt`](simulation.log.txt)
  beside this README: the two lines quoted above.
- The physical artifacts of the same RTL (netlists, reports, GDS) are in
  [`../pnr/runs/smoke/`](../pnr/runs/smoke/README.md).

## Why a 1,000 ps smoke target

[`constraint.sdc`](../constraint.sdc) sets `period 1000` (1 GHz) with
100 ps input and output delays. It is deliberately a **smoke target**,
not a performance claim:

- [designs/README.md](../../README.md) calls the counter's 1,000 ps
  ASAP7 period "only an example" for the profile convention;
- the [beginner's guide](../../../BEGINNERS_GUIDE.md) calls it "a smoke
  target chosen to expose violations": a gate that a broken or
  pathologically slow design would fail, not a frequency the counter is
  specified to run at;
- [MATRIX_BOOK.md chapter 3](../../../MATRIX_BOOK.md#3-the-smallest-complete-chip)
  states the whole target as "count correctly, and fit inside 1,000 ps
  per clock".

The archived run passed the gate with room to spare: the routed layout's
estimated minimum period is 201.41 ps, about five times faster than the
target (1,000 / 201.41 ≈ 4.97). So the smoke target did its job: it
exposed no violations because there were none. See the
[timing diagnosis](../pnr/README.md#timing-diagnosis) for how the
verdict is read from the archived report.

## Regenerate the log

From the repository root in WSL:

```bash
mkdir -p build
bash tools/run_sim.sh counter build/counter.vvp > build/counter.run.log
grep -Fx 'counter: PASS (reset, hold, increment, wrap)' build/counter.run.log
```

Expect the PASS line and a zero exit status. The simulator's `$finish`
diagnostic may vary by version. For layout and timing, see the
[archived physical-design run](../pnr/runs/smoke/README.md).
