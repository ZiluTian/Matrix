# Metal-layer routing images

[`metal_all.png`](metal_all.png) shows M1–M9 in one grid.
`metal_M1.png` through `metal_M7.png` show each populated metal layer
with an 8 × 8 µm detail view. A via is marked on both metal layers it
connects; M8 and M9 have no routed shapes in the v2 DEF.

## Read the layer grid and the via insets

![ASAP7 metal-layer overview](metal_all.png)

1. Read M1 first (closest to the cells), then work up to M9. Each panel
   uses the same x/y coordinates in µm. M2 and M3 look dense because
   most short signal routes use these layers. Compare the mainly
   horizontal M2 segments with the mainly vertical M3 segments. The
   long vertical M5 and horizontal M6 lines include power straps.
2. Colored lines are wire segments drawn as centerlines. Filled
   colored shapes are DEF rectangles. Pale dots are via locations:
   a `VIA23` at one x/y position appears on both M2 and M3 because it
   connects them. A wire crossing in the top-down drawing does not by
   itself imply a connection.
3. Open [M2](metal_M2.png) for the 8 × 8 µm inset. Its white squares
   mark via landings and green strokes show nearby M2 wiring. The
   marker size is chosen for legibility; use the DEF or GDS for
   dimensions. The title counts line segments, rectangles, and via
   landings, not unique nets. For unique rendered via instances, use
   the grid header rather than summing the per-panel counts.

## Generate and verify

From the VerCore design directory in WSL, after `git lfs pull` and with Matplotlib:

```bash
python3 ../../tools/visualization/def_layer_images.py pnr/runs/v2/6_final.def pnr/images/layers
```

The grid should report 215,617 via instances; M2 should report 64,395
segments, 23,297 rectangles, and 171,919 via landings. Compare all panels
with the [layer counts and roles](../../README.md#43-per-metal-layer-views).
