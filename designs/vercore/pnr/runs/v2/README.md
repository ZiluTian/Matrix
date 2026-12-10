# v2: pipelined multiplier

| Artifact | Contents |
| --- | --- |
| [`6_finish.rpt`](6_finish.rpt) | Final timing and vectorless power. [Read the annotated walkthrough](../../REPORTS.md). |
| [`vercore_flow_v2.log`](vercore_flow_v2.log) | Stage transcript, area breakdown, rail drop, and routing checks. |
| `1_2_yosys.v`, `6_final.v` | Synthesis and final gate-level netlists. |
| `6_final.def`, `6_final.gds`, `6_final.spef` | Routed design, merged layout, and extracted parasitics. |
| [`6_drc_count.rpt`](6_drc_count.rpt), [`6_drc.lyrdb`](6_drc.lyrdb) | Marker count and KLayout marker database for the archived GDS. |

Fetch large artifacts with `git lfs pull`. With the
[toolchain configured](../../config/README.md), run `bash ../../tools/run_synth.sh --design vercore`
from the root to generate a new run in the ORFS tree.

## Read the finish report

Open [`6_finish.rpt`](6_finish.rpt) and look at the timing summary first.
**v2 missed the 676 ps setup target:** worst slack was **−180.20 ps**,
with **152 setup violations** and **zero hold violations**.

| What to find | What it means for v2 |
| --- | --- |
| `wns max -180.20` and `tns max -17117.59` | WNS measures how far the worst setup path missed its deadline. TNS sums negative slack across failing endpoints. Together with the violation count, they tell you whether the problem is localized or widespread. |
| `core_clock period_min = 856.20 fmax = 1167.95` | Estimated minimum core period in ps and frequency in MHz. `vclk_core_clock` constrains I/O; its higher frequency is not the CPU's Fmax. |
| `report_clock_skew` | Clock arrival differs from register to register. The reported 17.60 ps setup skew is a difference in arrival times, not the clock period or data path delay. |
| `report_checks -path_delay min` and `hold violation count 0` | Hold checks that new data does not arrive too early. The first printed minimum-delay example concerns reset removal; the count summarizes the run's hold checks. |
| `max slew`, `max cap`, and `max fanout` counts | No reported violations. Slew is transition time, capacitance is electrical load, and fanout counts driven inputs. The fanout limit near `1e30` indicates there was no effective finite limit in this run. |
| `report_power` → `Total 1.62e-02` | Estimated power is 16.2 mW. Look at the `Clock`, `Sequential`, and `Combinational` rows to see where it goes. The log reports 2,505 µm² design cell area and worst rail deviations of 0.51% (VDD) and 0.59% (VSS). |

In the [`max` path for `core_clock`](6_finish.rpt#L254-L421),
`u_mul.lv3_q[2][28]` launches a partial product and `u_mul.result_q[31]`
captures the result. Read `Delay` for each gate or wire and `Time` for
the accumulated timestamp. At the bottom, **required 756.47 ps −
arrival 936.67 ps = −180.20 ps**. A negative setup slack means that the
result was not stable by the capture deadline. This path is inside the
multiplier's second stage; follow its physical route in the
[worst-path render](../../images/final_worst_path.webp.png).

The `-unconstrained` block can also print constrained paths. Check the
actual clock and I/O constraints rather than treating the presence or
absence of printed rows as a coverage verdict. The
[annotated report guide](../../REPORTS.md) goes deeper on path columns
and the distinction between timing, power, and physical checks.

## Read the final-GDS DRC report

KLayout 0.28.16 reported **24,363 markers** on this folder's `6_final.gds`
with the ASAP7 deck in flat, untiled, single-threaded mode. A marker
identifies a piece of layout flagged for a rule; two rules can flag the
same region. This is a count of report items, not a count of unique
wires or broken cells.

To inspect them, fetch the database with `git lfs pull`, open
`6_final.gds` in KLayout, and load `6_drc.lyrdb` in the marker browser.
Select a rule group, then select an item to zoom to its geometry.
The largest groups include 6,092 `LIG.LISD.S.7` spacing markers, 5,712
`V4.M5.AUX.2` markers, and 3,404 `V1.S.4` markers. The rule description
in the database gives the exact geometric condition being checked.

To regenerate from the VerCore design directory in WSL, with KLayout and the
pinned ORFS ASAP7 deck installed:

```bash
bash ../../tools/verification/run_gds_drc.sh pnr/runs/v2/6_final.gds
cmp pnr/runs/v2/6_drc_count.rpt build/drc-flat/6_drc_count.rpt
```

Expect `24363` from the script and no output from `cmp`. The recorded
run took about 70 minutes and peaked at about 15 GiB of resident memory.
The script writes the run log, input hashes, deck copy, and database to
`build/drc-flat/`. The archived GDS SHA-256 is
`8f6b464f69679bb15b749528211c0e0de61c742bb7ac7ab724eb4f083fbb047d`.

## Verify

```bash
grep -E '^wns max|^core_clock period_min' pnr/runs/v2/6_finish.rpt
grep 'DRT-0199' pnr/runs/v2/vercore_flow_v2.log | tail -1
```

Expect `wns max -180.20`, `core_clock period_min = 856.20 fmax = 1167.95`,
and `Number of violations = 0.` for the last detailed-route iteration.
The last query checks the router's rule set. The separate
[KLayout report](#read-the-final-gds-drc-report) checks the final GDS.
