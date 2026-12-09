# RNG physical design

The [initial run archive](runs/initial/README.md) contains the finished
layout and measured timing.

[`config.mk`](../config.mk) selects `xorshift32_rng` as the synthesis
top on ASAP7. The profile sets a 40 × 40 µm die and a 36 × 36 µm core
area. [`constraint.sdc`](../constraint.sdc) asks for a 2,000 ps clock
period and 200 ps input/output delays.

From the repository root in WSL with the
[shared toolchain](../../../tools/README.md):

```bash
bash tools/run_synth.sh --design rng synth
bash tools/run_synth.sh --design rng
```

The first command maps RTL into a standard-cell netlist. The second
continues through floorplanning, placement, clock-tree synthesis,
routing, and GDS export. Under `${ORFS_ROOT:-/root/ORFS-may}/flow`,
look for:

| Path | What to inspect |
| --- | --- |
| `results/asap7/rng/base/1_2_yosys.v` | The mapped hardware for `xorshift32_rng`. |
| `results/asap7/rng/base/6_final.def` and `6_final.gds` | The routed geometry and final GDS. |
| `reports/asap7/rng/base/6_finish.rpt` | The achieved timing. Compare setup and hold violation counts against the constraint. |
| `reports/asap7/rng/base/5_route_drc.rpt` | Results from OpenROAD's detailed-router rule check. |

The [timing-report guide](../../vercore/pnr/REPORTS.md) explains how
to read slack. The 500 MHz frequency implied by the 2,000 ps period
is the design target.
