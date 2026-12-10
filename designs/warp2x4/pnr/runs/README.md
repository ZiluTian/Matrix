# Archived Warp2x4 runs

| Run | State | What it proves |
| --- | --- | --- |
| [initial](initial/README.md) | Text archive; layout binaries not preserved | A clean full-flow run on the pinned ASAP7 toolchain: 0 setup/hold violations at the 2,000 ps target, 543.54 MHz estimated Fmax, 0 router violations, 67.9 mW vectorless power. |

The initial run is the only archived run; there is no second revision
to compare against because it met its target on the first pass. See
the [physical-design guide](../README.md) for the flow configuration,
the per-stage area/utilization/slack progression, and the timing
diagnosis.

The run's binaries (`1_2_yosys.v`, `6_final.def`, `6_final.spef`,
`6_final.gds`, renders) were not committed. `git-lfs` is installed in
this repository and carries the other designs' GDS, so this is a
record-keeping gap in this run, not a tooling limit; regenerate them
with `bash tools/run_synth.sh --design warp2x4`.