# TPU: a systolic tensor tile running a tiny Transformer

This design borrows the low-precision matrix multiply at the heart of
[Google's original Tensor Processing Unit](https://arxiv.org/abs/1704.04760).
A **4 × 4 systolic array** moves operands from cell to cell on each
enabled clock edge. Each cell multiplies two signed 8-bit numbers
and adds the product to its own 32-bit sum. Together the cells compute
a tile of a matrix product.

![TPU logical floorplan: A moves right, B moves down, and each of sixteen cells holds one dot product](images/tpu_array.svg)

### Physical floorplan

![TPU placement colored by named MAC rows, input skew registers, and controller state, with measured cell areas](images/physical_floorplan.png)

The colored cells are placed standard cells from the post-route ASAP7
run. On the 64 × 64 µm die, each complete named MAC row occupies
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
