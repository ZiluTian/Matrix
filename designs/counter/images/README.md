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

The [measured area table](placement_areas.csv) lists the cell counts
and areas exported from the post-route database.

![Counter physical placement colored by state, increment/control, and clock tree](physical_floorplan.png)

The groups are the eight state flip-flops, the clock tree, and the
remaining increment, enable, reset, and support cells. Each area's
number is the sum of its placed cell boxes in `6_final.odb`. Filler,
tap, and endcap cells are excluded. The 20 × 20 µm die includes the
space outside those boxes, so it is much larger than the cell total.
Use the [shared placement command](../../../tools/README.md#color-placement-by-logic-block)
with `profile=counter`, `stage=6_final`, and `label=post-route`.
The [ASAP7 run archive](../pnr/runs/smoke/README.md) contains the
uncolored placement view and timing reports.
To generate metal-layer views from the archived DEF, use the commands
in the [run notes](../pnr/runs/smoke/README.md).
