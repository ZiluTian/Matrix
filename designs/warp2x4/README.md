# Warp2x4: two resident four-lane warps

Warp2x4 extends [Warp4](../warp4/README.md) to answer two questions:
**What if lanes in one warp disagree about a branch? What if one warp
is ready to run and the other is waiting?** There are two groups of
four lanes. Each group has its own instruction address (PC), active
mask, and lane registers. The tile grants one execute slot per clock
and shares a 128-byte scratchpad.

## Results at a glance

| Check | Result | Source |
| --- | --- | --- |
| RTL simulation | `warp2x4: PASS (divergence, join, independent issue, fault isolation)` | [recorded log](results/simulation.log.txt) |
| Extracted STA @ 2,000 ps | 0 setup / 0 hold violations; worst slack **+160.19 ps** (MET) | [6_finish.rpt](pnr/runs/initial/6_finish.rpt) |
| Frequency estimate | min period 1,839.81 ps; **543.54 MHz** | [6_finish.rpt](pnr/runs/initial/6_finish.rpt) |
| Slew / cap / fanout DRV | 0 violations each (0 slew) | [6_finish.rpt](pnr/runs/initial/6_finish.rpt) |
| Routing DRC | 0 router violations; no flat KLayout DRC run | [5_route_drc.rpt](pnr/runs/initial/5_route_drc.rpt) |
| Power / static IR | 67.9 mW vectorless; 1.4% worst (VSS 1.38%, VDD 1.22%) | [6_report.json](pnr/runs/initial/6_report.json), [flow log](pnr/runs/initial/warp2x4_flow.log) |
| Cell area | 9,054.53 µm² synthesized; 9,559.65 µm² placed stdcells | [synth_stat.txt](pnr/runs/initial/synth_stat.txt), [6_report.json](pnr/runs/initial/6_report.json) |
| Layout archive | text-only; GDS/DEF/SPEF not preserved, regenerate with the flow | [run notes](pnr/runs/initial/README.md) |

Every row agrees with the [Warp2x4 row of the status
ledger](../STATUS.md). The [physical-design guide](pnr/README.md)
explains how each number is read; the
[results page](results/README.md) holds the simulation logs.

## A first tour: disagreement inside one warp

When the lanes of a warp disagree about a branch, the hardware cannot
follow both paths at once. It executes the taken path with only the
taking lanes marked active, saves the other lanes' mask and program
counter, and then executes the saved path. The `join` instruction names
the address where the two paths become common again; when both paths
reach it, the saved mask is restored and every lane advances together.
This save-and-restore is **reconvergence**.

