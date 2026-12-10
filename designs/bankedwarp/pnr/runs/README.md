# Archived physical-design runs

[`v1/`](v1/README.md) preserves the initial ASAP7 run, which **missed**
the 2,000 ps target: 17 setup violations (WNS −66.26 ps) localized to the
unregistered host-readback output. [`v2/`](v2/README.md) preserves the
run that corresponds to the current RTL: the host readback was given its
own direct read of the bank array, the testbench passed again, and the
re-run met the target with **0 setup and 0 hold violations** (worst slack
+223.23 ps). v2 keeps a documented signal-quality residual of 262 max-slew
DRV violations (worst 396.01 ps against the 320 ps limit) even though
timing is fully met; see the
[v2 residual note](v2/README.md#residual-max-slew-honest-accounting).

Both folders are **text-only archives**. The original runs produced DEF,
GDS, SPEF, and mapped netlists, but those binaries were not preserved
here — a record-keeping gap stated in [`../../../STATUS.md`](../../../STATUS.md),
not a tooling limit: `git-lfs` is installed and carries the committed
GDS files of the other designs. The reports and flow transcripts below
are the evidence; `bash tools/run_synth.sh --design bankedwarp` from the
repository root regenerates the binaries.

The two runs share one constraint file, so the comparison is apples to
apples: same 2,000 ps target, same PDK, same flow. The only difference
between them is the RTL fix described in
[v1's diagnosis](v1/README.md#timing-diagnosis-skill-steps-14) and
[v2's result](v2/README.md#timing-result-skill-step-1).

## Compare and verify

```bash
grep -H -E '^worst slack max|^core_clock period_min' pnr/runs/v*/6_finish.rpt
```

Expect −66.26 ps and 2,066.26 ps (483.97 MHz) for v1, and +223.23 ps
and 1,776.77 ps (562.82 MHz) for v2. The `wns max` line clips at 0.00
when no path violates, so use `worst slack max` for the real margin.
The [physical-design verification steps](../README.md#how-to-run-and-verify)
describe the router, antenna, and final timing checks.