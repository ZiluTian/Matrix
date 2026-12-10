# BankedWarp: two warps with parallel, coalesced memory

BankedWarp keeps [Warp2x4](../warp2x4/README.md)'s two four-lane warps,
branch divergence, and reconvergence. It replaces the one-lane-at-a-time
memory port with four banks of **shared memory**: either warp can read
or write the same 128-byte scratchpad.

## Results at a glance

| Check | v1 (initial run) | v2 (current RTL) | Source |
| --- | --- | --- | --- |
| Setup / hold violations @ 2,000 ps | **17 setup**, 0 hold | **0 setup, 0 hold** | [`v1/6_finish.rpt`](pnr/runs/v1/6_finish.rpt), [`v2/6_finish.rpt`](pnr/runs/v2/6_finish.rpt) |
| Worst slack | −66.26 ps (TNS −776.70 ps), on `host_rdata_o` | +223.23 ps (TNS 0.00), on `load_banks_o` | same reports, `report_checks` sections |
| Minimum period / Fmax estimate | 2,066.26 ps; 483.97 MHz — target **missed** | 1,776.77 ps; **562.82 MHz** — target met | `report_clock_min_period` sections |
| Max-slew DRV | 178; worst 506.66 ps vs 320 ps limit | 262; worst 396.01 ps vs 320 ps limit | `report_check_types -violators` sections |
| Vectorless power | 39.4 mW | 51.7 mW | `6_report.json` in each run |
| Worst static IR (VDD) | 0.91 % | 0.91 % | flow-log IR reports |
| Functional gate | testbench PASS (re-verified on a rebuilt v1 host path) | testbench PASS | [`results/simulation.log.txt`](results/simulation.log.txt) |

Every violation in v1 sat on the unregistered host-readback output; the
warp core itself met timing. One function-preserving RTL change — giving
the host its own direct read of the bank array — removed all 17 setup
violations and raised the Fmax estimate from 483.97 MHz to 562.82 MHz.
The [archived run pair](pnr/runs/README.md) tells the whole story with
the report lines behind each number; [STATUS](../STATUS.md) rounds the
0.91 % IR figure to 0.9 %.

## A first tour: why one port is not enough

A single-port memory serves one 32-bit word per clock edge, so four
lanes reading four consecutive words would need four edges. Four banks
remove that limit: each bank owns one word per 16-byte line, and one
edge can serve a whole line. Trouble starts when two active lanes need
the *same bank* in *different lines* — a **conflict** — because one bank
has one port per row. The tile answers conflicts with separate batches,
called **replays**, and the coalescer packs each batch with as many
banks as the addresses allow. Loads and stores use different ports, so
one warp can read while the other writes on the same edge. The worked
example below follows one split-line load through its two batches.

Think of a **bank** as a small memory with its own read and write port.
Four consecutive 32-bit words go to four different banks. A
**coalescer** groups active lanes that address the same aligned
16-byte line so those banks can serve the lanes on the same clock edge.

![BankedWarp logical floorplan: two warps with separate coalescers, three grant paths, and four shared banks](images/bankedwarp_tile.svg)

See [how to read the logical floorplan](images/README.md#logical-floorplan);
the [microarchitecture page](MICROARCH.md) documents the grant
arbiters, coalescer, bank arrays, and the v2 host-port fix. The
[worked split-line load](example/README.md) follows four words
from host initialization through the two bank batches to host readback.

### Physical floorplan

![BankedWarp placement colored by named warp cores, shared-memory banks, and issue arbiters, with measured cell areas](images/physical_floorplan.png)

This is the pre-route `3_place.odb` of the ASAP7 flow, drawn at the
real cell coordinates on a 152.89 × 152.89 µm die (a placement-only
export; the archived full-flow runs place on 153.314 µm and 154.882 µm
dies, v1 and v2). Each warp's named
core cells occupy **1,741.17 µm²**, the shared banks **373.25 µm²**,
and the six issue-arbiter cells **1.27 µm²**. Cells whose names were
flattened during synthesis stay gray and are not assigned to a block.
The measured groups total **9,537.54 µm²**; filler, tap, and endcap
cells are excluded. See
[how the areas were measured](images/README.md#physical-floorplan).
The published physical example stops at placement.
The plotter reads [`placement_groups.json`](placement_groups.json) to
identify cores, coalescers, banks, and issue arbiters where names survive mapping.

| Four lane addresses (bytes) | What the tile does |
| --- | --- |
| `0, 4, 8, 12` | One batch: all four banks take part. Warp2x4 would use four execute grants for the same access. |
| `12, 16, 20, 24` | Two batches: address 12 first, then addresses 16–24 on the next load or store grant. |
| `0, 16, 32, 48` | Four batches: each address uses bank 0 in a different line. |
| `4, 4, 4, 4` | One bank: a load broadcasts its word to four lanes; a store uses the highest active lane's data. |

A warp's `LW` or `SW` stays in flight until all its active lanes are
served. A load from one warp and a store from the other can use the
banks on the same clock edge. When both access the same word on that
edge, the load sees the old word. Two loads or two stores share their
respective port and alternate when both request it.

The [memory waveform](images/README.md#memory-waveform) shows the actual grants, bank
masks, and replay cycles from the testbench.

## Files the runners read

The shared runners look directly in `designs/bankedwarp/` for the
profile entry files. The RTL list brings in the reused VerCore and
Warp4 modules alongside the new banked-memory RTL.

| File | What it contains and who uses it |
| --- | --- |
| [`rtl.f`](rtl.f) | The tile, coalescer, Warp4 control and decode logic, and VerCore's ALU and register file. Icarus and ORFS use this shared hardware list. |
| [`sim.f`](sim.f) | Header search paths and `tb/banked_warp_tb.v`. The simulation runner adds it so Icarus includes the testbench and can resolve the reused instruction headers. |
| [`sim.top`](sim.top) | `banked_warp_tb`, the entry module Icarus runs to drive the host and instruction interfaces and check the bank grants. |
| [`config.mk`](config.mk) | `run_synth.sh --design bankedwarp` passes these settings to ORFS: hardware top `banked_warp_tile`, ASAP7, `bankedwarp` output nickname, sources, floorplan, and timing file. |
| [`constraint.sdc`](constraint.sdc) | Timing constraints selected in `config.mk`: a 2,000 ps clock period and 200 ps input/output delays for the physical flow. |

## Run the worked test

From the repository root in WSL with Icarus Verilog:

```bash
bash tools/run_sim.sh bankedwarp build/bankedwarp.vvp
```

Expect `bankedwarp: PASS (coalescing, split lines, broadcast, overlap, masking, faults)`.
The [test walkthrough](tb/README.md) shows how to tell that the
parallel accesses really occurred. The [RTL guide](rtl/README.md)
explains bank addressing, grant timing, and the host port.

This uses the existing warp instruction encodings; no new instructions
are needed. The memory banks are on the tile and use local byte
addresses. There is no external memory controller, cache, or coherence
protocol in this profile. See the [ASAP7 flow](pnr/README.md) for the
synthesis and layout commands. The [archived P&R runs](pnr/runs/README.md)
record the full story: the initial run missed the 2,000 ps target on the
host-readback output (17 setup violations), and after a function-preserving
RTL fix the re-run meets it with 0 violations, worst slack +223.23 ps, and
an estimated Fmax of 562.82 MHz.
