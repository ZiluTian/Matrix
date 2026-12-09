# TPU simulation and matrix interface

Run `bash tools/run_sim.sh tpu build/tpu.vvp` from the repository root
to execute [`tpu_tb.v`](tpu_tb.v). It checks all 16 signed results of
a 4-by-3 × 3-by-4 product against scalar dot products. The first
output, `C[0,0]`, is `1×4 + (−2)×5 + 3×(−6) = −24`.
The test inserts input stalls, checks the six drain edges, repeats
with `K=255` and extreme input bytes, and checks that `K=0` is rejected.

The same compiled testbench accepts `+matrix_in=PATH` and
`+matrix_out=PATH` when the Python host requests a tile. The input
file starts with decimal `K` and has `K` lines of two hexadecimal
32-bit words (`a_column_i b_row_i`) after it. The output file holds
16 hexadecimal accumulator words in row-major order. The
[shared host mapper](../example/tile_matmul.py) writes and reads these
files for [Pico-LLM](../example/run_pico_llm.py) and the
[matrix profiling lab](../example/MATMUL_LAB.md).

| Option | What it changes |
| --- | --- |
| `+matrix_stall=N` | Insert `N` rising edges with input valid low after the first accepted beat (if `K > 1`). The allowed range is 0–1000. |
| `+matrix_profile` | Print `TPU_PROFILE busy accepted stalled drain`, using pre-edge signals while `busy` is high. A ready/valid handshake counts as accepted; ready without valid counts as stalled; busy without ready counts as drain. |

The profile excludes the start edge and includes the completion edge.
See the
[recorded simulator output](../results/README.md) for the expected
pass lines.
