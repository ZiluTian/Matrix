# Bankedwarp v1 initial ASAP7 run (missed the clock target)

The banked tile (`banked_warp_tile`) completed the OpenROAD Flow Scripts
flow through final GDS on the pinned toolchain, but it **missed its
[2,000 ps](../../../constraint.sdc) clock target**. This run is kept as the
documented "before" state: the violation is root-caused below and fixed
in the [v2 run](../v2/README.md). The design is two four-lane warps with
one compute, one load, and one store grant per clock, reading and
writing four banks of eight 32-bit words, plus a host read/write port
into the same banks.

The miss is **not** in the warp core. It is isolated to the unregistered
host-readback output, so the core timing is quoted separately below.

| Metric | Recorded result (v1, before fix) |
| --- | --- |
| Clock target | 2,000 ps (500 MHz) |
| Setup | **17 violations**; WNS **−66.26 ps**, TNS −776.70 ps |
| Hold | 0 violations; WNS +35.69 ps (met) |
| Timing estimate | Minimum period 2,066.26 ps; estimated Fmax 483.97 MHz |
| Standard-cell area | 10,012 µm² |
| Die | 153.314 × 153.314 µm (23,505 µm² die, 21,100 µm² core, 47 % utilization) |
| Maximum slew | **178 violations**; worst transition 506.66 ps against a 320 ps limit |
| Maximum cap / fanout | 0 violations |
| Total power (vectorless) | 39.4 mW (18.3 internal + 21.1 switching + ~0 leakage) |
| OpenROAD detailed routing | 0 final routing violations |
| Sequential cells | 9,263 (74,738 stdcell instances total) |

## Timing diagnosis (skill steps 1–4)

**Verdict before path (step 1).** The run reports `setup violation
count = 17`, `hold violation count = 0`, WNS −66.26 ps, TNS −776.70 ps.
The TNS/WNS ratio is ~11.7×, i.e. a handful of endpoints with similar
slack, not a spread of independent failures. The decisive split is
between path types: the **worst internal register-to-register path meets
timing with +166.87 ps of margin** (`instr_q[21] →
lanes[1].u_regs.mem[28][5]`), and the asynchronous recovery/removal
group is met by a wide margin (reset recovery slack +1,373 ps). So no
core logic path violates. That makes this a **localized** failure: the
17 setup violations sit on the 32-bit `host_rdata_o` output bus, one
structural path, not widespread core slowness. The finish report prints
the worst path per group rather than every violating endpoint, so the
bus-level claim rests on that split — worst internal path met, worst
violated path on `host_rdata_o`, and TNS only ~11.7× WNS, i.e. a handful
of similar endpoints on one bus, not a spread across the design.

**Worst path (step 3).** In the `core_clock` `max` group the violated
path is:

```
Startpoint: warps[1].u_warp.instr_q[24]   (instruction-word register)
Endpoint:   host_rdata_o[14]              (output port)
Data arrival  1866.26 ps
Data required 1800.00 ps   (= 2000 ps period − 200 ps output delay)
Slack          −66.26 ps  (VIOLATED)
```

