# Counter physical design

The [profile](../config.mk) maps `demo_counter` to ASAP7 with a
20 × 20 µm die, a 16 × 16 µm core, and a 1,000 ps clock target.
The [run archive](runs/README.md) contains the finished layout and
reports. From the repository root in WSL with the
[shared tools](../../../tools/README.md) installed:

```bash
bash tools/run_synth.sh --design counter
```

Expect a final GDS and an extracted timing report under the default
`/root/ORFS-may/flow/{results,reports}/asap7/counter/base/` directories.
See the [smoke-run notes](runs/smoke/README.md) for exact artifact paths,
recorded results, and how to repeat the separate KLayout check.