The second question is which warp runs when both want the single
execute slot. The round-robin arbiter alternates grants, so a warp that
is waiting for a slow instruction fetch does not block the other warp.
The [worked example](example/README.md) follows both ideas through a
real branch, and the [annotated waveform](images/README.md#simt-waveform-branch-split-join-and-a-waiting-warp)
shows the waiting warp's evidence.

![Warp2x4 logical floorplan: two fetch ports, two four-lane warps, one issue arbiter, and a shared scratchpad](images/warp2x4_tile.svg)

See [how to read the figure](images/README.md) and the
[worked example](example/README.md) behind the `x4`
values at the bottom. The
[microarchitecture page](MICROARCH.md) documents the arbiter, fetch
channels, scratchpad arbitration, and the synthesized resources.

### Physical floorplan

![Warp2x4 placement colored by two warp groups, scratchpad, and issue arbiter, with measured cell areas](images/physical_floorplan.png)

This view comes from the pre-route `3_place.odb` of the run that
produced the figure; its title line reads a **147.91 × 147.91 µm** die.
That database was not archived, and the [archived initial
run](pnr/runs/initial/README.md) separately measures a
**149.849 × 149.849 µm** die, so read the figure for placement and
group areas and the run archive for run metrics. The cells under each
warp name total
**1,740.33 µm²**, the shared scratchpad **373.25 µm²**, and the two
round-robin arbiter state cells **0.42 µm²**. Cells whose hierarchy
names were flattened during synthesis stay gray and are not assigned
to a warp. The measured groups total **8,930.64 µm²**; filler, tap,
and endcap cells are excluded. See
[how the areas were measured](images/README.md#physical-floorplan).
The published physical example stops at placement.
The plotter reads [`placement_groups.json`](placement_groups.json) to
identify the two warps, scratchpad, and arbiter state.

## Worked example: follow one branch

Start with [`example/`](example/README.md) to step through the real
testbench program. Only lane 0 has a zero byte offset, so it takes
`BEQ` and executes `addi x4,x0,10`. Lanes 1–3 execute
`addi x4,x0,20`. After `join`, all four lanes execute the same store
instruction and write `[10, 20, 20, 20]` to separate addresses. This
return to a shared instruction is **reconvergence**.

## What the other warp does

The round-robin arbiter alternates when both warps are ready. In the
same test, warp 0 waits for its first taken-path instruction. Warp 1
runs its own copy of the branch example and finishes while warp 0
waits. The [SIMT waveform](images/README.md#simt-waveform-branch-split-join-and-a-waiting-warp)
shows both lane masks and warp 1's grants during that wait.

One load or store visits four lane slots, and the other warp can
execute between slots. [BankedWarp](../bankedwarp/README.md) keeps the
two warps and adds parallel accesses to a four-bank scratchpad.

## RISC-V and GPU instructions

The tile inherits Warp4's RV32 integer ALU instructions, `LUI`, `LW`,
and `SW`. It adds standard RV32 `BEQ` and `BNE`; the warp evaluates the
comparison independently in each active lane. The SIMT controls use
RISC-V's reserved `custom-0` opcode (`0x0b`): Warp4's `lane_id`,
`set_mask`, and `halt`, plus Warp2x4's `join`. See the
[encoding and interface guide](rtl/README.md).

This is a SIMT extension of an RV32 subset. The custom encodings are
specific to this repository. The [GPGPU-Sim adapter](../../tools/benchmarks/gpgpu_sim/README.md)
translates the ROM words into PTX and compares the final lane values.
The [tutorial](../../tools/benchmarks/gpgpu_sim/TUTORIAL.md#3-follow-a-branch-from-risc-v-to-ptx)
traces the divergent `BEQ` and both `join` instructions through that
translation.

## Files the runners read

The shared runners look directly in `designs/warp2x4/` for the
profile entry files. The file lists identify the local and reused
sources; the hardware and simulation start at different modules.

| File | What it contains and who uses it |
| --- | --- |
| [`rtl.f`](rtl.f) | The `dual_warp_tile` wrapper, the Warp4 core and decoder, and VerCore's ALU and register file. Icarus and ORFS use the same hardware list. |
| [`sim.f`](sim.f) | The Warp4 and VerCore header directories and `tb/dual_warp_tb.v`. The Icarus runner adds this list to include the program ROM and assertions. |
| [`sim.top`](sim.top) | `dual_warp_tb`, the module passed to Icarus as the starting point for the test. |
| [`config.mk`](config.mk) | `run_synth.sh --design warp2x4` uses this ORFS configuration to select `dual_warp_tile`, ASAP7, and the `warp2x4` output nickname. It also supplies the RTL, header paths, floorplan, and timing file. |
| [`constraint.sdc`](constraint.sdc) | The 2,000 ps clock period and 200 ps input/output delays used by ORFS for timing analysis. |

## Verify and build

From the repository root in WSL, with Icarus:

```bash
bash tools/run_sim.sh warp2x4 build/warp2x4.vvp
```

Look for `warp 1 finished with warp 0 stalled` and then `warp2x4: PASS`.
The [recorded outputs](results/README.md) archive this regression and
the profiler run. The [worked example](example/README.md#4-reproduce-and-read-the-outputs)
shows the ROM, register values, waveform, and host readback. The
[RTL guide](rtl/README.md) links to the scheduler and explains the
ports and branch encoding.

With the [physical-design tools](../../tools/README.md) installed:

```bash
bash tools/run_synth.sh --design warp2x4 synth
```

The shared ORFS runner maps `dual_warp_tile` to ASAP7 with a 2,000 ps clock
target. Synthesis writes `1_2_yosys.v` in
`/root/ORFS-may/flow/results/asap7/warp2x4/base/` by default. Omit `synth`
to run through GDS. Check `6_finish.rpt` in the corresponding `reports/`
tree for achieved timing; the [physical-design guide](pnr/README.md)
walks the flow configuration, the archived
[initial run](pnr/runs/initial/README.md), and the timing diagnosis.
Both warp datapaths are instantiated in RTL; they share issue bandwidth
and scratchpad, with no dedicated placement regions.
