# Warp4 figures

[`warp4_tile.svg`](warp4_tile.svg) is the logical floorplan used in the
[design overview](../README.md) and [beginner's guide](../BEGINNERS_GUIDE.md).
Read it from the instruction interface through the shared PC and decoder
to the four lane boxes. Each lane owns registers and an ALU; all four
access the same scratchpad through a one-lane-at-a-time port. The host
can use that scratchpad while the warp is idle.

The SVG is the editable source for this diagram. Open it in a browser
to verify the labels against `u_warp`, `u_decode`, and `lanes` in the
[RTL](../rtl/README.md). The boxes show hierarchy and data flow; their
sizes and locations do not represent silicon area or placement.
The [physical-design guide](../pnr/README.md) explains how to render
routed metal layers from a completed DEF.
