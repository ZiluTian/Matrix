# RNG figures

## Logical datapath

![Xorshift32 state and feedback](rng_datapath.svg)

Read left to right through the three shift-and-XOR stages. Each stage
combines its input with a shifted copy of itself. The next-state
selector chooses the resulting word when `enable` is high, the seed
when `seed_load` is high, or `1` when reset is asserted. With all three
controls low, the register keeps its current word.

Only the `random_word` register stores state. The feedback line brings
the current word to the shift logic for the next calculation.
[`rng_datapath.svg`](rng_datapath.svg) is the editable diagram; box
positions and sizes are illustrative. Follow the
[worked sequence](../example/README.md#1-compute-the-first-word-by-hand)
to check each stage's value for seed `1`.

## Physical floorplan

![Xorshift32 standard-cell placement on the 40 by 40 micron ASAP7 die](../pnr/runs/initial/final_placement.webp.png)

The outlines show actual cells in the initial ASAP7 run after place
and route, with wires hidden. The [run archive](../pnr/runs/initial/README.md)
has the layout, generation commands, and timing reports.
