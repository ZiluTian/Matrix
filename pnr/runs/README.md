# Archived physical-design runs

[`v1/`](v1/README.md) preserves the single-cycle multiplier run;
[`v2/`](v2/README.md) preserves the pipelined multiplier run that
corresponds to the current RTL. Run `git lfs pull` from the repository
root to materialize the DEF, GDS, SPEF, and mapped netlists listed in
each folder.

## Compare and verify

```bash
grep -H -E '^wns max|^core_clock period_min' pnr/runs/v*/6_finish.rpt
```

Expect −521.63 ps and 834.98 MHz for v1, and −180.20 ps and 1167.95 MHz
for v2. The [physical-design verification steps](../README.md#5-how-to-verify-correctness--exact-reproducible-steps)
describe the router, antenna, and final timing checks.
