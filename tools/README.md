# Shared flow tools

Run the commands below in WSL from the repository root. The simulator
uses `iverilog` and `vvp`. Physical design uses OpenROAD Flow Scripts
(ORFS), Yosys, OpenROAD/OpenSTA, and KLayout for GDS export. The
[book's Environment and tools section](../MATRIX_BOOK.md#environment-and-tools)
records the pinned Ubuntu 24.04 setup used in this repository.
For background, see Ajayi et al., [*Toward an Open-Source Digital
Flow: First Learnings from the OpenROAD Project*](https://doi.org/10.1145/3316781.3326334),
DAC 2019.

- [Run or scaffold a design](#run-or-scaffold-a-design)
- [Install or check the toolchain](#install-or-check-the-toolchain)
- [Benchmark and profile](#benchmark-and-profile)
- [Visualize waveforms and layout](#visualize-waveforms-and-layout)
- [Verify a design](#verify-a-design)
- [Diagnose toolchain issues](#diagnose-toolchain-issues)

## Run or scaffold a design

Three entry points live directly under `tools/`:

- [`run_sim.sh`](run_sim.sh) compiles a profile's RTL and runs its
  testbench. Counter prints `PASS`; add `--compile-only` to stop at the
  `.vvp` file. See the [profile guide](../designs/README.md#reuse-a-design-with-your-own-testbench)
  for testbench overrides.
- [`run_synth.sh`](run_synth.sh) runs the ORFS flow. Use `synth` to produce
  `1_2_yosys.v`, or omit the stage to run through GDS and `6_finish.rpt`.
  [`orfs_inputs.mk`](orfs_inputs.mk) tells ORFS which profile files and
  headers can trigger a rebuild.
- [`new_design.sh`](new_design.sh) creates a profile from the Counter
  template and runs its placeholder testbench when Icarus is installed.

```bash
bash tools/run_sim.sh counter build/counter.vvp
bash tools/run_synth.sh --design counter synth
bash tools/new_design.sh my_accel
```

The [profile guide](../designs/README.md) explains source lists, ORFS
output paths, and tool overrides. The [Makefile](../Makefile) wraps the
common commands.

## Install or check the toolchain

Use [`install/`](install/) to set up or inspect a toolchain.
[`bootstrap.sh`](install/bootstrap.sh) reports the resolved tools and
versions without installing anything. Use `--sim` for the simulation-only
check.

On Linux without root or Docker, [`install_linux.sh`](install/install_linux.sh)
installs the pinned flow in `~/.local/share/rtl-toolchain` by default.
Source its `env.sh` in each shell where you use the toolchain:

```bash
bash tools/install/install_linux.sh
source ~/.local/share/rtl-toolchain/env.sh
bash tools/install/bootstrap.sh --check
```

With `install_linux.sh`, `--sim` installs only the simulation toolchain,
`--prefix DIR` chooses another location, and `--check` reports status
without installing.

What it installs, under the hood: it fetches
[micromamba](https://mamba.readthedocs.io/), a single static binary, and
uses it to pull a prebuilt Yosys and the OpenROAD runtime libraries from
conda-forge; downloads the pinned OpenROAD deb from VaultLink and extracts
it with `dpkg-deb -x` — no root needed, because the deb already bundles its
OR-Tools and absl libraries; clones ORFS at the pinned commit; and writes an
`env.sh` that exports `ORFS_ROOT`, the tool paths, and the
`LD_LIBRARY_PATH`/`LD_PRELOAD` the extracted OpenROAD needs.

Two hard-won environment lessons from the original reproduction host,
recorded because they cost real debugging time:

- **PowerShell mangles complex shell logic.** `$(...)`, nested quotes, and
  `$_` get eaten or reinterpreted on the way through. The rule adopted: any
  non-trivial logic lives in a shell script under `tools/` and is invoked
  through WSL; one-liners stay trivial.
- **WSL `/tmp` is not durable** across separate `wsl` invocations in this
  setup; anything that must survive between steps goes into the repo tree or
  a named path like `/root/...`.

For the older WSL setup, run the component scripts from an Ubuntu 24.04
root shell. [`install_openroad.sh`](install/install_openroad.sh) installs
the prebuilt OpenROAD package and distribution Yosys.
[`build_yosys.sh`](install/build_yosys.sh) builds the Tcl-enabled Yosys
used by the pinned ORFS flow. [`install_klayout.sh`](install/install_klayout.sh)
installs the KLayout Python module for GDS export.

```bash
bash tools/install/install_openroad.sh
bash tools/install/build_yosys.sh
bash tools/install/install_klayout.sh
```

## Benchmark and profile

The [`benchmarks/`](benchmarks/) tools inspect warp execution, compare
RTL results against a reference, and summarize ORFS run times.

### Assemble and profile warp programs

The three GPU profiles share one decoder (`designs/warp4/rtl/warp_decode.v`),
so one assembler covers all of them. [`warp_asm.py`](benchmarks/warp_asm.py)
converts between assembly text and the 32-bit ROM words the testbenches
fetch. Its self-test checks known encodings from `warp4_tb.v`,
`dual_warp_tb.v`, and `banked_warp_tb.v`:

```bash
python3 tools/benchmarks/warp_asm.py --self-test                 # encoding contract
python3 tools/benchmarks/warp_asm.py --disasm 0x00008663         # beq x1, x0, 12
python3 tools/benchmarks/warp_asm.py --target warp4 kernel.s     # reject faulting words
```

[`run_profile.sh`](benchmarks/run_profile.sh) simulates a warp tile with
ROM logging and a waveform trace, then runs
[`sim_profile.py`](benchmarks/sim_profile.py). The profiler samples the trace
on clock edges and reports cycles per instruction word and fetched PC,
lane utilization and per-lane register writes (warp4), fetch-stall cycles
and the branch split-state timeline (warp2x4), and grant, bank-mask, and
row usage (bankedwarp). With `--log` it also disassembles the ROM rows the
testbench prints, echoes the PASS line, and cross-checks the sampled cycle
count against the `$finish` timestamp:

```bash
bash tools/benchmarks/run_profile.sh warp2x4     # or warp4, bankedwarp
python3 tools/benchmarks/sim_profile.py build/warp2x4-profile.vcd --json
```

### Compare warp outputs against GPGPU-Sim

[`translate.py`](benchmarks/gpgpu_sim/translate.py) lowers the ROM words
in RTL logs to inline PTX. [`compare.py`](benchmarks/gpgpu_sim/compare.py)
checks lane outputs against the recorded reference or a new simulator log.
After sourcing GPGPU-Sim's environment, [`run.sh`](benchmarks/gpgpu_sim/run.sh)
runs the complete comparison. The [GPGPU-Sim tutorial](benchmarks/gpgpu_sim/TUTORIAL.md)
starts with an offline comparison using only Icarus and Python, then
shows the CUDA setup for a live run.

### Summarize physical-flow run time

[`flow_stage_times.py`](benchmarks/flow_stage_times.py) reads an ORFS log
and prints elapsed time per stage and a `TOTAL` line:

```bash
python3 tools/benchmarks/flow_stage_times.py designs/vercore/pnr/runs/v2/vercore_flow_v2.log
```

## Visualize waveforms and layout

Use [`visualization/`](visualization/) to inspect a simulation trace,
render standard-cell placement, or see routing by metal layer.

### Inspect a VCD waveform

[`vcd_list.py`](visualization/vcd_list.py) lists signal paths,
[`vcd_changes.py`](visualization/vcd_changes.py) counts value records for
matching signals in a time window, and [`vcd_slice.py`](visualization/vcd_slice.py)
extracts that window into a new VCD for a waveform viewer. The archived
Warp2x4 trace uses picoseconds:

```bash
vcd=designs/warp2x4/images/warp2x4_simt.vcd
mkdir -p build
python3 tools/visualization/vcd_list.py "$vcd" fetch_wait
python3 tools/visualization/vcd_changes.py "$vcd" fetch_wait 95000 335000
python3 tools/visualization/vcd_slice.py "$vcd" build/warp2x4-window.vcd 95000 335000
```

### Render a physical floorplan

[`render_placement.tcl`](visualization/render_placement.tcl) reads an OpenROAD
database and renders the die, core, and cells with routing hidden. This
Counter example uses a GUI-enabled OpenROAD build and `xvfb-run`:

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

#### Color placement by logic block

[`placement_geometry.tcl`](visualization/placement_geometry.tcl) exports
cell boxes from OpenROAD. [`plot_placement_blocks.py`](visualization/plot_placement_blocks.py)
colors them by logic group and optionally writes area totals to CSV.
Use OpenROAD and Python with Matplotlib:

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

### Draw routing by metal layer

[`def_layer_images.py`](visualization/def_layer_images.py) reads a routed
DEF and produces per-layer PNGs plus `metal_all.png`. It draws each via
on both connected layers:

```bash
python3 tools/visualization/def_layer_images.py \
  designs/counter/pnr/runs/smoke/6_final.def build/counter-layers --title Counter
```

## Verify a design

The [`verification/`](verification/) tools cover profile structure,
logic equivalence, and layout rules.

### Check profiles, documentation, and RTL

- [`check_designs.sh`](verification/check_designs.sh) checks source lists,
  clock constraints, worked examples, and figures.
- [`check_links.py`](verification/check_links.py) checks local Markdown
  links and anchors.
- [`list_sim_designs.sh`](verification/list_sim_designs.sh) lists the
  profiles that can run their default testbench without a separate
  toolchain or stimulus fixture. A `sim.requires-toolchain` marker opts out.
- [`check_equiv.sh`](verification/check_equiv.sh) compares RTL with a
  generic-gate netlist. The [Counter equivalence lab](../designs/counter/example/gate-level.md)
  explains the proof and where to find its log.

```bash
make check                                  # profiles, links, and script syntax
bash tools/verification/list_sim_designs.sh
make equiv DESIGN=counter                   # requires Yosys
make lint DESIGN=counter                    # optional; requires Verilator
```

The [CI workflow](../.github/workflows/ci.yml) checks profiles, links, and
Counter equivalence alongside the RTL and reference regressions. See the
[per-design status table](../designs/STATUS.md)
for the evidence available for each profile.

### Check GDS layout rules

[`run_gds_drc.sh`](verification/run_gds_drc.sh) runs the ASAP7 KLayout
deck in flat mode and writes a marker database and count.
[`drc_summary.py`](verification/drc_summary.py) ranks marker categories.
The first command uses the archived Counter database; the second runs
the deck on the archived GDS:

```bash
archive=designs/counter/pnr/runs/smoke
python3 tools/verification/drc_summary.py "$archive/6_drc.lyrdb" --top 10
bash tools/verification/run_gds_drc.sh "$archive/6_final.gds" build/counter-drc
```

The [Counter DRC triage lab](../designs/counter/pnr/DRC_LAB.md) explains
how to reproduce the archived count and inspect individual markers.

## Diagnose toolchain issues

The [`diagnostics/`](diagnostics/) scripts were written for the original
WSL setup. The OpenROAD probes expect `openroad` on `PATH` and the
ORFS checkout at `/root/ORFS`.

### Check which OpenROAD commands are available

[`chk_grt.sh`](diagnostics/chk_grt.sh) checks routing and parasitic
estimation helpers. [`scan_openroad_compat.sh`](diagnostics/scan_openroad_compat.sh)
compares the binary's command list against ORFS scripts and caches the
list in `/tmp/or_cmds.txt`. Run
[`chk_or_cmds.sh`](diagnostics/chk_or_cmds.sh) after the scan for a closer
look at missing command names:

```bash
bash tools/diagnostics/chk_grt.sh
bash tools/diagnostics/scan_openroad_compat.sh
bash tools/diagnostics/chk_or_cmds.sh
```

### Inspect Yosys and package download issues

[`test_yosys_s_tcl.sh`](diagnostics/test_yosys_s_tcl.sh) checks how the
Yosys build in `/root/yosys` handles a small Tcl script.
[`yosys_wrap.sh`](diagnostics/yosys_wrap.sh) logs the environment and
arguments to `/tmp/yosys_env_dump.txt` before invoking `/usr/bin/yosys`.
[`probe_vaultlink.sh`](diagnostics/probe_vaultlink.sh) inspects the package
server's response and links; [`probe_vaultlink2.sh`](diagnostics/probe_vaultlink2.sh)
looks in its JavaScript bundle for download paths. The package probes
require `curl` and network access.

```bash
bash tools/diagnostics/test_yosys_s_tcl.sh
bash tools/diagnostics/yosys_wrap.sh -V
bash tools/diagnostics/probe_vaultlink.sh
bash tools/diagnostics/probe_vaultlink2.sh
```

Design-specific tools stay with their design. For Spike, CoreMark,
and the VerCore diagram generators, see
[`designs/vercore/tools/`](../designs/vercore/tools/README.md).
