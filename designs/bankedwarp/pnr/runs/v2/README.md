# Bankedwarp v2 ASAP7 run (met the clock target)

The banked tile (`banked_warp_tile`) completed the OpenROAD Flow Scripts
flow through final GDS on the pinned toolchain and **met its
[2,000 ps](../../../constraint.sdc) clock target with margin**. This run
corresponds to the current RTL: the host-readback restructure that fixed
the [v1](../v1/README.md) violations lives in
[`banked_warp_tile.v`](../../../rtl/banked_warp_tile.v), and the Icarus
testbench passed again before this run was launched (skill step 6:
re-verify function first, then re-run P&R):

```
bankedwarp: PASS (coalescing, split lines, broadcast, overlap, masking, faults)
```

The design is two four-lane warps with one compute, one load, and one
store grant per clock, reading and writing four banks of eight 32-bit
words, plus a host read/write port into the same banks.

| Metric | v1 (before fix) | v2 (this run) |
| --- | --- | --- |
| Clock target | 2,000 ps (500 MHz) | 2,000 ps (500 MHz) |
| Setup | **17 violations**; WNS −66.26 ps; TNS −776.70 ps | **0 violations**; worst slack **+223.23 ps**; TNS 0.00 |
| Hold | 0 violations; WNS +35.69 ps | 0 violations; WNS +37.72 ps |
| Timing estimate | Minimum period 2,066.26 ps; Fmax 483.97 MHz | Minimum period **1,776.77 ps**; Fmax **562.82 MHz** |
| Standard-cell area | 10,012 µm² | 10,210 µm² (+198 µm²) |
| Die | 153.314 × 153.314 µm (23,505 µm² die) | 154.882 × 154.882 µm (23,988 µm² die, 21,526 µm² core, 47 % utilization) |
| Maximum slew | 178 violations; worst 506.66 ps vs 320 ps limit | 262 violations; worst **396.01 ps** vs 320 ps limit (see residual note) |
| Maximum cap / fanout | 0 violations | 0 violations |
| Total power (vectorless) | 39.4 mW | 51.7 mW (22.3 internal + 29.4 switching + ~0 leakage) |
| Sequential cells | 9,263 | **9,263 (identical)** |
| OpenROAD detailed routing | 0 final routing violations | 0 final routing violations |

## What changed since v1

