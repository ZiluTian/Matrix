# Physical layout images

Most images here are **top-down views of the same VerCore core**.
The clock-tree timing diagram is the exception: its vertical axis is
time. Colors are local to each image; a red line in the timing path and
a red tile in the IR-drop map mean different things.

## Find where cells were placed

Start with [`final_placement.webp.png`](final_placement.webp.png).
The outside frame is the die boundary; packed rows of small gray
rectangles inside it are standard cells. Colored triangles at the
edge mark top-level pins. Wiring is hidden in this view so you can
see the rows and placement density.

![Stage-colored placed instances](floorplan_stages.png)

In [`floorplan_stages.png`](floorplan_stages.png), a dot is a placed
instance, and x/y coordinates are in µm. Use the upper-right legend:
teal points on the left identify register-file instances, and red
points on the right identify recognizable multiplier instances.
The labels mark the centers of groups, not block boundaries. Gray
instances could not be assigned to a stage by name after synthesis
flattened the design. The dot counts therefore cannot be compared
directly with the [hierarchical module area chart](../../images/README.md#logical-floorplan-compare-module-areas).

## Find wires and routing pressure

| Image | Where to look |
| --- | --- |
| [`final_all.webp.png`](final_all.webp.png) | Overall layout with cells and wiring overlaid. The repeated thick cyan horizontal lines crossing the die are power straps; fine red, green, and other lines show the dense wiring beneath and around them. |
| [`final_routing.webp.png`](final_routing.webp.png) | Shows the maze of routed tracks leading from edge pins to cells. Lines drawn on top of one another can be on different metal layers. Use the [one-layer-at-a-time views](layers/README.md) to see wires and vias separately. |
| [`final_congestion.webp.png`](final_congestion.webp.png) | Each grid bin shows local competition for routing tracks. Compare warmer red/orange bins with cooler green/blue bins to locate relative hot spots. A hot spot identifies routing pressure; it is not a DRC marker or proof of failed routing. |
| [`final_resizer.webp.png`](final_resizer.webp.png) | Colored cell outlines highlight locations affected by OpenROAD's optimization, against the gray placement. Look for clusters near the boundary and isolated cells inside. Use the flow log to check the operations performed; the colors do not give timing slack. |

## Trace the clock and worst timing path

| Image | How to read it |
| --- | --- |
| [`cts_core_clock.webp.png`](cts_core_clock.webp.png) | Follow the top clock root down through successive branch levels to the endpoints. The left axis shows arrival time in picoseconds, increasing downward; horizontal spacing separates branches of the tree and does not represent die position. Endpoint heights illustrate variation in clock arrival. |
| [`cts_default_core_clock_layout.webp.png`](cts_default_core_clock_layout.webp.png) | View those branches in physical space. Follow the trunk from the edge clock pin to the colored subnetworks that distribute the clock across the core. Branch colors distinguish groups, rather than encoding delay. |
| [`final_clocks.webp.png`](final_clocks.webp.png) | Shows the clock nets over the final layout. Compare their routes and endpoints with the CTS layout above; use the timing report to read clock skew. |
| [`final_worst_path.webp.png`](final_worst_path.webp.png) | Follow the red **Signal** path from launch to capture, concentrated on the right. Cyan **Launch** and green **Capture** highlight the associated clock paths; **Inst** and **Term** are a cell instance and a terminal. Use the [v2 finish report](../runs/v2/6_finish.rpt) for the endpoint names and −180.20 ps setup slack. Physical line length alone does not determine delay. |

## Read the power-rail heatmap

[`final_ir_drop.webp.png`](final_ir_drop.webp.png) shows estimated
voltage deviation across the power grid. Use the color key at the
upper right: blue is near 0 mV, and red is near the displayed maximum
of 4.554 mV. Large squares are visualization bins, not individual
power straps or cells. The [v2 log](../runs/v2/vercore_flow_v2.log)
reports separate worst values for VDD (3.96 mV, 0.51%) and VSS
(4.55 mV, 0.59%). This is static rail analysis; the map is not a
temperature plot or a measurement from fabricated silicon.

## Generate and verify

After the [full ORFS run](../README.md#step-2--run-the-flow), copy
the OpenROAD images from
`/root/ORFS-may/flow/reports/asap7/vercore/base/`. From the VerCore design directory in WSL, with Git LFS artifacts present, regenerate the stage map:

```bash
python3 tools/floorplan_stages.py pnr/runs/v2/6_final.def \
  pnr/images/floorplan_stages.png
```

Compare the stage-map die boundary with `DIEAREA` in that DEF.
Check the worst-path slack against the [v2 finish report](../runs/v2/6_finish.rpt)
and the rail-map scale against the [v2 flow log](../runs/v2/vercore_flow_v2.log).
