# Physical layout images

`final_*.webp.png` shows placement, routing, congestion, clock nets,
timing repair, the worst path, and rail drop. `cts_*.webp.png` shows
the clock tree. [`floorplan_stages.png`](floorplan_stages.png) colors
placed instances by recognizable RTL name. [`layers/`](layers/README.md)
splits the DEF routing by metal layer.

## Generate and verify

After the [full ORFS run](../README.md#step-2--run-the-flow), copy
the OpenROAD images from
`/root/ORFS-may/flow/reports/asap7/vercore/base/`. From the repository
root in WSL, with Git LFS artifacts present, regenerate the stage map:

```bash
python3 tools/floorplan_stages.py pnr/runs/v2/6_final.def \
  pnr/images/floorplan_stages.png
```

Compare the stage-map die boundary with `DIEAREA` in that DEF. Check
the final worst-path and IR-drop images against the
[v2 finish report](../runs/v2/6_finish.rpt): −180.20 ps setup slack
and 0.51–0.59% reported IR drop. See the
[image catalog](../README.md#4-the-layout-images-images) for each render.
