# Lab: map your own matrix onto the TPU and count cycles

Start with [the matrix workload](edge_tiles.json). It multiplies a
5×3 matrix `a` by a 3×5 matrix `b`. The output is 5×5, so it needs four
launches on a 4×4 array. This is the same mapper that Pico-LLM uses, with
small inputs you can replace and check by hand.

## Run the same input on CPU and RTL

From the repository root, use Python 3 for the reference and Icarus Verilog
for RTL. Set `--emit-dir` to a new directory when repeating the lab.

```bash
example=designs/tpu/example
bash tools/run_sim.sh tpu build/tpu.vvp --compile-only
python3 "$example/run_matmul.py" "$example/edge_tiles.json" > build/matmul-cpu.json
python3 "$example/run_matmul.py" "$example/edge_tiles.json" \
  --vvp build/tpu.vvp --emit-dir build/matmul-tiles \
  --profile build/matmul.csv > build/matmul-rtl.json
diff -u build/matmul-cpu.json build/matmul-rtl.json
```

Expect no diff. The first row is `[-24, -28, 14, -13, 378]`. Use your own
JSON object with keys `a` and `b`: each matrix must have nonempty, equal-length
rows, signed byte entries (`-128` to `127`), and a shared dimension `K`
between 1 and 255. Standard output is a JSON matrix in either mode. The CPU
path checks arithmetic; only the RTL path can report tile cycles.

## Follow bytes to the processing elements

[`tile_matmul.py`](tile_matmul.py) partitions the output by row and column
offsets `(0,0)`, `(0,4)`, `(4,0)`, and `(4,4)`. The first beat in
`build/matmul-tiles/tile-0-0.in` is `ff000401 f901fa04`. Reading each word
from least significant byte to most significant byte gives `a[0:4,0] =
[1,4,0,-1]` and `b[0,0:4] = [4,-6,1,-7]`. The DUT takes those words
on the same accepted edge. Its [input skew registers](../rtl/tpu_tile.v#L34-L62)
delay higher-numbered lanes before the array; at cell `(0,0)` the three
accepted pairs contribute `4`, `-10`, and `-18` to the sum `-24`.

The final launch, at `(4,4)`, uses only one output row and column. The host
zero-pads the remaining byte lanes, then copies only the requested one
result back. That cell computes `0×1 + 0×2 + (−128)×127 = −16256`.
`K` remains three for every launch.

The emitted `.in` files are directly replayable:

```bash
vvp build/tpu.vvp +matrix_in=build/matmul-tiles/tile-0-0.in \
  +matrix_out=build/tile-0-0.out +matrix_profile
head -1 build/tile-0-0.out
```

Expect `TPU_PROFILE 9 3 0 6` (busy, accepted, stalled, drain) and
`ffffffe8` (the 32-bit two's-complement encoding of `-24`).

## Change one thing and measure again

```bash
python3 "$example/run_matmul.py" "$example/edge_tiles.json" \
  --vvp build/tpu.vvp --stall-cycles 2 \
  --profile build/matmul-stalled.csv > build/matmul-stalled.json
diff -u build/matmul-rtl.json build/matmul-stalled.json
```

The testbench inserts two idle edges after the first beat of each tile.
No input is accepted during those edges, so the array's `step` is low
and the sums do not change. Read the two CSVs side by side:

| Per launch | Continuous input | Two inserted idle edges |
| --- | ---: | ---: |
| Accepted beats | 3 | 3 |
| Input stall cycles | 0 | 2 |
| Drain cycles | 6 | 6 |
| Busy cycles | 9 | 11 |
| Peak MAC slots (`16 × busy_cycles`) | 144 | 176 |

Useful multiply-accumulates (`rows × cols × K`) are 48, 12, 12, and 3
across the four launches. Dividing the total 75 by the summed peak slots
gives **13.0%** without stalls and **10.7%** with stalls. This is useful
work relative to peak array capacity during the measured edges; it is
not a count of how many cells switched. Padding, the fill/drain schedule,
and host stalls all affect the ratio.

The monitor samples the [testbench interface](../tb/README.md) just
before each rising edge. It excludes the start edge and includes the
edge that raises `done`. Summing the per-tile counts excludes idle gaps
between launches, host packing, simulator startup, and result readout.
The result is an RTL cycle measurement, not software runtime or physical
clock frequency. See the [physical archive](../pnr/README.md) for the separate
post-layout timing evidence.
