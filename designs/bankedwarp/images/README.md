# BankedWarp figures

## Microarchitecture diagram

![BankedWarp microarchitecture](microarchitecture.svg)

[`microarchitecture.svg`](microarchitecture.svg) is the block diagram
embedded in [MICROARCH.md](../MICROARCH.md): the two coalescing warp
cores, the three grant arbiters, the four banks with their warp-read,
store, and host ports, and the host's direct-decode read path that
closed the v1 timing violations. The logical floorplan below is the
layout-oriented view.

## Logical floorplan

![BankedWarp logical floorplan](bankedwarp_tile.svg)

Read the diagram from top to bottom:

1. Each instruction port feeds its own four-lane warp. The warp keeps
   its own PC, active mask, and branch state.
2. Each coalescer groups that warp's pending addresses by 16-byte line.
   A line with four distinct word addresses can use all four banks.
3. The independent compute, load, and store arbiters choose at most
   one warp for each kind of work. A warp requests only one kind at a
   time. The load grant selects the read row and the store grant
   selects the write row, allowing different warps to read and write
   the shared scratchpad on the same edge.

[`bankedwarp_tile.svg`](bankedwarp_tile.svg) is the editable drawing.
The boxes show RTL organization; their sizes and positions are
illustrative. Match them to
[`banked_warp_tile.v`](../rtl/banked_warp_tile.v) and
[`coalesce_line.v`](../rtl/coalesce_line.v).

## Physical floorplan

The [measured area table](placement_areas.csv) lists the cell counts
and areas exported from the pre-route database.

![BankedWarp physical placement with area labels for warp cores, shared banks, and issue arbiters](physical_floorplan.png)

The areas come from the pre-route `3_place.odb` of the ASAP7 flow.
Blue and green identify cells whose retained names place them under
`warps[0]` and `warps[1]`, purple marks `banks[...]`, and red marks
the `arbitration[...]` issue state. The gray group holds cells whose
hierarchy names were flattened during synthesis, so they cannot be
assigned reliably. Positions are actual placer output; no region was
reserved for a warp or a bank. The dashed line is the core boundary.

Use the [shared placement command](../../../tools/README.md#color-placement-by-logic-block)
with `profile=bankedwarp`, `stage=3_place`, and `label=pre-route`.
The [uncolored placement](physical_placement.png) shows the same
database without grouping. CTS and routing have not run at this
stage, so there is no clock-tree group yet.

## Memory waveform

![BankedWarp memory waveform: concurrent load and store, split-line coalescing, and four same-bank batches](bankedwarp_memory.svg)

[`bankedwarp_memory.vcd`](bankedwarp_memory.vcd) records the bank
transactions from the [self-checking simulation](../tb/README.md).
Expand `banked_warp_tb.memory` in GTKWave. Start with `clock`,
`load_grant`, `store_grant`, `load_bank_mask`, `store_bank_mask`,
`read_row`, `write_row`, and `warp0_pending`. Read grant, row, and bank
mask **just before** each rising edge. In the grants, bit 0 refers to
warp 0 and bit 1 to warp 1. In the bank masks, bit 0 is bank 0.

| Rising edge | What the VCD shows |
| --- | --- |
| 205 ns | Warp 0 loads and warp 1 stores at the same edge. Both bank masks are `1111` and both rows are 0. The testbench verifies the load sees the old words. |
| 435 ns | Both grants are active again. This time the read row is 0 and the write row is 1. |
| 695 and 705 ns | One load crosses a 16-byte line. The first batch uses bank mask `1000`, leaving warp 0's pending lane mask at `1110`. The second uses `0111`; the warp advances its PC from `0x08` to `0x0c`. |
| 1445–1475 ns | Four store grants alternate warp 1, warp 0, warp 1, warp 0 as their split-line stores finish. |
| 1735–1765 ns | A 16-byte stride uses bank 0 on four successive edges, reading rows 0 through 3. |

A grant identifies **which warp** uses a port. The bank mask identifies
**which banks** that batch uses. The pending-lane mask identifies
**which lanes** still need service for the warp instruction.

The archived trace
[`bankedwarp_memory.vcd`](bankedwarp_memory.vcd) is committed to this
repository as a regular file, so no download step is needed. To
regenerate it without changing the archive:

```bash
mkdir -p build
bash tools/run_sim.sh bankedwarp build/bankedwarp-wave.vvp +memory_vcd=build/bankedwarp_memory.vcd
gtkwave build/bankedwarp_memory.vcd
```

Expect `bankedwarp: PASS`. Without GTKWave, use
`python3 tools/visualization/vcd_changes.py build/bankedwarp_memory.vcd load_bank_mask 680000 710000`
to inspect the split-line batches. The trace uses picoseconds.
