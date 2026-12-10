# TPU microarchitecture

This page documents how [`tpu_tile`](rtl/tpu_tile.v) is built: the
4×4 output-stationary array, the input skew lines that make the
systolic timing work, the beat/drain control, and the resources. The
[user overview](README.md) explains what a matrix-multiply unit is
for; the [matmul lab](example/MATMUL_LAB.md) runs one end to end.

![TPU microarchitecture: input beats carry four A bytes into per-lane skew delay registers and four B bytes into matching delays; A hops east through each row of the 4x4 output-stationary array, B hops south through each column, every cell keeps its own dot-product sum, and a beat/drain counter generates the shared step](images/microarchitecture.svg)

## Module hierarchy

```text
tpu_tile                           rtl/tpu_tile.v
├── skew[0:3]                      per-lane input delay registers
│   │                              (a_delay/b_delay, lane L holds L bytes)
├── rows[0:3] × columns[0:3]       16 processing elements
│   └── systolic_mac u_mac         rtl/systolic_mac.v
└── control                        beats_left, drain_count,
                                   busy_o, done_o, error_o
```

Each accepted input beat carries `a_column_i` (four signed bytes —
one column of A) and `b_row_i` (four signed bytes — one row of B).
`k_i` says how many beats the launch will accept.

## The processing element: output-stationary

`systolic_mac` is 26 lines
([systolic_mac.v](rtl/systolic_mac.v)):

```verilog
wire signed [15:0] product = a_i * b_i;
always @(posedge clk)
    if (clear_i)      begin a_o <= 0; b_o <= 0; sum_o <= 0; end
    else if (step_i) begin
        a_o   <= a_i;          // operand hops east
        b_o   <= b_i;          // operand hops south
        sum_o <= sum_o + sign_extend(product);
    end
```

- **Output-stationary**: `sum_o` never leaves its cell; only the
  operands move. PE `(row, col)` accumulates `A[row, k] * B[k, col]`
  over every beat `k`, so after the drain `sums[4*row+col]` holds
  `C[row, col]`.
- Signed 8-bit × signed 8-bit → 16-bit product, sign-extended into a
  32-bit signed accumulator. Even the widest launch the 8-bit `k_i`
  allows (`K = 255` beats) cannot overflow it: |product| ≤ 2¹⁴, and
  255 × 2¹⁴ = 4,177,920 ≪ 2³¹ — the unit test computes that exact
  product at both ends of the signed byte range and checks all 16
  cells against it.
- Every PE shares one `step_i`; a cycle without `step` freezes the
  whole array (operands and sums hold).

## The skew lines: why beats arrive staggered

