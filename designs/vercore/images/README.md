# Architecture figures

These figures answer two different questions: **what happens to an
instruction?** and **which blocks account for the most cell area?**
For actual positions of cells and wires, see the
[physical-layout images](../pnr/images/README.md).

## Pipeline and memory: follow one instruction

![VerCore pipeline and memory diagram](vercore_pipeline.png)

Read the five columns from left to right. The dark bars between them are
**pipeline registers**: at a clock edge they hand the instruction's data
and control bits to the next stage.

| Column | How to read it for `lw a5, 0(a5)` |
| --- | --- |
| IF — instruction fetch | Read the instruction at the program counter (`pc_q`); compute the next sequential address (`PC+4`). |
| ID — instruction decode | Identify a load, read the register holding the base address, and extract the encoded offset (`0`). |
| EX — execute | The ALU adds base and offset. For a `mul` instruction, the multiplier supplies the result instead. |
| MEM — memory | Read the data at the address calculated in EX. |
| WB — writeback | Select the loaded value and write it to `a5` in the register file. |

- **Lavender arrows** group instruction fetch, memory, writeback, and
  bypass connections. The bypass arrow points backward because a result
  from a later stage can supply an operand to ID before the register file
  is written. `EX > MEM > WB` is the priority when multiple stages can
  supply the same operand.
- **Dashed red arrows** show control changes. A dependent load can
  hold the PC and insert a bubble; a taken branch redirects the PC;
  a multiply pauses the pipeline while its result is pending.
- **Pink blocks** store values. The register file is inside the cream
  core boundary. The 64 KiB RAM is in the blue testbench memory area,
  outside the synthesized core. The gray strip shows simulation-only
  operations: load bytes into RAM and compare ordered WB register-write
  events with Spike.

The figure shows connections and stage order, not physical distances or
the number of cycles taken by the program. Follow the
[worked example](../example/README.md) to see the hazards on real instructions.

## Logical floorplan: compare module areas

![VerCore module-level area diagram](floorplan_modules.png)

Use the **printed numbers** inside each block: mapped cell count, total
cell area in µm², and share of the hierarchical synthesis total. The
red EX-MUL block is 1,008 µm² (40.9%), and the teal register file is
813 µm² (33.0%). The label on the dashed frame gives the top-level
logic's share, including the pipeline registers and hazard control.

The larger modules are drawn wider for readability, but width and
position are illustrative. `EX ALU` and `EX MUL` are two units within
execute, not two stages an instruction must traverse. The area labels
refer to cells before placement and routing; they do not include whitespace
or say where cells were placed. The
[stage-colored placement map](../pnr/images/README.md#find-where-cells-were-placed)
answers that question.

## Physical floorplan

![VerCore standard-cell placement on ASAP7 after place and route](../pnr/images/final_placement.webp.png)

This OpenROAD image shows actual cell positions with routing hidden.
Compare it with the [stage-colored placement map](../pnr/images/README.md#find-where-cells-were-placed)
and the [physical-design walkthrough](../pnr/README.md#42-floorplan-views).
The module-area rectangles above summarize the RTL; the cells here
are distributed by the placer.

## Generate and verify

From the VerCore design directory in WSL, with Matplotlib and the
[physical-design toolchain](../../../COMPANION_BOOK.md#2-setting-the-stage-environment-and-tools):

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
