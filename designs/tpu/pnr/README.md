# TPU physical design

The [initial run archive](runs/initial/README.md) contains the routed
layout and measured timing.

[`config.mk`](../config.mk) selects `tpu_tile` as the ASAP7 top. Its
multiply-accumulate cells and input delay registers map to standard
cells. [`constraint.sdc`](../constraint.sdc) sets a 2,000 ps clock
target and 200 ps input/output delays.

From the repository root in WSL with the
[shared toolchain](../../../tools/README.md):

```bash
bash tools/run_synth.sh --design tpu synth
bash tools/run_synth.sh --design tpu
```

The synthesis run writes `1_2_yosys.v` under
`/root/ORFS-may/flow/results/asap7/tpu/base/` by default. The full
flow continues to `6_final.def` and `6_final.gds`. Inspect the
corresponding `reports/asap7/tpu/base/6_finish.rpt` for achieved
timing and `5_route_drc.rpt` for detailed-routing violations.
The [report guide](../../vercore/pnr/REPORTS.md) explains slack and
violation counts. The 500 MHz frequency is the profile's target.

This flow maps the RTL array, not the software that runs the
Transformer or holds its weights. The
[logical array diagram](../images/README.md) explains the topology;
it does not reserve physical regions for individual cells.
