# Warp2x4 architecture figure

![Warp2x4 logical floorplan](warp2x4_tile.svg)

Read the diagram in three steps:

1. **Fetch independently.** Each instruction port supplies words to
   its own warp. Holding one response does not stop the other port.
2. **Choose one warp to execute.** The round-robin arbiter reads the
   two execute requests and grants at most one. Each warp still has
   its own active mask, saved branch state, and four ALU/register lanes.
3. **Share the scratchpad.** The granted warp can use the one memory
   port. The host can initialize or inspect this memory while both
   warps are idle.

[`warp2x4_tile.svg`](warp2x4_tile.svg) is the editable source. Compare
the two warp instances and arbiter against
[`dual_warp_tile.v`](../rtl/dual_warp_tile.v); the
[worked test](../tb/README.md) follows the masks and a stalled fetch.
The boxes show circuit organization. Their sizes and positions do
not represent cell area or a placed layout.
