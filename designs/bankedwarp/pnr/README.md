# BankedWarp physical design

[`config.mk`](../config.mk) uses the shared ASAP7 flow with
`banked_warp_tile` as the synthesis top. The four banks are described
in synthesizable RTL; this profile does not supply SRAM macros.
[`constraint.sdc`](../constraint.sdc) sets a 2,000 ps clock target
and 200 ps input/output delays.

From the repository root in WSL with the
[shared toolchain](../../../tools/README.md):

```bash
bash tools/run_synth.sh --design bankedwarp synth
bash tools/run_synth.sh --design bankedwarp
```

The first command produces `1_2_yosys.v` under
`/root/ORFS-may/flow/results/asap7/bankedwarp/base/` by default.
The second runs through placement and routing to `6_final.def` and
`6_final.gds`. A placement-only rerun (`--design bankedwarp place`)
reported **9,608 µm²** of design area at **46% utilization**. The
[figure guide](../images/README.md#physical-floorplan) shows that
pre-route database with measured group areas. Inspect `6_finish.rpt`
in the corresponding `reports/` tree for achieved timing. The
[report guide](../../vercore/pnr/REPORTS.md) explains slack, timing
paths, and violation counts. The 500 MHz clock is a constraint, not a
measured result for this design.
