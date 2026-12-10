# TPU: a systolic tensor tile running a tiny Transformer

This design borrows the low-precision matrix multiply at the heart of
[Google's original Tensor Processing Unit](https://arxiv.org/abs/1704.04760).
A **4 × 4 systolic array** moves operands from cell to cell on each
enabled clock edge. Each cell multiplies two signed 8-bit numbers
and adds the product to its own 32-bit sum. Together the cells compute
a tile of a matrix product.

## Results at a glance

Every row is either a fresh rerun of the commands in
[Run the RTL and model](#run-the-rtl-and-model) or a number copied
from the archived [initial run](pnr/runs/initial/README.md). The
[evidence ledger](../STATUS.md) TPU row agrees with each figure;
where the ledger rounds, both values are shown.

| Check | Result | Where it comes from |
| --- | --- | --- |
| RTL matrix test | `tpu: PASS (signed MACs, input stalls, restart, K=255, invalid K)`; `C[0,0] = -24` for `[1,-2,3] · [4,5,-6]` | rerun of `bash tools/run_sim.sh tpu build/tpu.vvp` |
| Pico-LLM prompts | two `Pico-LLM: PASS` lines, 135 RTL tiles each; INT32 products and final logits match the CPU | rerun of the two prompt commands below |
| Timing target | 2,000 ps clock (500 MHz) with 200 ps input/output delays | [`constraint.sdc`](constraint.sdc) |
| Extracted timing | 0 setup and 0 hold violations; worst slack **+928.87 ps** | [`6_finish.rpt`](pnr/runs/initial/6_finish.rpt) |
| Frequency estimate | 1,071.13 ps minimum period, i.e. **933.59 MHz** (ledger: 933.6) | same report, `report_clock_min_period` |
| Signal quality | 0 slew, 0 fanout, and 0 capacitance violations | same report, `report_check_types` |
| Detailed-route DRC | router 0 (empty [`5_route_drc.rpt`](pnr/runs/initial/5_route_drc.rpt)); no flat KLayout DRC run | run archive |
| Vectorless power | **1.63 mW** estimate (ledger: 1.6 mW) | [`6_report.json`](pnr/runs/initial/6_report.json), `finish__power__total` |
| Static IR drop | 0.16% worst drop on VDD against the 0.77 V nominal rail (ledger: 0.2%) | [flow log](pnr/runs/initial/tpu_flow.log) IR report |
| Cell area | 1,411.46 µm² synthesized; 1,429.01 µm² post-route standard cells; 1,410.85 µm² in the plotted groups | [`synth_stat.txt`](pnr/runs/initial/synth_stat.txt), [`6_report.json`](pnr/runs/initial/6_report.json), [`placement_areas.csv`](images/placement_areas.csv) |

The three area figures answer three different questions, so do not
mix them. Synthesis maps the RTL to **1,411.46 µm²** of ASAP7 cells
(the number the book's appendix quotes); the post-route database then
reports **1,429.01 µm²** of standard cells — everything except
filler, which includes the 18.17 µm² of tap cells (623 instances)
the floorplan inserted; and the
[physical floorplan](images/README.md#physical-floorplan) plots
**1,410.85 µm²** in named groups because it excludes filler, tap, and
endcap cells. Read the checks separately: the empty DRC report and the
zero violation counts are geometry and electrical flags, while the
extracted STA is the timing evidence — here the design meets its
2,000 ps target with 928.87 ps to spare on the worst path, and the
933.59 MHz estimate says how much faster it could run.

![TPU logical floorplan: A moves right, B moves down, and each of sixteen cells holds one dot product](images/tpu_array.svg)

### Physical floorplan

![TPU placement colored by named MAC rows, input skew registers, and controller state, with measured cell areas](images/physical_floorplan.png)

The colored cells are placed standard cells from the post-route ASAP7
run. On the 64.005 × 64.005 µm die (the `DIEAREA` in
[`6_final.def`](pnr/runs/initial/6_final.def)), each complete named
MAC row occupies
**67.07 µm²** (row 3, with fewer mapped cells, **55.40 µm²**), input
skew registers **34.99 µm²**, controller state **5.10 µm²**, and
clock-tree cells **22.63 µm²**. Cells with no group-specific name
after synthesis make up the **1,091.52 µm²** gray area. The plotted
groups total **1,410.85 µm²**; filler, tap, and endcap cells are
excluded. The [figure guide](images/README.md#physical-floorplan)
explains the areas.
The plotter reads [`placement_groups.json`](placement_groups.json) to
identify the four MAC rows, input skew registers, and controller state.

Start with the [Pico-LLM worked example](example/README.md). The toy
Transformer trains on 72 sentences and completes held-out phrasings
such as `At night, a little cat can` with `purr .`. It passed all 12
held-out completion checks on the quantized CPU model. For the two
RTL prompts, the tile computes every matrix product. A Python host
handles the surrounding inference, including embeddings, quantization,
causal softmax, ReLU, and token selection. This is a small educational
accelerator tile, with no Google binary interface or attached memory.

| Folder | What to find there |
| --- | --- |
| [`MICROARCH.md`](MICROARCH.md) | Module hierarchy, skew timing, beat/drain control, and resources. |
| [`rtl/`](rtl/README.md) | Array interface, operand packing, and timing. |
| [`tb/`](tb/README.md) | Matrix unit tests and the file interface used by the model driver. |
| [`example/`](example/README.md) | Trained model, inference driver, exact commands, and walkthrough. |
| [`images/`](images/README.md) | Logical array and [physical floorplan](images/README.md#physical-floorplan). |
| [`results/`](results/README.md) | Recorded matrix and next-token checks. |
| [`pnr/`](pnr/README.md) | ASAP7 synthesis and physical-design commands. |

## Files the runners read

The shared runners find these profile files directly in `designs/tpu/`.
The underlying hardware and testbench are kept in their own folders.

| File | What it contains and who uses it |
| --- | --- |
| [`rtl.f`](rtl.f) | Repository-relative paths for the multiply-accumulate cell and tile. Icarus and ORFS both use these hardware sources. |
| [`sim.f`](sim.f) | The path to `tb/tpu_tb.v`. Icarus includes it for both the self-checking matrix test and model-driven simulation. |
| [`sim.top`](sim.top) | `tpu_tb`, the testbench module `run_sim.sh` selects with `iverilog -s`. |
| [`config.mk`](config.mk) | The file `run_synth.sh --design tpu` passes to ORFS. It selects hardware top `tpu_tile`, ASAP7, the `tpu` output nickname, the RTL list, and floorplan settings. |
| [`constraint.sdc`](constraint.sdc) | The timing file used by ORFS: 2,000 ps on `clk` and 200 ps I/O delays. Simulation uses the testbench's separate clock. |

## Run the RTL and model

From the repository root in WSL with Icarus Verilog and Python 3:

```bash
bash tools/run_sim.sh tpu build/tpu.vvp
python3 designs/tpu/example/run_pico_llm.py --vvp build/tpu.vvp --prompt 'At night, a little cat can'
```

Expect `tpu: PASS` and `Pico-LLM: PASS`. The second command runs all
of the prompt's matrix tiles through Icarus and checks their integer
results and the model's final logits against a CPU calculation.