For `A[row,k] × B[k,col]` to meet at PE `(row,col)` on the same edge,
the input skews must cancel the different hop counts: the A byte for
row `r` waits `r` beats and the B byte for column `c` waits `c`
beats, so both reach PE `(r,c)` exactly `r + c` beats after the
input beat carrying them — the standard systolic triangle. The tile
builds this
with explicit delay registers instead of relying on wire delays
([tpu_tile.v](rtl/tpu_tile.v#L36-L63)):

- Lane 0 feeds PEs in row/column 0 directly (`a_edge[0]`, `b_edge[0]`).
- Lane `L` (1–3) passes its bytes through `L` pipeline stages
  (`a_delay[0..L-1]`, `b_delay[0..L-1]`), so `a_edge[L]`/`b_edge[L]`
  appear `L` beats after the input beat.
- Within the array, `a_hop[row][col]` carries A eastward (one PE hop
  per column) and `b_hop[row][col]` carries B southward (one PE hop
  per row).

The deepest operand path is therefore 3 skew stages + 3 array hops =
**6 cycles** from input beat to the last PE to consume it — which is
exactly what the drain counts.

## Beat and drain control

One small FSM in `tpu_tile`
([tpu_tile.v](rtl/tpu_tile.v#L78-L104)):

| Signal | Rule |
| --- | --- |
| `launch` | `start_i && !busy_o`; loads `beats_left <= k_i`, clears `drain_count` |
| `input_ready_o` | `busy_o && beats_left != 0 && !reset` — the producer may only push while beats remain |
| `step` | `busy_o && (beats_left == 0 || input_valid_i)` — the array advances on every accepted beat, and keeps advancing during drain even with no input |
| drain | after the last beat, `drain_count` counts 0…5 (`LAST_DRAIN = 5`); at 5, `busy_o <= 0` and `done_o` pulses for one cycle |

Two details worth knowing:

- **Drain inserts zeros.** During drain `input_ready_o` is low, so
  `a_byte`/`b_byte` are forced to 0; the trailing zeros flow through
  the array adding nothing while the real last operands finish their
  hops. Six drain cycles cover the 6-cycle deepest path.
- **`k_i = 0` is an error launch**: `busy_o` stays 0 and `done_o` and
  `error_o` both pulse on the launch edge. The testbench checks it.

Results are read combinationally after `done_o`: `result_index_i[3:0]`
selects `sums[4*row+col]` — the host walks the 16 outputs one index at
a time ([tb/tpu_tb.v](tb/tpu_tb.v) reads them back and compares
against a scalar reference).

## Pipelining and throughput

Steady state accepts **one beat per clock**: while beat `k` is being
accumulated, beat `k+1`'s operands enter the skew lines. A `K`-beat
matmul therefore takes `K + 6` active cycles (K beats + 6 drain) plus
the launch edge. The [matmul lab](example/MATMUL_LAB.md) drives the
RTL tile through [`run_matmul.py`](example/run_matmul.py), whose
`--profile` CSV records `busy_cycles`, `accepted_beats`,
`stall_cycles`, and `drain_cycles` per tile — how the archived run
accounts for every cycle of a matmul.

## Resources

From the archived ASAP7 synthesis report
([`pnr/runs/initial/synth_stat.txt`](pnr/runs/initial/synth_stat.txt)):

| Quantity | Value | Where it comes from |
| --- | --- | --- |
| Total cells | 11,954 | synthesis statistics |
| Cell area | 1,411.46 µm² | `Chip area for module '\tpu_tile'` |
| Flops (`DFFHQx4`) | 814 | the mapped netlist ([`6_final.v`](pnr/runs/initial/6_final.v)) accounts for every one: 512 sum bits (16 PE × 32) + 96 + 96 operand bits — only the 12 PEs in columns 0–2 forward `a_o` and only those in rows 0–2 forward `b_o`, the edge cells' hops go nowhere — + 48 + 48 skew bits (lane `L` waits `L` beats) + 14 control bits |
| Ports | 13 (116 bits) | the wide `a_column_i`/`b_row_i`/`result_o` buses are why port count is small but port width is large |

The array is compute-dense but control-light: no fetch, no decode, no
arbitration — every cell does the same multiply-accumulate, and the
only sequencing logic is the beat counter and drain counter above.

## Trace one product through the array

The [matmul lab](example/MATMUL_LAB.md) runs a full 4×4 case. The
timing rule the skew lines implement: `A[r,k]` (skewed by `r`, then
hopping east `c` columns) and `B[k,c]` (skewed by `c`, then hopping
south `r` rows) both reach PE `(r, c)` exactly `r + c` cycles after
the input beat carrying them. The single-product trace for `C[1,2]`
from beat `k = 0`:

1. The input beat carries `A[:,0]` in `a_column_i` and `B[0,:]` in
   `b_row_i`. PE `(1,2)` consumes `A[1,0]` and `B[0,2]`. `A[1,0]`
   lives in byte lane 1 (one skew cycle) then hops east two columns
   (two cycles); `B[0,2]` lives in byte lane 2 (two skew cycles) then
   hops south one row (one cycle). Both arrive at PE `(1, 2)` on the
   same edge, three cycles after the beat — the `r + c` rule.
2. PE `(1,2)` computes `A[1,0] * B[0,2]` and adds it to `sum_o` on
   that edge; the operands hop on (A east to `(1,3)`, B south to
   `(2,2)`).
3. Beats `k = 1…K-1` repeat; after the last accepted beat the drain
   lets the in-flight operands finish. `result_index_i = 6`
   (`4*1+2`) then reads `C[1,2]`.

## Related pages

- [Design overview](README.md) — what the tile computes.
- [RTL guide](rtl/README.md) — module contracts.
- [Matmul lab](example/MATMUL_LAB.md) — the runnable end-to-end case.
- [Results](results/README.md) — recorded simulation and profiling output.