Arrival includes the launch clock network (~172 ps to `instr_q`'s CLK)
plus the combinational readback chain; required is the period minus the
`set_output_delay 200`. The report is not comparing arrival to the bare
period.

**Root cause.** The host readback in
[`banked_warp_tile.v`](../../../rtl/banked_warp_tile.v) is purely
combinational and shares the warp load-address mux:

```verilog
wire [2:0] read_row = load_issue_o[1] ? row[1] : load_issue_o[0] ? row[0] : host_row;
assign read_word[bank]  = words[read_row];          // async read of the bank array
assign host_rdata_o     = host_read ? read_word[host_bank] : 32'b0;
```

Because the host path is fed through `read_row`, static timing analyzes
`instr_q → warp row/address logic → words[read_row] → host_rdata_o` as
one deep single-cycle combinational path: an instruction bit reaches the
host output through the address decode, an 8-row mux, a 4-bank mux, and
the `host_read` gate. That chain is what the −66.26 ps is measuring.

**Why the path is structurally real but functionally false.** A host
access is only accepted when `host_ready_o` is high, and
`host_ready_o = reset_n && !(|busy_o) && !(|start_i)` requires both
warps idle. In `warp_core.v`, `busy_o = (state_q != IDLE)` and
`vector_req_o = PARALLEL_MEMORY && issue_req_o && is_memory`, so an idle
warp asserts no issue or vector request; therefore `load_issue_o = 0`
whenever the host can read, and `read_row` collapses to `host_row` (a
direct input) during every host read. The `instr_q → read_row` leg can
never be active at the same time as `host_read`. The mux is still
structural, though, so STA times it anyway — this is a constraint/
structure artifact, not a slow datapath.

**The slew violations are the same path.** The 178 `max_slew` violations
(worst 506.66 ps vs the 320 ps limit) are concentrated on the readback
mux nets (e.g. `place13428`, the `_089xxx_` cells): a wide combinational
select driving the 32-bit output bus across the die with heavy wire load
and fanout produces slow edges. They are a symptom of the same
unregistered readback, not an independent problem.

**Congestion is ruled out (step 4).** Global route overflow is only
0.0084 (two tiles; top-0.5 % congestion 0.85), so this is logic depth
plus output loading, not a placement-congestion failure. The SDC itself
is correct for the interface: a 2,000 ps clock with 200 ps input and
output delays; the issue is the unregistered, mux-shared readback, not a
constraint bug.

## Fix applied (skill steps 5–6)

Fixes were considered in cost order:

- **Back end (cheap):** sizing/buffering can trim slew and some wire
  delay but cannot remove the structural mux depth, and 178 slew
  violations say the readback mux is fundamentally overloaded. A backend
  push would be fragile and would not address the root cause.
- **Constraints:** a `set_false_path` from the warp registers to
  `host_rdata_o` is justified by the mutual-exclusion proof above, but
  it leans on STA false-path semantics and leaves the deep structure in
  place; it masks rather than fixes.
- **RTL restructure (applied in v2):** give the host its own direct read
  of `words[host_row]` instead of routing it through the warp `read_row`
  mux. `host_row` is a direct input port, so `host_rdata_o` becomes a
  shallow, input-driven mux and the deep `instr_q → row` leg is removed
  from the output path. This is **function-preserving**: during a host
  read `read_row == host_row` (proven above), so the new expression is
  identical to the old one, and `host_rdata_o` stays combinational, which
  the testbench's `#1`-after-negedge sampling requires. The warp load
  path (`read_word`/`load_data`) is untouched. Function is re-verified
  with the testbench before P&R is re-run (skill step 6); see
  [v2](../v2/README.md) for the resulting WNS/Fmax. The claim was
  re-checked on 2026-12-10: the unchanged testbench also passes against
  a scratch copy of the tile with this v1 host path restored, at the
  same `$finish` time (1,891,000 ps) — see
  [simulation results](../../../results/README.md#simulation-results).

## How the routing DRC reached zero

The detailed router (TritonRoute) re-counts violations each optimization
pass. The [`bankedwarp_flow.log`](bankedwarp_flow.log) records the
`DRT-0199` countdown:

```
DRT-0199  Number of violations = 26889.   <- 1st optimization pass, mid-route
          Number of violations =  4211.
          Number of violations =  3039.
          Number of violations =    85.
          Number of violations =     7.
          Number of violations =     7.   (two guide/stubborn-tile passes)
          Number of violations =     0.   <- final, converged
```

The mid-route counts are transient; only the final `0` is the verdict,
and [`5_route_drc.rpt`](5_route_drc.rpt) is empty to confirm it. Routing
DRC (layout design-rule conflicts) is separate from the timing
`wns`/`tns` check: DRC is clean here, timing is not — the two are
reported independently and never conflated.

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
| [`2_floorplan_final.rpt`](2_floorplan_final.rpt) | Early timing and die sizing before CTS and routing (floorplan `wns max` prints 0.00 because nothing violates there; the real floorplan margin is worst slack +903.28 ps — the miss appears only after CTS/routing load the readback path). |
| [`bankedwarp_flow.log`](bankedwarp_flow.log) | Full stage transcript: area breakdown, power, antenna, PDN, and the routing-DRC countdown. |
| [`5_route_drc.rpt`](5_route_drc.rpt) | Empty after detailed routing converged to zero router violations. |
| [`6_finish.rpt`](6_finish.rpt), [`6_report.json`](6_report.json) | Finish timing and design metrics. Find `core_clock period_min`, `setup violation count`, and `max slew violation count` in the report; read `finish__timing__setup__ws`, `finish__timing__drv__max_slew`, and `finish__design__instance__area__stdcell` in the JSON. |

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
grep -E '^(wns max|tns max|setup violation count|hold violation count|max slew violation count)' \
  "$flow/reports/asap7/bankedwarp/base/6_finish.rpt"
grep -E 'DRT-0199|ANT-000[12]|PSM-0040|No orphan' "$ORFS_ROOT/bankedwarp_flow.log" | tail -7
```

For this v1 run expect `setup violation count 17`, `wns max -66.26`, and
`core_clock period_min = 2066.26 fmax = 483.97`. The
[annotated VerCore reports](../../../../vercore/pnr/REPORTS.md) explain the
same finish-report sections with printed examples.
