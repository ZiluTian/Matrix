# Archived physical-design runs

[`v1/`](v1/README.md) preserves the single-cycle multiplier run;
[`v2/`](v2/README.md) preserves the pipelined multiplier run that
corresponds to the current RTL. Run `git lfs pull` from the VerCore design directory to materialize the DEF, GDS, SPEF, and mapped netlists listed in
each folder.

Start with the local finish-report walkthrough for
[v1](v1/README.md#read-the-finish-report) or
[v2](v2/README.md#read-the-finish-report). Both show how to find the
failing path in the report and subtract its arrival time from the
required time. Positive setup slack is margin; negative setup slack
is lateness. The same 676 ps target makes those two results comparable.

## Compare and verify

```bash
grep -H -E '^wns max|^core_clock period_min' pnr/runs/v*/6_finish.rpt
```

Expect −521.63 ps and 834.98 MHz for v1, and −180.20 ps and 1167.95 MHz
for v2. The [physical-design verification steps](../README.md#5-how-to-verify-correctness--exact-reproducible-steps)
describe the router, antenna, and final timing checks.
