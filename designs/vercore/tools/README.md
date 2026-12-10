# VerCore reproduction tools

Run these examples **from the VerCore design directory in WSL**. VerCore's
software tests require RISC-V GCC, Spike, Icarus Verilog, and Python 3;
the reusable simulation runner needs only Icarus. Physical design
requires the [pinned ORFS toolchain](../../../COMPANION_BOOK.md#2-setting-the-stage-environment-and-tools).
Use `git lfs pull` to inspect committed ELF, HEX, VCD, or physical-design
artifacts. Use `build/` for new outputs you want to compare with committed files.

## Build software and simulate the RTL

[`run_sim.sh`](../../../tools/run_sim.sh) compiles the RTL and testbench from a
[design profile](../../README.md). The wrappers below use its
`--compile-only` mode after building their RISC-V inputs, then run `vvp`
from the VerCore directory so the HEX, trace, and log paths stay local.

```bash
bash tools/run_test.sh hello
bash tools/run_all_tests.sh
```

| Entry point | Input and steps | Outputs and checks |
| --- | --- | --- |
| [`run_test.sh`](run_test.sh) `hello` or `t_mul` | Compiles the named C source with startup code; runs Spike; converts the program and reference writes; compiles the testbench with Icarus; runs `vvp`. | `sw/build/<name>.elf`, `.hex`, `.commit.log`, and `.trace`; `build/<name>.vvp`. The verdict goes to the terminal. `hello` should pass in 29 cycles with 16 writes and zero mismatches. |
| [`run_all_tests.sh`](run_all_tests.sh) | Runs `t_alu`, `t_mul`, `t_mem`, `t_branch`, and `t_md5`. | `sw/build/<name>.run.log` per test; expect `SUMMARY: 5 passed, 0 failed`. |
| [`run_coremark_test.sh`](run_coremark_test.sh) `10 6000000` | Builds the bare-metal 2K CoreMark port for 10 iterations, with a 6,000,000-cycle timeout. The program checks EEMBC CRCs. | `sw/build/coremark.elf`, `sw/build/coremark.hex`, `build/coremark.vvp`, and a terminal report. Expect PASS, 3,930,554 timed cycles, and list/matrix/state CRCs `e714/1fd7/8e3a`. |

After a directed test, either converter can be run by itself:

```bash
mkdir -p build
python3 tools/elf2hex.py sw/build/hello.elf build/hello.hex
python3 tools/spike_trace2txt.py sw/build/hello.commit.log build/hello.trace
cmp build/hello.hex sw/build/hello.hex
cmp build/hello.trace sw/build/hello.trace
```

[`elf2hex.py`](elf2hex.py) writes one byte per line for `$readmemh`;
[`spike_trace2txt.py`](spike_trace2txt.py) writes `PC rd value` triples
for the testbench. The `cmp` checks should exit quietly with status 0.
To change just the RTL, use the [manual `iverilog`/`vvp` workflow](../rtl/README.md#compile-the-verilog-and-run-it)
with the same HEX and trace.

Use `python3 tools/cm_score.py 3930554 10 --freq 1.48e9` to convert the
timed CoreMark cycles to approximately 3,765 iter/s at the assumed clock.
[`cm_v1v2_check.py`](cm_v1v2_check.py) prints the comparison from hard-coded
recorded counts; it does not parse a new run.

## Synthesize, place, and route

```bash
bash ../../tools/run_synth.sh --design vercore synth       # synthesis only
bash ../../tools/run_synth.sh --design vercore             # full implementation through GDS export
```

[`run_synth.sh`](../../../tools/run_synth.sh) selects a [profile](../../README.md)
and gives its native config to ORFS. RTL and constraints are read
directly from the repository. [`orfs_inputs.mk`](../../../tools/orfs_inputs.mk) extends
the pinned ORFS dependency rules so changing a config, source list, or
included header invalidates synthesis. For VerCore it writes the
combined log to `/root/ORFS-may/vercore_flow.log`. The generated artifacts are
under `/root/ORFS-may/flow/{results,reports,logs}/asap7/vercore/base/`.
For synthesis, look for `1_2_yosys.v`; for a full run, check the routed
DEF, final GDS, and `6_finish.rpt`. The
[physical-design checks](../pnr/README.md#5-how-to-verify-correctness--exact-reproducible-steps)
show how to verify routing and read the timing verdict. To see where a
run spent time, run `python3 ../../tools/benchmarks/flow_stage_times.py pnr/runs/v2/vercore_flow_v2.log`;
it prints elapsed seconds by stage and a `TOTAL` line.

[`run_gds_drc.sh`](../../../tools/verification/run_gds_drc.sh) checks the archived v2 GDS using the
ASAP7 KLayout deck in flat mode. It writes a report database and count
under `build/drc-flat/`; the [archived result and interpretation](../pnr/runs/v2/README.md#read-the-final-gds-drc-report)
explain the expected 24,363 markers. Pass an input GDS and an output
directory to check another ASAP7 layout.

[`synth_hier.sh`](synth_hier.sh) runs a separate synthesis with RTL
module boundaries preserved. `bash tools/synth_hier.sh /root/vercore_hier.v`
writes a netlist for the module-area chart. It is not the flat netlist
routed by the normal ORFS flow.

## Generate figures and inspect waveforms

Create `build/` first. The layout renderers require Python and
Matplotlib. These commands write scratch images; the
[image guide](../images/README.md) explains the symbols and checks.

| Command | Reads → writes |
| --- | --- |
| `python3 tools/arch_diagram.py build/vercore_pipeline.png` | Diagram labels and connections defined in the script → pipeline schematic. Check that testbench RAM is outside the core. |
| `python3 tools/floorplan_modules.py /root/vercore_hier.v /root/ORFS-may/flow/platforms/asap7/lef build/floorplan_modules.png` | Hierarchical netlist and library dimensions → module area chart and area totals. The recorded total is about 2,463 µm². |
| `python3 tools/floorplan_stages.py pnr/runs/v2/6_final.def build/floorplan_stages.png` | Placed DEF instances → coordinate map grouped by recognizable RTL names. |
| `python3 ../../tools/visualization/def_layer_images.py pnr/runs/v2/6_final.def build/metal_layers` | Routed ASAP7 DEF → `metal_all.png` and one PNG per used layer. Expect M1–M7 renders and 215,617 via instances in the grid header. Use `--title NAME` to label another design. |

To inspect the archived multiplier run without simulating again:

```bash
python3 ../../tools/visualization/vcd_list.py results/waveforms/t_mul.vcd result_q
python3 ../../tools/visualization/vcd_changes.py results/waveforms/t_mul.vcd result_q 2000000 2300000
python3 ../../tools/visualization/vcd_slice.py results/waveforms/t_mul.vcd build/mul_products.vcd 2000000 2300000
gtkwave build/mul_products.vcd
```

`vcd_list.py` lists declarations matching a regular expression;
`vcd_changes.py` counts and samples updates for matching names in a
time window; `vcd_slice.py` copies that window (in ps for this VCD) and
retains the starting signal values. The archived `result_q` has three
changes in that window. In GTKWave, check `result_q` for
`00000001` and `FFFE0001` and correlate them with `mul_out_valid`.
[`t_mul.gtkw`](t_mul.gtkw) is a viewer setup, and
[`t_mul_export.tcl`](t_mul_export.tcl) drives GTKWave's PostScript export.
[`waveform_shots.sh`](waveform_shots.sh) uses GTKWave, Xvfb, and
ImageMagick to regenerate the three
PNGs in `results/waveforms/`. See the [waveform guide](../results/waveforms/README.md)
and [manual export instructions](../results/README.md#23-the-renders).

## Debug and maintain the environment

| Script or folder | Use it when |
| --- | --- |
| [`find_fail.sh`](find_fail.sh) | You need Spike's instructions just before the completion store. Pass a `.commit.log` as the argument; it prints context around the first store to `0x10`. The stored value distinguishes pass from fail. |
| [`check_md5_ktable.py`](check_md5_ktable.py), [`host_md5/`](host_md5/README.md) | You suspect the MD5 constants or software rather than the CPU. Run `python3 tools/check_md5_ktable.py` for `K table OK` and `S table OK`; the host harness checks MD5 against `hashlib`. |
| [`diag_coremark.sh`](diag_coremark.sh) | You are investigating a benchmark that fails to finish. It is a one-iteration diagnostic script using the original local setup, with a log at `/tmp/cm1.log`. Use `run_coremark_test.sh` for normal measurements. |
| [`install_openroad.sh`](../../../tools/install/install_openroad.sh), [`install_klayout.sh`](../../../tools/install/install_klayout.sh), [`build_yosys.sh`](../../../tools/install/build_yosys.sh) | You are setting up the pinned environment. These scripts install software or build into the WSL installation, not the repository. Check the [expected versions](../../../COMPANION_BOOK.md#appendix-b-tool-versions) first. |
| [`chk_or_cmds.sh`](../../../tools/diagnostics/chk_or_cmds.sh), [`chk_grt.sh`](../../../tools/diagnostics/chk_grt.sh), [`scan_openroad_compat.sh`](../../../tools/diagnostics/scan_openroad_compat.sh) | You are diagnosing missing Tcl commands or routing helpers in an OpenROAD binary. These inspect tool command support against ORFS scripts and assume the original ORFS paths. |
| [`test_yosys_s_tcl.sh`](../../../tools/diagnostics/test_yosys_s_tcl.sh), [`yosys_wrap.sh`](../../../tools/diagnostics/yosys_wrap.sh) | You are diagnosing the ORFS-to-Yosys invocation. The first tries a small Tcl-driven build in `/tmp`; the second records environment and arguments in `/tmp/yosys_env_dump.txt` before invoking Yosys. |
| `probe_vaultlink.sh`, `probe_vaultlink2.sh` | Historical diagnostics for locating the OpenROAD package. Follow the [documented tool setup](../../../COMPANION_BOOK.md#2-setting-the-stage-environment-and-tools) for a normal reproduction. |

Python may create an ignored `__pycache__/` directory beside these
scripts; the source files above are the files to read and run.
