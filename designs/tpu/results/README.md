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

From the repository root in WSL:

```bash
bash tools/run_sim.sh tpu build/tpu.vvp
python3 designs/tpu/example/run_pico_llm.py --vvp build/tpu.vvp --prompt 'At night, a little cat can' --show-logits
python3 designs/tpu/example/run_pico_llm.py --vvp build/tpu.vvp --prompt 'In the garden, the small dog can' --show-logits
python3 designs/tpu/example/run_pico_llm.py --evaluate
```

Expect `tpu: PASS`, two `Pico-LLM: PASS` lines, and `12/12 held-out
continuations match`. The
[worked example](../example/README.md) traces one real model dot
product and explains what the comparisons cover.
