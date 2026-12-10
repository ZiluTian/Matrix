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

The note at the bottom shows the result of the
[worked `BEQ` example](../example/README.md):
the branch arms write the constants `10` and `20`; the four lane
registers retain those values after the join.

[`warp2x4_tile.svg`](warp2x4_tile.svg) is the editable source. Compare
the two warp instances and arbiter against
[`dual_warp_tile.v`](../rtl/dual_warp_tile.v); the
[worked test](../tb/README.md) follows the masks and a stalled fetch.
The boxes show circuit organization. Their sizes and positions do
not represent cell area or a placed layout.

## Microarchitecture diagram

![Warp2x4 microarchitecture](microarchitecture.svg)

[`microarchitecture.svg`](microarchitecture.svg) is the block diagram
embedded in [MICROARCH.md](../MICROARCH.md): two warp cores with their
independent fetch channels, the round-robin issue arbiter between
them, and the shared scratchpad with the host port. The floorplan
above is the layout-oriented view; this diagram names the control
state each warp keeps for branch divergence.

## Physical floorplan

The [measured area table](placement_areas.csv) lists the cell counts
and areas exported from the pre-route database.

![Warp2x4 physical placement with area labels for both warps, scratchpad, and issue arbiter](physical_floorplan.png)

The areas come from the pre-route `3_place.odb` of the ASAP7 flow that
produced this figure; its title reads a 147.91 × 147.91 µm die. That
database was not archived, and the [archived run](../pnr/runs/initial/README.md)
separately measures a 149.849 × 149.849 µm die, so read the figure for
placement and the run archive for run metrics.
Blue marks cells under `warps[0]`, green under `warps[1]`, orange the
`scratchpad`, and purple the two `prefer_warp1` arbiter state cells.
Gray holds cells whose hierarchy names were flattened during synthesis,
so they cannot be assigned reliably. Positions are actual placer
output; the RTL does not reserve a region for each warp. The dashed
line is the core boundary. The measured groups total **8,930.64 µm²**
and exclude filler, tap, and endcap cells.

Use the [shared placement command](../../../tools/README.md#color-placement-by-logic-block)
with `profile=warp2x4`, `stage=3_place`, and `label=pre-route`.
The [uncolored placement](physical_placement.png) shows the same
database without grouping. CTS and routing have not run at this
stage, so there is no clock-tree group yet.

## SIMT waveform: branch split, join, and a waiting warp

![Warp2x4 waveform showing warp 1 finishing while warp 0 waits, then warp 0 reconverging](warp2x4_simt.svg)

Open [`warp2x4_simt.vcd`](warp2x4_simt.vcd) in GTKWave and expand
`dual_warp_tb.simt`. Start with `clock`, `fetch_wait`, `execute_grant`,
`completed`, both `warp*_pc` signals, and both `warp*_mask` signals.
For the two-bit buses, bit 0 refers to warp 0 and bit 1 to warp 1.
For each four-bit lane mask, bit 0 refers to lane 0. A grant takes
effect at the next rising edge; PC and mask changes appear after it.

| Time | What to look for |
| --- | --- |
| 95 ns | Warp 0 splits on `BEQ`: mask `0001` takes the path at PC `0x14`. Its fetch response is withheld at that address. |
| 105, 145, and 185 ns | While warp 0 waits, warp 1 takes its own branch with mask `0001`, switches to the deferred lanes (`1110`), and restores `1111` at its join. |
| 255 ns | Warp 1 finishes (`completed=10`) while `fetch_wait=01` still shows warp 0 waiting. |
| 295 and 335 ns | After fetch is released, warp 0 runs its deferred lanes (`1110`), then restores `1111` at PC `0x1c`. |

The illustrated window is from the first `BEQ` launch. Later in the
file, `faults` also shows the mismatched-join test. For the expected
lane data after the join, see the
[readback table](../example/README.md#4-reproduce-and-read-the-outputs).

From the repository root, `git lfs pull` retrieves the archived trace.
To regenerate it without changing the archive:

```bash
mkdir -p build
bash tools/run_sim.sh warp2x4 build/warp2x4-wave.vvp +simt_vcd=build/warp2x4_simt.vcd
gtkwave build/warp2x4_simt.vcd
```

Expect `warp2x4: PASS`. Without GTKWave,
`python3 tools/visualization/vcd_changes.py build/warp2x4_simt.vcd warp1_mask 90000 260000`
lists the mask changes. The VCD uses picoseconds; divide by 1,000
to convert to nanoseconds.
