# Architecture figures

- [`vercore_pipeline.png`](vercore_pipeline.png) shows the five pipeline stages,
  hazard controls, and the testbench memory boundary.
- [`floorplan_modules.png`](floorplan_modules.png) sizes blocks by
  hierarchy-preserving ASAP7 cell area. Block positions are illustrative.
  Actual placed instances and routing are in [`pnr/images/`](../pnr/images/).

## Generate and verify

From the repository root in WSL, with Matplotlib and the
[physical-design toolchain](../COMPANION_BOOK.md#2-setting-the-stage-environment-and-tools):

```bash
python3 tools/arch_diagram.py images/vercore_pipeline.png
bash tools/synth_hier.sh /root/vercore_hier.v
python3 tools/floorplan_modules.py /root/vercore_hier.v \
  /root/ORFS-may/flow/platforms/asap7/lef images/floorplan_modules.png
```

Check that the diagram shows IF → ID → EX → MEM → WB and places the
64 KiB RAM outside the core. The recorded area figure totals approximately
2,463 µm², with EX-MUL at 1,008 µm² (40.9%). See the
[RTL map](../rtl/README.md) and [area breakdown](../pnr/README.md#42-floorplan-views).
