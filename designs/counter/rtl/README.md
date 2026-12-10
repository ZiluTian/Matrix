# Counter RTL

[`demo_counter.v`](demo_counter.v) is the synthesizable top: 13 lines,
one module, four ports (`clk`, `reset`, `enable`, and the eight-bit
registered `count`), and one `always @(posedge clk)` block. The
eight-bit count resets to zero, holds when disabled, increments when
enabled, and wraps after 255 because the register is eight bits wide;
the [spec](../spec/README.md) states the same transitions as a table,
and the [worked example](../example/README.md) follows them edge by
edge.

It is the only line in [`../rtl.f`](../rtl.f), so Icarus and ORFS build
the same hardware from it. Note the two top-module names: simulation
starts at the testbench `counter_tb` ([`../sim.top`](../sim.top)), while
synthesis and the physical flow target `demo_counter`
([`../config.mk`](../config.mk)). The flops synthesis maps the design
to are plain `DFFHQx4` parts with no reset pin; reset and hold are
computed in the gates in front of `D`
([MICROARCH.md](../MICROARCH.md#control-a-priority-mux-not-an-fsm)).

From the repository root, run
`bash tools/run_sim.sh counter build/counter.vvp` and expect
`counter: PASS (reset, hold, increment, wrap)`. To check that synthesis
preserved this logic before looking at any layout, run the
[gate-level equivalence lab](../example/gate-level.md). See the
[profile guide](../README.md) for synthesis and GDS.
