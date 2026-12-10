# TPU figures

## Microarchitecture diagram

![TPU microarchitecture](microarchitecture.svg)

[`microarchitecture.svg`](microarchitecture.svg) is the block diagram
embedded in [MICROARCH.md](../MICROARCH.md): the skew delay registers,
the 4×4 output-stationary array with its east/south operand flows,
the beat/drain controller, and the result mux. The array figure below
zooms into the cells themselves.

## Logical floorplan

![Output-stationary 4-by-4 systolic array](tpu_array.svg)

Read across each row for `A` and down each column for `B`. The
blue horizontal paths move the `A` bytes right; the orange vertical
paths move the `B` bytes down. Each green cell holds the dot product
for one output coordinate in `C`. The input skew delays lane `n` by
`n` steps so that the right pair of operands reaches each cell together.

The highlighted cell `(3,0)` computes one output of the
[worked query projection](../example/README.md#3-trace-one-real-dot-product).
The figure shows logical connections in
[`tpu_tile.v`](../rtl/tpu_tile.v), not cell sizes or physical locations.
[`tpu_array.svg`](tpu_array.svg) is the editable source. See the
[physical-design guide](../pnr/README.md) for layout outputs.

## Physical floorplan

The [measured area table](placement_areas.csv) lists the cell counts
and areas exported from the post-route database.

![TPU physical placement after routing, showing measured areas for identifiable MAC rows and input skew registers](physical_floorplan.png)

This image was rendered from the TPU's `6_final.odb` after routing.
The outer frame is the die; the cells are inside the core.
The 4 × 4 grid above describes data flow, while the placer can put
each cell's logic wherever it fits. No individual array-cell
placement regions were assigned.

To reproduce it from the repository root in WSL, run
`bash tools/run_synth.sh --design tpu`, then follow the
[shared placement command](../../../tools/README.md#color-placement-by-logic-block)
with `profile=tpu`, `stage=6_final`, and `label=post-route`.
The MAC-row areas count the cells with those retained RTL names;
the gray group includes anonymous mapped arithmetic. The
[uncolored pre-route placement](physical_placement.png) shows the
earlier `3_place.odb` stage. The
[run archive](../pnr/runs/initial/README.md) contains the final layout
and timing reports. Use `git lfs pull` to retrieve the PNGs.
