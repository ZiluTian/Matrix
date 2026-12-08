# VerCore flow profile

`rtl.f` lists the synthesized core. `sim.f` adds the testbench and the
64 KiB RAM model that is outside the synthesized core. `sim.top` selects
`vercore_tb`. `config.mk` imports the original
[ASAP7 settings and SDC](pnr/config/README.md).

From the VerCore design directory in WSL:

```bash
bash tools/run_test.sh hello
bash ../../tools/run_synth.sh --design vercore synth
```

The first command should show `RESULT: PASS`, `cycles=29 insns=24
writes=16 CPI=1.2083`, and `mismatches=0`. The second builds the gate-level
netlist at `/root/ORFS-may/flow/results/asap7/vercore/base/1_2_yosys.v`.
This is the repository's current [default profile](../default.profile);
the explicit flag above works even if the default changes. The archived
experiments remain in [`pnr/runs/`](pnr/runs/README.md).
Fresh synthesis reads the same RTL directly from the repository, so a
new mapped netlist need not match the historical archive byte for byte.
Use a separate run and measure PPA again before comparing new results
with the archived v1 or v2 numbers.
