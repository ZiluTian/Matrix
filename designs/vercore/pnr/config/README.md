# Physical-design inputs

[`vercore_config.mk`](vercore_config.mk) selects `vercore` and ASAP7 and
sets a square core, 55% initial utilization, and a 2 µm margin.
[`vercore.sdc`](vercore.sdc) declares the 676 ps core clock and I/O delay
constraints. The testbench RAM is outside the selected synthesis top.

## Use and verify

In the configured WSL environment, run `bash ../../tools/run_synth.sh --design vercore synth`
from the VerCore design directory. The default
[VerCore profile](../../PROFILE.md) passes these inputs to
ORFS from the repository and produces the flat netlist under
`flow/results/asap7/vercore/base/`.
For the recorded v2 run, compare with
[`1_2_yosys.v`](../runs/v2/1_2_yosys.v) and check that its top is
`vercore`. Run the [full P&R checks](../README.md#5-how-to-verify-correctness--exact-reproducible-steps)
to verify timing against the SDC; the recorded result is `wns max -180.20`.
