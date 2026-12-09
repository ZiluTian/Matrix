# TPU logical floorplan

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