The v1 miss was **not** in the warp core — every internal register-to-
register path met timing there (+166.87 ps worst). All 17 setup
violations sat on the unregistered `host_rdata_o` output bus, which was
fed through the warp load-address mux
(`read_word[bank] = words[read_row]`), so STA timed
`instr_q → warp row/address logic → words[read_row] → host_rdata_o` as
one deep single-cycle path. The full diagnosis, including the
mutual-exclusion proof, is in the
[v1 run README](../v1/README.md#timing-diagnosis-skill-steps-14).

The fix gives the host its own direct read of the bank array:

```verilog
wire [31:0] host_word [0:3];
assign host_word[bank] = words[host_row];          // host reads its row directly
assign host_rdata_o    = host_read ? host_word[host_bank] : 32'b0;
```

This is **function-preserving**: a host access is only accepted when
`host_ready_o` is high, which requires both warps idle; an idle warp
asserts no issue or vector request (`busy_o = (state_q != IDLE)`,
`vector_req_o = PARALLEL_MEMORY && issue_req_o && is_memory`), so
`load_issue_o = 0` and the old `read_row` collapsed to `host_row` during
every host read. The new expression is bit-identical to the old one for
every host read, and `host_rdata_o` stays combinational, which the
testbench's `#1`-after-negedge sampling requires. The warp load path
(`read_word`/`load_data`) is untouched.

## Timing result (skill step 1)

The run reports `setup violation count = 0`, `hold violation count = 0`,
`tns max 0.00`, and `worst slack max 223.23`. Note the report convention:
`wns max` prints **0.00** when no path violates (OpenROAD clips the
metric at zero); the real margin is on the `worst slack max` line and in
`finish__timing__setup__ws` of the JSON.

The new critical path is the warp load-grant output, not the host
readback:

```
Startpoint: warps[0].u_warp.instr_q[21]   (instruction-word register)
Endpoint:   load_banks_o[3]               (output port)
Path Group: core_clock, path type max
Data arrival  1576.77 ps
Data required 1800.00 ps   (= 2000 ps period − 200 ps output delay)
Slack          +223.23 ps  (MET)
```

The old −66.26 ps `instr_q → host_rdata_o` path is gone: with the host
reading `words[host_row]` directly, the output is a shallow,
input-driven mux and no longer chains through the warp address decode.
The remaining setup slack (+223.23 ps against the 2,000 ps target) is
core margin, not readback margin.

## Residual: max slew (honest accounting)

`max slew violation count` rose from 178 to 262, but the **worst
transition improved** from 506.66 ps to 396.01 ps against the 320 ps
limit (normalized margin −0.58 → −0.24). The worst violator in the
`report_check_types -max_slew -violators` section is `_098774_/A2` at
396.01 ps (slack −76.01 ps). Two facts make this a
signal-quality residual, not a timing problem:

- None of the 262 violators is a readback net. The v1 slew storm lived
  on the `host_rdata_o` mux select nets; in this report the violators
  are `_098xxx_/A2`-type pins on general combinational logic, and no
  `host_rdata`/`host_word`/`read_word`/`read_row` net appears in the
  section.
- Slew (max-transition) is a design-rule check on edge steepness, not a
  setup/hold check. With 0 setup and 0 hold violations, every path's
  delay — including the delay slew adds — is already inside the target.

The count rises because the design grew (the duplicated host read mux
adds ~2,400 standard-cell instances), giving more candidate pins under a
fixed 320 ps limit, and because with timing fully met the optimizer has
no pressure left to force slew repair. If a later signoff requires the
slew DRV closed as well, the lever is a resizer/buffering pass on the
worst A2 nets — a backend action that cannot regress the timing margin
quoted above.

## Cost of the fix

The restructure is not free, and the report prices it honestly:

- **Area:** +198.4 µm² of standard cells (10,012 → 10,210 µm²), from
  the duplicated 4-bank host read mux.
- **Power:** vectorless total 39.4 → 51.7 mW, mostly the extra
  switching activity of the second read port. Sequential cell count is
  **identical (9,263)** — the fix added no state, which is the structural
  evidence that function is unchanged.
- **In exchange:** −289.49 ps of minimum period (2,066.26 → 1,776.77),
  Fmax 483.97 → 562.82 MHz (+16.3 %), and the removal of all 17 setup
  violations.

## How the routing DRC reached zero

The detailed router (TritonRoute) re-counts violations each optimization
pass. The [`bankedwarp_flow.log`](bankedwarp_flow.log) records the
`DRT-0199` countdown:

```
DRT-0199  Number of violations = 28192.   <- 1st optimization pass, mid-route
          Number of violations =  4124.
          Number of violations =  3051.
          Number of violations =    76.
          Number of violations =    19.
          Number of violations =    11.
          Number of violations =    11.   (two guide/stubborn-tile passes)
          Number of violations =     0.   <- final, converged
```

The mid-route counts are transient; only the final `0` is the verdict,
and [`5_route_drc.rpt`](5_route_drc.rpt) is empty to confirm it.

## Hard gates (vercore-style)

The flow log ends with every correctness gate satisfied:

```
[INFO ANT-0002] Found 0 net violations.
[INFO ANT-0001] Found 0 pin violations.
[INFO DRT-0199]   Number of violations = 0.
[INFO PSM-0040] All shapes on net VDD are connected.
[INFO PSM-0040] All shapes on net VSS are connected.
[INFO] No orphan cells in the final layout
```

## Read the artifacts

| Artifact | What to inspect |
| --- | --- |
| [`synth_stat.txt`](synth_stat.txt), [`synth_check.txt`](synth_check.txt) | Yosys cell statistics and the post-synthesis sanity check (0 problems). |
| [`2_floorplan_final.rpt`](2_floorplan_final.rpt) | Early timing and die sizing before CTS and routing. |
| [`bankedwarp_flow.log`](bankedwarp_flow.log) | Full stage transcript: area breakdown, power, antenna, PDN, and the routing-DRC countdown. |
| [`5_route_drc.rpt`](5_route_drc.rpt) | Empty after detailed routing converged to zero router violations. |
| [`6_finish.rpt`](6_finish.rpt), [`6_report.json`](6_report.json) | Finish timing and design metrics. Find `worst slack max`, `core_clock period_min`, and the violation counts in the report; read `finish__timing__setup__ws`, `finish__timing__drv__max_slew`, and `finish__design__instance__area__stdcell` in the JSON. |

The larger physical outputs of this run — `6_final.def`, `6_final.gds`,
`6_final.spef`, `6_final.v`, `1_2_yosys.v`, and the finish-stage renders
— were produced but **not preserved** in this repository: a
record-keeping gap stated in [`../../../../STATUS.md`](../../../../STATUS.md),
not a tooling limit. The committed text artifacts above are the measured
results; `bash tools/run_synth.sh --design bankedwarp` regenerates the
binaries.

## Verify

From the repository root, with the [pinned toolchain](../../../../../tools/README.md):

```bash
bash tools/run_synth.sh --design bankedwarp
flow="${ORFS_ROOT:-$HOME/.local/share/rtl-toolchain/ORFS}/flow"
grep -E '^(wns max|worst slack max|tns max|setup violation count|hold violation count|max slew violation count)' \
  "$flow/reports/asap7/bankedwarp/base/6_finish.rpt"
grep -E 'DRT-0199|ANT-000[12]|PSM-0040|No orphan' "$ORFS_ROOT/bankedwarp_flow.log" | tail -7
```

For this v2 run expect `setup violation count 0`, `worst slack max
223.23` (with `wns max` clipped to `0.00`), and `core_clock period_min =
1776.77 fmax = 562.82`. The
[annotated VerCore reports](../../../../vercore/pnr/REPORTS.md) explain
the same finish-report sections with printed examples.