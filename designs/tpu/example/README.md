# Worked example: Pico-LLM completes sentences on the TPU tile

For a smaller first experiment, [run and profile your own matrix](MATMUL_LAB.md).
That lab shows the packed beats and cycle counts using the same host mapper
as Pico-LLM.

This is a small, trained **decoder-only Transformer**. A decoder
predicts the next token from earlier tokens; this example chooses the
highest-scoring token, appends it, and repeats. To keep the workload
readable, words and punctuation marks are separate tokens, the
vocabulary has 36 tokens, and the model sees at most eight tokens
at a time. Pico-LLM learns patterns in a synthetic animal-sound corpus.
The held-out prompts below recombine familiar words and phrasing.

## 1. Run the two prompts

From the repository root in WSL, with Icarus Verilog and Python 3:

```bash
bash tools/run_sim.sh tpu build/tpu.vvp
python3 designs/tpu/example/run_pico_llm.py --vvp build/tpu.vvp --prompt 'At night, a little cat can' --show-logits
python3 designs/tpu/example/run_pico_llm.py --vvp build/tpu.vvp --prompt 'In the garden, the small dog can'
```

Expect these continuation lines and an RTL comparison pass for each
prompt:

```text
Pico-LLM: PASS (135 RTL tiles; INT32 products and final logits match CPU)
prompt: At night, a little cat can
generated: purr . <eos>

Pico-LLM: PASS (135 RTL tiles; INT32 products and final logits match CPU)
prompt: In the garden, the small dog can
generated: bark . <eos>
```

`<eos>` marks the end of the sentence. `--show-logits` also prints
the score for every token at each step. For the first cat prediction,
`purr=33.577` beats `quack=27.494` and the rest of the vocabulary.
The [recorded log](../results/pico-llm.log.txt) contains both prompts
and the full held-out evaluation.
Omit `--vvp` to run the same quantized model on the CPU only.

## 2. Follow the data through the decoder

For `At night, a little cat can`, the first context is
`[<bos>, at, night, ",", a, little, cat, can]`. `<bos>` marks the
beginning. The [tokenizer](corpus.py) lowercases the prompt and
keeps the comma as a separate token. The model looks up an
eight-number embedding for each token, adds a position embedding,
and processes the resulting 8 × 8 matrix:

| Stage | Matrix work sent to the tile | Work done by the Python host |
| --- | --- | --- |
| Make queries, keys, and values | Multiply embeddings by `wq`, `wk`, and `wv`. | Look up token and position embeddings. |
| Causal self-attention | Multiply queries by transposed keys to get scores, then multiply attention probabilities by values. | Scale scores, mask future tokens, and use softmax to turn allowed scores into probabilities. |
| Mix features | Apply attention output matrix `wo`, then run the 8 → 16 → 8 feed-forward layers `w1` and `w2`. | Add the inputs back via residual connections and apply ReLU (set negative values to zero) between the two feed-forward layers. |
| Predict one token | Multiply the final token's eight features by the 8 × 36 vocabulary matrix. | Pick the highest score, append that token, and keep only the last eight tokens for the next step. |

Before each product the host scales each operand matrix to signed
INT8 values. The array accumulates exactly in INT32; the host then
multiplies the integer results by both input scales to restore their
approximate floating-point magnitudes. The model is one attention
head and one block, with no normalization layers or key/value cache.

## 3. Trace one real dot product

In the first cat prediction, consider **row 3, column 0 of the query
matrix**. Row 3 comes from the comma token at position 3 (counting
from zero). After adding its token and position embeddings and
applying the operand scale, its integer features are
`[-63, -49, -127, -32, -66, 39, -95, 6]`. Column 0 of the
quantized query weights is `[-7, 32, 40, -57, 29, -36, -20, 26]`.
These arrays come from
[`model.json`](model.json) and the `quantize` operation in
[`run_pico_llm.py`](run_pico_llm.py).

| Inner index `k` | Signed product in cell `(3,0)` | Running INT32 sum |
| --- | --- | --- |
| 0 | `−63 × (−7) = 441` | `441` |
| 1 | `−49 × 32 = −1568` | `−1127` |
| 2 | `−127 × 40 = −5080` | `−6207` |
| 3 | `−32 × (−57) = 1824` | `−4383` |
| 4 | `−66 × 29 = −1914` | `−6297` |
| 5 | `39 × (−36) = −1404` | `−7701` |
| 6 | `−95 × (−20) = 1900` | `−5801` |
| 7 | `6 × 26 = 156` | `−5645` |

