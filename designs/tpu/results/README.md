# TPU simulation and mini-LLM results

[`simulation.log.txt`](simulation.log.txt) records the standalone
matrix tests. The unit test calculates `C[0,0] = -24` from its fixed
operands, then checks all other outputs and the transaction controls.

[`mini-llm.log.txt`](mini-llm.log.txt) records both prompts using the
trained [example checkpoint](../example/model.json) and Icarus.
For each prompt, the host submitted 36 tiles and matched every
integer product and final logit against the CPU reference. The
continuations are `purr . <eos>` and `bark . <eos>`.

From the repository root in WSL:

```bash
bash tools/run_sim.sh tpu build/tpu.vvp
python3 designs/tpu/example/run_mini_llm.py --vvp build/tpu.vvp --prompt 'the cat can' --show-logits
python3 designs/tpu/example/run_mini_llm.py --vvp build/tpu.vvp --prompt 'the dog can' --show-logits
```

Expect `tpu: PASS` and two `mini-LLM: PASS` lines. The
[worked example](../example/README.md) traces one real model dot
product and explains what the comparisons cover.
