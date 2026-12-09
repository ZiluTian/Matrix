# BankedWarp physical design

[`config.mk`](../config.mk) uses the shared ASAP7 flow with
`banked_warp_tile` as the synthesis top. The four banks are described
in synthesizable RTL; this profile does not supply SRAM macros.
[`constraint.sdc`](../constraint.sdc) sets a 2,000 ps clock target
and 200 ps input/output delays.

## Archived runs: v1 missed, v2 met the target

Two runs are archived under [`runs/`](runs/README.md):

- [`runs/v1/`](runs/v1/README.md) — the initial run. It completed the
  full flow but **missed the target**: 17 setup violations (WNS
  −66.26 ps, Fmax 483.97 MHz), all localized to the unregistered
  `host_rdata_o` readback, which was routed through the warp load-address
  mux. The core itself met timing; the README root-causes the miss and
  proves the violating leg was functionally idle.
- [`runs/v2/`](runs/v2/README.md) — the run for the current RTL. The
  host readback was given its own direct read of `words[host_row]`
  (function-preserving; testbench PASS before the re-run), and the
  result is **0 setup and 0 hold violations** with worst slack
  +223.23 ps and Fmax **562.82 MHz** against the 2,000 ps target.

The 500 MHz target is therefore both a constraint and a measured,
archived result for this design: v2 meets it with 289 ps of period
margin.

## How to run and verify

From the repository root in WSL with the
[shared toolchain](../../../tools/README.md):

```bash
bash tools/run_synth.sh --design bankedwarp synth
bash tools/run_synth.sh --design bankedwarp
```

The first command produces `1_2_yosys.v` under
`$ORFS_ROOT/flow/results/asap7/bankedwarp/base/`, where `$ORFS_ROOT` is
your ORFS checkout (see `tools/run_synth.sh` for the resolution order;
on the pinned server it is
`~/.local/share/rtl-toolchain/ORFS`). The second runs through placement
and routing to `6_final.def` and `6_final.gds`, with reports under
`$ORFS_ROOT/flow/reports/asap7/bankedwarp/base/` and the flow transcript
at `$ORFS_ROOT/bankedwarp_flow.log`.

To verify a fresh run the same way the archive was verified:

```bash
flow="$ORFS_ROOT/flow"
grep -E '^(worst slack max|setup violation count|hold violation count|max slew violation count)' \
  "$flow/reports/asap7/bankedwarp/base/6_finish.rpt"
grep -E 'DRT-0199|ANT-000[12]|PSM-0040|No orphan' "$ORFS_ROOT/bankedwarp_flow.log" | tail -7
```

Expect `worst slack max 223.23`, zero setup and hold violations, zero
antenna and power-grid violations, and a final `DRT-0199 ... = 0`
routing-DRC count. The [report guide](../../vercore/pnr/REPORTS.md)
explains slack, timing paths, and violation counts.

A placement-only rerun (`--design bankedwarp place`) reported
**9,608 µm²** of design area at **46 % utilization**; the
[figure guide](../images/README.md#physical-floorplan) shows that
pre-route database with measured group areas.