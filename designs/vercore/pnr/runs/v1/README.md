# v1: single-cycle multiplier

[`vercore_flow_v1.log`](vercore_flow_v1.log) records the historical run.
[`6_finish.rpt`](6_finish.rpt) contains timing and power; the flow log
also records area and rail drop. See [how to read the reports](../../REPORTS.md).
`6_final.def`, `6_final.gds`, and `6_final.v` are the routed description,
layout geometry, and netlist, respectively. Fetch them with `git lfs pull`.
This archive predates the current pipelined multiplier RTL; the current
flow regenerates v2.

## Read the finish report

Start with [`6_finish.rpt`](6_finish.rpt). The target clock period was
**676 ps**. The single-cycle multiplier missed it: **159 setup checks
failed**, and **no hold checks failed**.

| What to find | What it means for v1 |
| --- | --- |
| `wns max -521.63` | Worst negative setup slack: the worst path missed its deadline by 521.63 ps. `tns max -37241.97` sums negative slack across violating endpoints; it is not a single path delay. |
| `core_clock period_min = 1197.63 fmax = 834.98` | Estimated minimum core period in ps and corresponding frequency in MHz. Ignore the faster-looking `vclk_core_clock` row for CPU speed: it is an I/O timing reference. |
| `hold violation count 0` | No reported early-arrival failures. Hold asks whether the old value stays stable long enough after capture; setup asks whether the new value arrives in time for capture. |
| `report_power` → `Total 4.98e-02` | Estimated power is 49.8 mW. The columns separate cell internal power, net switching power, and leakage. The separate flow log reports 2,390 µm² design cell area and worst rail deviations of 4.70% (VDD) and 4.68% (VSS). |

In [`report_checks -path_delay max`](6_finish.rpt#L260-L465), follow the
`core_clock` path from `rs1v_idex[2]` (a multiplier input) to
`u_mul.result_q[30]` (a result bit). `Delay` tells you what each gate or
wire adds; `Time` shows the running total. At the bottom, **required
769.53 ps − arrival 1291.16 ps = −521.63 ps**. Compare the bottom two
timestamps rather than subtracting the arrival from the clock period:
the clock takes time to reach the sending and receiving registers too.
See [v2's local report notes](../v2/README.md#read-the-finish-report) to
see what changed when the multiplier was split across cycles.

## Verify the archived result

From the VerCore design directory:

```bash
grep -E '^wns max|^core_clock period_min' pnr/runs/v1/6_finish.rpt
```

Expect `wns max -521.63` and
`core_clock period_min = 1197.63 fmax = 834.98`. See the
[v1/v2 comparison](../../../results/paper_comparison.md#physical-design-openroad--asap7).
