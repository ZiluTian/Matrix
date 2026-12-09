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

![Xorshift32 physical placement with state flip-flops, XOR/XNOR, and other logic areas](physical_floorplan.png)

The areas come from the initial run's `6_final.odb`. The blue state
group consists of the 32 `random_word` flip-flops. The XOR/XNOR group
identifies cells by library type; other gates from the xorshift chain
can be in the remaining logic group after mapping.
Use the [shared placement command](../../../tools/README.md#color-placement-by-logic-block)
with `profile=rng`, `stage=6_final`, and `label=post-route`.
The [run archive](../pnr/runs/initial/README.md) has the raw layout
and timing reports.
