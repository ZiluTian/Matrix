# TPU RTL and interface

[`tpu_tile.v`](tpu_tile.v) instantiates 16
[`systolic_mac`](systolic_mac.v) cells, each with an 8-bit horizontal
operand register, an 8-bit vertical operand register, and a 32-bit
accumulator. The organization is **output-stationary**: operands
move, while each cell keeps its result until the next transaction.

## Multiply a tile

For a tile of `C = A × B`, provide four rows of `A` and four columns of
`B`. They share an inner dimension `K`. One input beat holds one column
of `A`, `A[:,k]`, and one row of `B`, `B[k,:]`, for the same `k`.
The lowest eight bits of each bus hold row or column 0. All bytes
are signed two's-complement.

1. Assert synchronous `reset` at a rising edge before use. Then pulse
   `start_i` with `k_i` in `1..255` while idle to clear the cells and
   begin. An idle launch with `K=0` pulses `done_o` and `error_o`;
   a start while busy is ignored.
2. Supply the `K` beats in order. A beat is accepted on a rising
   edge when `input_valid_i && input_ready_o`. If valid is low while
   the tile is waiting for a beat, the entire array pauses, preserving
   the alignment of all in-flight operands.
3. After the final beat, the tile feeds zeros for six drain edges.
   Then `busy_o` drops and `done_o` pulses for one cycle. Read each
   result through `result_index_i = 4 × row + col`. The addressed word
   is available combinationally and stays there until the next reset
   or launch clears the cells. Read valid results after completion.

## Why the operands meet

The row `r` input and column `c` input start with delays of `r` and `c`
enabled steps respectively. `A[r,k]` then travels another `c` hops
and `B[k,c]` another `r` hops. Both reach cell `(r,c)` at step
`k + r + c`, counting the first accepted beat as step zero. The
farthest cell `(3,3)` needs six steps after the final input beat.
The [array diagram](../images/README.md) and [worked example](../example/README.md)
give a concrete dot product to trace.
