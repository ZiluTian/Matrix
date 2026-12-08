# Metal-layer routing images

[`metal_all.png`](metal_all.png) shows M1–M9 in one grid.
`metal_M1.png` through `metal_M7.png` show each populated metal layer
with an 8 × 8 µm detail view. A via is marked on both metal layers it
connects; M8 and M9 have no routed shapes in the v2 DEF.

## Generate and verify

From the repository root in WSL, after `git lfs pull` and with Matplotlib:

```bash
python3 tools/def_layer_images.py pnr/runs/v2/6_final.def pnr/images/layers
```

The grid should report 215,617 via instances; M2 should report 64,395
segments, 23,297 rectangles, and 171,919 via landings. Compare all panels
with the [layer counts and roles](../../README.md#43-per-metal-layer-views).
