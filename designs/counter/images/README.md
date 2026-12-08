# Counter figures

## Logical datapath

![Counter datapath: count feeds an incrementer and next-value selection logic, then is stored in an eight-bit register](counter_datapath.svg)

Read left to right: the current count feeds the incrementer. The
selection logic chooses zero on reset, the incremented value when
enabled, or the old value when held. The register captures the selected
value on the rising clock edge and feeds it back for the next cycle.
[`counter_datapath.svg`](counter_datapath.svg) is the editable figure.
Compare it with the [RTL](../rtl/demo_counter.v) and the
[transition table](../spec/README.md).

## Physical layout

The [placement image](../pnr/runs/smoke/README.md) lives beside the
archived layout and timing reports. Its cell locations represent the
physical run, while the datapath diagram above explains signal flow.
To generate metal-layer views from the archived DEF, use the commands
in the [run notes](../pnr/runs/smoke/README.md).
