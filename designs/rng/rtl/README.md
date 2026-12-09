# RNG RTL and interface

[`xorshift32_rng.v`](xorshift32_rng.v) contains one 32-bit state
register, exposed as `random_word`. Read the following table from top
to bottom; the first true condition wins at a rising edge of `clk`.

| Condition | New `random_word` |
| --- | --- |
| `reset` is high | `0x00000001` |
| `seed_load` is high and `seed` is nonzero | The exact `seed` word |
| `seed_load` is high and `seed` is zero | `0x00000001` |
| `enable` is high | The next xorshift word |
| All controls are low | The old word |

Reset is active high and synchronous. Assert reset or load a seed at
a rising edge before sampling the output. A seed-load edge shows the
seed itself; the next enabled edge with `seed_load=0` shows the first
generated word. A zero seed is replaced because all three XORs would
otherwise leave zero unchanged forever.

The shifts are unsigned and all intermediates are 32 bits. A left
shift discards bits beyond bit 31. `>>` fills vacated high bits with
zeros. The [worked example](../example/README.md) traces these
intermediates and the [testbench](../tb/README.md) checks the output
after each relevant edge.
