# Shared flow tools

Run the commands below in WSL from the repository root. The simulator
uses `iverilog` and `vvp`. Physical design uses OpenROAD Flow Scripts
(ORFS), Yosys, OpenROAD/OpenSTA, and KLayout for GDS export. The
[companion book](../COMPANION_BOOK.md#2-setting-the-stage-environment-and-tools)
records the pinned Ubuntu 24.04 setup used in this repository.
For background, see Ajayi et al., [*Toward an Open-Source Digital
Flow: First Learnings from the OpenROAD Project*](https://doi.org/10.1145/3316781.3326334),
DAC 2019.

The main entry points stay here: [`run_sim.sh`](run_sim.sh),
[`run_synth.sh`](run_synth.sh), and [`new_design.sh`](new_design.sh).
Supporting tools are grouped by purpose:

| Directory | Contents |
| --- | --- |
| [`install/`](install/) | Linux installers, tool builds, and the toolchain preflight. |
| [`benchmarks/`](benchmarks/) | Warp assembler and cycle profiler, the GPGPU-Sim reference, and ORFS run-time summaries. |
| [`visualization/`](visualization/) | Waveform inspection, placement maps, and DEF routing images. |
| [`verification/`](verification/) | Profile discovery and checks, Markdown links, equivalence, and GDS design-rule checks. |
| [`diagnostics/`](diagnostics/) | Compatibility probes for OpenROAD, Yosys, and package downloads. |

| Tool | Example | What to check |
| --- | --- | --- |
| [`new_design.sh`](new_design.sh) | `bash tools/new_design.sh my_accel` | Scaffolds `designs/my_accel/` from the counter template with placeholder RTL, a self-checking testbench, profile files, and floorplan grouping rules, then proves the placeholder with the simulation runner. |
| [`bootstrap.sh`](install/bootstrap.sh) | `bash tools/install/bootstrap.sh --check` | Reports the resolved Icarus, OpenROAD, Yosys, ORFS, and KLayout paths plus the fix for anything missing. `--sim` checks only simulation. |
| [`list_sim_designs.sh`](verification/list_sim_designs.sh) | `bash tools/verification/list_sim_designs.sh` | Prints every profile whose self-checking testbench runs with only Icarus. Profiles that need a cross-compiler or fixture opt out with `sim.requires-toolchain`. |
| [`run_sim.sh`](run_sim.sh) | `bash tools/run_sim.sh counter build/counter.vvp` | Builds the simulation from the profile's RTL and testbench, then runs it. `counter` prints `PASS`; append `--compile-only` to stop at the `.vvp`. Use `--rtl`, `--sim-f`, `--top`, `--define`, `--seed`, and `--timeout` to reuse a design with your own testbench. |
| [`run_synth.sh`](run_synth.sh) | `bash tools/run_synth.sh --design counter synth` | Runs synthesis. Look for `1_2_yosys.v`. Omit the target to run through GDS export; look for `6_final.gds` and `6_finish.rpt`. `--list` prints profiles with `config.mk`. |
| [`check_designs.sh`](verification/check_designs.sh) | `bash tools/verification/check_designs.sh` | Verifies the profile contract, source-list paths, SDC clock, worked example, and optional placement-group JSON for every design. |
| [`check_links.py`](verification/check_links.py) | `python3 tools/verification/check_links.py` | Resolves every repository-local Markdown link and heading anchor. |
| [`check_equiv.sh`](verification/check_equiv.sh) | `bash tools/verification/check_equiv.sh counter` | Proves RTL and a generic-gate Yosys netlist are equivalent (Counter lab). |
| [`render_placement.tcl`](visualization/render_placement.tcl) | See [render a physical floorplan](#render-a-physical-floorplan). | Reads a placed OpenROAD database and renders the die, core, and placed cells with routing hidden. |
| [`placement_geometry.tcl`](visualization/placement_geometry.tcl), [`plot_placement_blocks.py`](visualization/plot_placement_blocks.py) | See [color placement by logic block](#color-placement-by-logic-block). | Exports real cell boxes from OpenROAD and plots named logic groups with measured cell areas. |
| [`run_gds_drc.sh`](verification/run_gds_drc.sh) | `bash tools/verification/run_gds_drc.sh /root/ORFS-may/flow/results/asap7/counter/base/6_final.gds build/counter-drc` | Runs the ASAP7 deck in flat mode on the selected layout. Open the `.lyrdb` marker database and compare the item total with `6_drc_count.rpt`. |
| [`drc_summary.py`](verification/drc_summary.py) | `python3 tools/verification/drc_summary.py build/counter-drc/6_drc.lyrdb --top 10` | Ranks markers by KLayout category. Use it with the [Counter DRC triage lab](../designs/counter/pnr/DRC_LAB.md) instead of reading only the total. |
| [`def_layer_images.py`](visualization/def_layer_images.py) | `python3 tools/visualization/def_layer_images.py /root/ORFS-may/flow/results/asap7/counter/base/6_final.def build/counter-layers --title Counter` | Produces per-layer routing images and `metal_all.png`. Coordinates come from the DEF, and each via is drawn on both connected layers. |
| [`flow_stage_times.py`](benchmarks/flow_stage_times.py) | `python3 tools/benchmarks/flow_stage_times.py /root/ORFS-may/counter_flow.log` | Extracts the elapsed time of each ORFS stage and prints a `TOTAL` line. |
| [`vcd_list.py`](visualization/vcd_list.py), [`vcd_changes.py`](visualization/vcd_changes.py), [`vcd_slice.py`](visualization/vcd_slice.py) | `python3 tools/visualization/vcd_list.py build/test.vcd clk` | Inspect signal declarations and transitions, or extract a time window from a VCD. Windows use the input file's timestamp units; check its `$timescale`. |
| [`warp_asm.py`](benchmarks/warp_asm.py) | `python3 tools/benchmarks/warp_asm.py --self-test` | Assembles and disassembles the warp-tile ISA (RV32 subset plus `lane_id`/`set_mask`/`halt`/`join`). `--self-test` verifies every encoding against the golden words in the three testbench ROMs; `--target warp4` rejects branch/join words that fault on that tile. |
| [`sim_profile.py`](benchmarks/sim_profile.py) | `python3 tools/benchmarks/sim_profile.py build/warp2x4-profile.vcd --log build/warp2x4-profile.log` | Profiles a warp simulation from its VCD: cycles per instruction and PC (disassembled), lane utilization, fetch stalls, split-state timeline, grant arbitration, bank-mask and row usage. `--log` adds the ROM disassembly, PASS line, and a `$finish` cycle cross-check. |
| [`run_profile.sh`](benchmarks/run_profile.sh) | `bash tools/benchmarks/run_profile.sh warp2x4` | One command: simulate a warp tile with `+reference_rom` and a waveform trace, require the PASS line, then profile the trace. Supports warp4, warp2x4, and bankedwarp. |

The [design profile guide](../designs/README.md) describes the file lists
and Make configuration. ORFS outputs are grouped by platform, design
nickname, and variant. `ORFS_ROOT` and the tool environment variables
documented there let you select a different tool installation.
Use `make lint DESIGN=counter` with Verilator installed to inspect RTL
and testbench width diagnostics. This check is optional and separate
from the Icarus regressions.

## Assemble and profile warp programs

The three GPU profiles share one decoder (`designs/warp4/rtl/warp_decode.v`),
so one assembler covers all of them. `warp_asm.py` turns assembly text into
the exact 32-bit ROM words the testbenches fetch and back again; its
self-test is the contract check, verifying every mnemonic against golden
words copied from `warp4_tb.v`, `dual_warp_tb.v`, and `banked_warp_tb.v`:

```bash
python3 tools/benchmarks/warp_asm.py --self-test                 # encoding contract
python3 tools/benchmarks/warp_asm.py --disasm 0x00008663         # beq x1, x0, 12
python3 tools/benchmarks/warp_asm.py --target warp4 kernel.s     # reject faulting words
```

`run_profile.sh` simulates a warp tile with a waveform trace and profiles
it in one step. The profiler samples the trace on every clock edge and
reports cycles per executed instruction and per fetched PC (disassembled),
lane utilization and per-lane register writes (warp4), fetch-stall cycles
and the branch split-state timeline (warp2x4), and grant, bank-mask, and
row usage (bankedwarp). With `--log` it also disassembles the ROM rows the
testbench prints, echoes the PASS line, and cross-checks the sampled cycle
count against the `$finish` timestamp:

```bash
bash tools/benchmarks/run_profile.sh warp2x4     # or warp4, bankedwarp
python3 tools/benchmarks/sim_profile.py build/warp4-profile.vcd --json   # machine-readable
```

## Render a physical floorplan

Use a GUI-enabled OpenROAD build and `xvfb-run`. From the repository
root, this example renders the counter after detailed placement:

```bash
bash tools/run_synth.sh --design counter place
mkdir -p build
flow="${ORFS_ROOT:-/root/ORFS-may}/flow"
PLACEMENT_ODB="$flow/results/asap7/counter/base/3_place.odb" \
PLACEMENT_PNG=build/counter-physical-placement.png \
xvfb-run -a "${OPENROAD_EXE:-/usr/bin/openroad}" -no_init -exit tools/visualization/render_placement.tcl
```

The PNG shows placed standard cells inside the die. `3_place.odb`
is before clock-tree synthesis and routing; label the image accordingly.
To render final placement, use `6_final.odb` from a completed run.
Use the DEF layer renderer separately to show the wires.

### Color placement by logic block

From the repository root with OpenROAD and Python/Matplotlib:

```bash
profile=counter
stage=6_final
label=post-route
flow="${ORFS_ROOT:-/root/ORFS-may}/flow"
mkdir -p build
PLACEMENT_ODB="$flow/results/asap7/$profile/base/$stage.odb" \
PLACEMENT_TSV="build/$profile-placed-boxes.tsv" \
"${OPENROAD_EXE:-/usr/bin/openroad}" -no_init -exit tools/visualization/placement_geometry.tcl
python3 tools/visualization/plot_placement_blocks.py "$profile" "$label" \
    "build/$profile-placed-boxes.tsv" "build/$profile-physical-floorplan.png" \
    --csv "build/$profile-placement-areas.csv"
```

For a placement-stage image, use `stage=3_place` and `label=pre-route`.
The plot shows the actual die, dashed core boundary, and placed cell
boxes in µm. Each legend area sums the boxes in that group and excludes
filler, tap, and endcap cells. Grouping uses retained instance names
and, where appropriate, cell type. Flat synthesis can erase a cell's
logical ancestry; the renderer keeps such cells in a separate group.
`--csv` writes the same counts and areas for auditing.

Group rules live in `designs/<name>/placement_groups.json`:

```json
{
  "groups": [
    {"label": "Lane 0", "name": "lanes\\[0\\]", "master": ".*"},
    {"label": "Scratchpad", "name": "^scratchpad", "master": ".*"}
  ]
}
```

`name` and `master` are regular expressions matched against the retained
instance name and the standard-cell master. A new profile can describe
its own logic without editing the shared Python file; profiles without
the JSON use their legacy rules if available; otherwise anonymous logic
remains gray. For a different technology, set `--platform` in the renderer.

[`orfs_inputs.mk`](orfs_inputs.mk) adds synthesis dependencies for profile
files and headers to the pinned ORFS Makefile.

## Install or check the toolchain

On a Linux host without root or Docker, [`install_linux.sh`](install/install_linux.sh)
installs the whole pinned physical-design toolchain into a user-space prefix
(`~/.local/share/rtl-toolchain` by default): micromamba fetches a prebuilt
Yosys 0.71+ and the OpenROAD runtime libraries, the pinned OpenROAD deb is
extracted with `dpkg-deb -x` (no root), and ORFS is cloned at the pinned
commit. It writes an `env.sh` that sets `ORFS_ROOT`, `OPENROAD_EXE`,
`OPENSTA_EXE`, `YOSYS_EXE`, and the library paths that
[`run_synth.sh`](run_synth.sh) reads:

```bash
bash tools/install/install_linux.sh          # install everything (no sudo)
source ~/.local/share/rtl-toolchain/env.sh  # activate the toolchain
bash tools/install/bootstrap.sh --check     # confirm every tool resolves
bash tools/run_synth.sh --design counter    # RTL through GDS
```

`--sim` installs only the simulation toolchain; `--check` reports status without
installing. The `install_openroad.sh`, `build_yosys.sh`, and
`install_klayout.sh` scripts assume a root shell (WSL/container) and use
`apt-get`; `install_linux.sh` is the no-sudo, no-Docker equivalent.

Continuous integration (`.github/workflows/ci.yml`) discovers every
profile with a standalone testbench and simulates it, runs a VerCore smoke
program (the full regression needs GCC and Spike), checks the Pico-LLM RTL
paths and GPGPU-Sim references, verifies the warp assembler self-test and
profiles a warp2x4 run, validates Markdown links, and parses the
shell and Python tools. The [Makefile](../Makefile) wraps the common
commands. See [the per-design status table](../designs/STATUS.md) for what
each profile has actually been through.

Design-specific build and reference tools live with their design.
For Spike, CoreMark, and the VerCore diagram generators, see
[`designs/vercore/tools/`](../designs/vercore/tools/README.md).
For both warp profiles, [`gpgpu_sim/`](benchmarks/gpgpu_sim/README.md) translates
testbench ROMs to PTX for an independent functional comparison.
