# Warp4 figures

## Microarchitecture diagram

![Warp4 microarchitecture](microarchitecture.svg)

[`microarchitecture.svg`](microarchitecture.svg) is the block diagram
embedded in [MICROARCH.md](../MICROARCH.md): the control FSM on top,
the shared decoder and four lanes in the middle, and the scratchpad
with its host port at the bottom. The logical floorplan below is the
layout-oriented view of the same tile.

## Logical floorplan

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

## Physical floorplan

The [measured area table](placement_areas.csv) lists the cell counts
and areas exported from the post-route database.

![Warp4 physical placement with area labels for named lanes, control, and scratchpad](physical_floorplan.png)

The areas come from the [initial ASAP7 run](../pnr/runs/initial/README.md)
and its `6_final.odb`. Lane colors identify cells whose retained
names include the lane instance. They show up across the die;
no lane regions were reserved. The gray cells lack a reliable
lane or scratchpad label after mapping. Use the
[shared placement command](../../../tools/README.md#color-placement-by-logic-block)
with `profile=warp4`, `stage=6_final`, and `label=post-route`.

## SIMT in a simulation waveform

![Warp4 SIMT waveform: the shared ADD writes four lane registers at once with mask 1111 and leaves lane 2 unchanged with mask 1011](warp4_simt.svg)

Open [`warp4_simt.vcd`](warp4_simt.vcd) in GTKWave to explore the full
trace. VCD stands for **Value Change Dump**; it records signal values
and when they change. The illustration above zooms in on the two
executions of `add x4,x2,x3` in the [vector-add example](../example/README.md).

In GTKWave, expand `warp4_tb.simt` and add `clock`, `pc`, `instruction`,
`active_mask`, `add_execute`, `lane_write`, and the four `lane*_x4`
signals. Use hexadecimal for the PC, instruction, and registers, and
binary for the masks. All four lanes share PC `0x18` and instruction
word `0x00310233`. Read the write-enable bus just **before** the
rising edge; the register signals update at that edge.

| Launch | `add_execute` high | Rising edge that writes `x4` | `lane_write` just before the edge | `x4` after the edge, lanes 0–3 (hex) |
| --- | --- | --- | --- | --- |
| All lanes active | 485–495 ns | 495 ns | `1111` | `0e`, `01`, `2a`, `80000000` |
| Lane 2 masked | 1245–1255 ns | 1255 ns | `1011` | `0e`, `01`, `07`, `80000000` |

Every lane starts this addition with `x4=7`. In the second launch, the
third write-enable bit from the right is zero, so lane 2 keeps `7`
while its neighbors write their results on the same edge.

From the repository root, `git lfs pull` retrieves the archived VCD.
To generate a fresh trace without changing the archive:

```bash
mkdir -p build
bash tools/run_sim.sh warp4 build/warp4-simt.vvp +simt_vcd=build/warp4_simt.vcd
gtkwave build/warp4_simt.vcd
```

Expect the usual `warp4: PASS`. Without GTKWave, use
`python3 tools/visualization/vcd_changes.py build/warp4_simt.vcd add_execute 0 2000000`
to find the two pulses. This VCD uses picosecond timestamps, so
`485000` in the command's output means `485 ns`.
