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

## Physical floorplan

![Counter standard-cell placement on the 20 by 20 micron ASAP7 die](../pnr/runs/smoke/final_placement.webp.png)

The [ASAP7 run archive](../pnr/runs/smoke/README.md) includes this
final OpenROAD placement view and its timing reports. The small
outlines inside the die are placed cells; wires are hidden.
To generate metal-layer views from the archived DEF, use the commands
in the [run notes](../pnr/runs/smoke/README.md).
