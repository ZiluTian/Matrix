# Counter RTL

[`demo_counter.v`](demo_counter.v) is the synthesizable top. The
eight-bit count resets to zero, holds when disabled, increments when
enabled, and wraps after 255. From the repository root, run
`bash tools/run_sim.sh counter build/counter.vvp` and expect
`counter: PASS (reset, hold, increment, wrap)`.
See the [profile guide](../README.md) for synthesis and GDS.
