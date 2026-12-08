# v2: pipelined multiplier

| Artifact | Contents |
| --- | --- |
| [`6_finish.rpt`](6_finish.rpt) | Final timing and vectorless power. [Read the annotated walkthrough](../../REPORTS.md). |
| [`vercore_flow_v2.log`](vercore_flow_v2.log) | Stage transcript, area breakdown, rail drop, and routing checks. |
| `1_2_yosys.v`, `6_final.v` | Synthesis and final gate-level netlists. |
| `6_final.def`, `6_final.gds`, `6_final.spef` | Routed design, merged layout, and extracted parasitics. |

Fetch large artifacts with `git lfs pull`. With the
[toolchain configured](../../config/README.md), run `bash tools/run_synth.sh`
from the root to generate a new run in the ORFS tree.

## Verify

```bash
grep -E '^wns max|^core_clock period_min' pnr/runs/v2/6_finish.rpt
grep 'DRT-0199' pnr/runs/v2/vercore_flow_v2.log | tail -1
```

Expect `wns max -180.20`, `core_clock period_min = 856.20 fmax = 1167.95`,
and `Number of violations = 0.` for the last detailed-route iteration.
These checks do not establish [final-GDS DRC](../../README.md#post-route-gds-drc).
