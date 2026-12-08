# v1: single-cycle multiplier

[`vercore_flow_v1.log`](vercore_flow_v1.log) records the historical run.
[`6_finish.rpt`](6_finish.rpt) contains timing and power; the flow log
also records area and rail drop. See [how to read the reports](../../REPORTS.md).
`6_final.def`, `6_final.gds`, and `6_final.v` are the routed description,
layout geometry, and netlist, respectively. Fetch them with `git lfs pull`.
This archive predates the current pipelined multiplier RTL; the current
flow regenerates v2.

## Verify the archived result

From the repository root:

```bash
grep -E '^wns max|^core_clock period_min' pnr/runs/v1/6_finish.rpt
```

Expect `wns max -521.63` and
`core_clock period_min = 1197.63 fmax = 834.98`. See the
[v1/v2 comparison](../../../results/paper_comparison.md#physical-design-openroad--asap7).
