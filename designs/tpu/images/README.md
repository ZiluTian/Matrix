# TPU figures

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

![Placed TPU standard cells inside the ASAP7 die before clock-tree synthesis and routing](physical_placement.png)

This image was rendered from the TPU's `3_place.odb` after detailed
placement. The outer frame is the die; the cells are inside the core.
The 4 × 4 grid above describes data flow, while the placer can put
each cell's logic wherever it fits. No individual array-cell
placement regions were assigned.

To reproduce it from the repository root in WSL, run
`bash tools/run_synth.sh --design tpu place`, then follow the
[shared rendering command](../../../tools/README.md#render-a-physical-floorplan)
with `tpu` in place of `counter`. Use `git lfs pull` to retrieve the
archived PNG.
