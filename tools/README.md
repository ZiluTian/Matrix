# Reproduction tools

| What you want to do | Scripts |
| --- | --- |
| Build and test | `run_test.sh`, `run_all_tests.sh`, `run_coremark_test.sh`; `elf2hex.py` and `spike_trace2txt.py` convert simulator inputs. |
| Analyze benchmark results | `cm_score.py` computes iterations per second; `cm_v1v2_check.py` compares recorded cycle counts. |
| Implement the design | `run_synth.sh` stages the ORFS inputs and runs targets; `synth_hier.sh` generates the separate hierarchical area-study netlist. |
| Draw figures or analyze logs | `arch_diagram.py`, `floorplan_modules.py`, `floorplan_stages.py`, `def_layer_images.py`, and `flow_stage_times.py`. See [architecture figures](../images/README.md) and [layout figures](../pnr/images/README.md). |
| Inspect waveforms | `vcd_list.py`, `vcd_changes.py`, `vcd_slice.py`, `waveform_shots.sh`, `t_mul.gtkw`, and `t_mul_export.tcl`. See [waveform replay](../results/waveforms/README.md). |
| Investigate software failures | `diag_coremark.sh`, `find_fail.sh`, `check_md5_ktable.py`, and [`host_md5/`](host_md5/README.md). |
| Set up and troubleshoot EDA tools | `install_*`, `build_yosys.sh`, `probe_vaultlink*`, `chk_*`, `scan_openroad_compat.sh`, `test_yosys_s_tcl.sh`, and `yosys_wrap.sh` support the tool versions described in the [companion book](../COMPANION_BOOK.md#2-setting-the-stage-environment-and-tools). |
| Inspect generated Python cache files | [`__pycache__/`](__pycache__/README.md). |

## Use and verify

Run commands from the repository root in WSL. Start with
`bash tools/run_test.sh hello` (expected: `RESULT: PASS`, `mismatches=0`).
Then run `bash tools/run_all_tests.sh` (expected: `SUMMARY: 5 passed, 0 failed`).
The [manual RTL build and output inventory](../rtl/README.md#compile-the-verilog-and-run-it)
show what `run_test.sh` does and where it writes each artifact.
Use the [P&R verification procedure](../pnr/README.md#5-how-to-verify-correctness--exact-reproducible-steps)
for physical artifacts.
