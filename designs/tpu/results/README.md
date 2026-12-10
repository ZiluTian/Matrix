# TPU simulation and Pico-LLM results

[`simulation.log.txt`](simulation.log.txt) records the standalone
matrix tests. The unit test calculates `C[0,0] = -24` from its fixed
operands, then checks all other outputs and the transaction controls.

[`pico-llm.log.txt`](pico-llm.log.txt) records the two held-out prompts
run through Icarus and the full held-out evaluation using the
trained [checkpoint](../example/model.json). For each RTL prompt,
the host submitted 135 tiles and matched every integer product
and final logit against the CPU reference. The continuations are
`purr . <eos>` and `bark . <eos>`. Separately, the quantized CPU
model matched all 12 expected held-out continuations.

## What each check covers

The matrix unit test runs the five checks its PASS line names, in
one simulation. The `K = 0` launch must raise `done` and `error`
without setting `busy`; a 3-beat launch with fixed operands must
reproduce `C[0,0] = -24` for `[1,-2,3] · [4,5,-6]` and match a
scalar reference on all 16 cells even when two idle edges pause the
array between beats; and the restart launch must clear the previous
tile, run the widest legal `K = 255` with both ends of the signed
byte range, and land on sums as large as `255 × 16384 = 4,177,920`,
far inside the INT32 accumulator. Its drain check proves the
six-cycle drain directly: five idle edges with `busy` high, then
`done` on the sixth.

Each Pico-LLM prompt quantizes every operand on the host
(`scale = max |value| / 127`, entries rounded into ±127), sends the
integer products to the tile, and multiplies the INT32 sums by both
scales on the host. The accumulation is exact for this workload — an
8-bit product is at most 2¹⁴ in magnitude, so no sum can leave the
accumulator — and the CPU reference performs the same quantization,
which is why "INT32 products and final logits match CPU" is an exact
comparison rather than a tolerance. Each generated token costs 45
tiles (12 for `wq`/`wk`/`wv`, 12 for scores, value mixing, and
`wo`, 12 for the feed-forward layers, 9 for the vocabulary
projection), so a three-token continuation needs 135.

From the repository root in WSL:

```bash
bash tools/run_sim.sh tpu build/tpu.vvp
python3 designs/tpu/example/run_pico_llm.py --vvp build/tpu.vvp --prompt 'At night, a little cat can' --show-logits
python3 designs/tpu/example/run_pico_llm.py --vvp build/tpu.vvp --prompt 'In the garden, the small dog can' --show-logits
python3 designs/tpu/example/run_pico_llm.py --evaluate
```

Expect `tpu: PASS`, two `Pico-LLM: PASS` lines, `12/12 held-out
continuations match`, and `12/12 unseen-template continuations match`.
The two individual prompts use RTL. To cross-check all 24 prompts,
combine `--evaluate` with `--vvp build/tpu.vvp`.

## Artifacts

- [`simulation.log.txt`](simulation.log.txt): the unit-test run,
  ending `tpu: PASS (signed MACs, input stalls, restart, K=255,
  invalid K)` and `$finish` at 2,812,000 ps.
- [`pico-llm.log.txt`](pico-llm.log.txt): both prompts with
  `--show-logits` vocabulary scores at every step, the 12 held-out
  continuations, and `Pico-LLM validation: 12/12 held-out
  continuations match`. The current `--evaluate` adds three lines —
  recombination stress `12/12`, token accuracy `72/72` (100.0%),
  and the majority-token baseline `'<eos>'` at `24/72` (33.3%) —
  which a fresh training run with the bundled seed reproduces.

The [worked example](../example/README.md) traces one real model dot
product and explains what the comparisons cover.