The [array figure](../images/README.md) shows why these operands meet
at `(3,0)`: row 3's first `A` byte starts three steps late, and column
0's first `B` byte takes three steps to move down. Both reach the
cell at step 3. The following pairs reach it at steps 4 through 10.
The host reads the sum through result index `4 × 3 + 0 = 12`,
then applies the two operand scales to get approximately `−0.7020`.

The driver slices larger products into 4 × 4 output tiles and
pads partial output tiles with zeros. The vocabulary projection uses
nine tiles, each with one useful output row and four token columns.
At context length eight, the query, key, and value projections use
12 tiles total; attention scores, value mixing, and the attention
output use another 12. The feed-forward layers use another 12.
With the nine vocabulary tiles, that's 45 per token and 135 per
three-token continuation. Every useful integer output is checked
against a separate scalar CPU dot product, and both paths must produce
identical logits and tokens.
This validates the quantized inference and RTL data flow. It does not
measure language quality, clock-speed performance, or accuracy
against the original floating-point training model.

## 4. Where the model came from

[`corpus.py`](corpus.py) defines six animal/sound pairs and 12
sentence patterns. The **72 training sentences** include statements,
questions, and clauses such as `When it is quiet, the owl can hoot.`
[`train_pico_llm.py`](train_pico_llm.py) learns to predict the next
token from each prefix, up to the eight-token context limit. That
produces **558 training targets**. The trainer uses a fixed
initialization seed, NumPy, and 600 optimizer steps. The checkpoint
in [`model.json`](model.json) is included, so inference does not
need NumPy or network access.

Two different phrasings per animal are held out. For example,
training includes `At night, the cat can purr.` and
`A little cat can purr.`, while validation uses
`At night, a little cat can`. To score all 12 held-out prompts with
the quantized CPU model:

```bash
python3 designs/tpu/example/run_pico_llm.py --evaluate
```

Expect `Pico-LLM validation: 12/12 held-out continuations match`.
Each match requires the exact sound token, the period, and `<eos>`.
A second set of 12 prompts uses templates that never appear verbatim in
training, such as `When it is quiet, a little cat can` and
`Listen: a small cat can`. Every word is still in the vocabulary, so this
is a **recombination** test; expect
`Pico-LLM recombination stress: 12/12 unseen-template continuations match`.
These templates were selected after inspecting this checkpoint's
behavior and serve as a regression set, rather than a blind evaluation.
The same command prints token accuracy and a majority-token baseline
(`'<eos>'`, 24/72 = 33.3%) for comparison with the 72/72 model score.
Add `--vvp build/tpu.vvp` to evaluate the same prompts through the tile
and compare every matrix product and the generated logits with the CPU.

This tests recombination of words and patterns in the synthetic
corpus, not open-ended language ability. An animal, sound, or word that
never appears in training is outside the default checkpoint's vocabulary.
The checkpoint records the reproducible setup:
seed 7, 600 steps, 72 sentences, 558 targets, and a final loss of
`0.554302` per target.

To try a fresh training run with NumPy installed:

```bash
mkdir -p build
python3 designs/tpu/example/train_pico_llm.py --output build/tpu-model.json
python3 designs/tpu/example/run_pico_llm.py --model build/tpu-model.json --evaluate
```

With the default settings expect a training loss of approximately
`0.5543` per target and the same held-out completions. `--seed` defaults
to 7, the seed behind the checked-in checkpoint. The checkpoint records
its seed, step count, corpus size, and loss under `metadata`, so a
regenerated model can be compared without guessing those values. Training
runs on the CPU; the tile is used for inference.

To see the closed-vocabulary limit directly, train a second checkpoint
without any owl/hoot sentences:

```bash
python3 designs/tpu/example/train_pico_llm.py --hold-out owl --output build/tpu-no-owl.json
python3 designs/tpu/example/run_pico_llm.py --model build/tpu-no-owl.json --evaluate
```

The four owl prompts are reported as outside the vocabulary and counted
as misses. This illustrates a tokenizer boundary: the model cannot
represent the held-out animal or produce its sound.
With seed 7, the smaller checkpoint matches 18 of 24 continuations
and 56 of 72 tokens, including the unsupported prompts in the denominator.
