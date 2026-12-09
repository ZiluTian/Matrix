# Worked example: complete a sentence with the TPU tile

This is a small, trained **decoder-only Transformer**. A decoder
predicts the next token from earlier tokens; this example chooses the
highest-scoring token, appends it, and repeats. To keep the workload
readable, each word and punctuation mark is a token, there are nine
tokens in the vocabulary, and the model sees at most four tokens
at a time. This is a miniature of the model architecture. It learns
two toy sentences and has no general language capability.

## 1. Run the two prompts

From the repository root in WSL, with Icarus Verilog and Python 3:

```bash
bash tools/run_sim.sh tpu build/tpu.vvp
python3 designs/tpu/example/run_mini_llm.py --vvp build/tpu.vvp --prompt 'the cat can' --show-logits
python3 designs/tpu/example/run_mini_llm.py --vvp build/tpu.vvp --prompt 'the dog can'
```

Expect these continuation lines and an RTL comparison pass for each
prompt:

```text
mini-LLM: PASS (36 RTL tiles; INT32 products and final logits match CPU)
prompt: the cat can
generated: purr . <eos>

mini-LLM: PASS (36 RTL tiles; INT32 products and final logits match CPU)
prompt: the dog can
generated: bark . <eos>
```

`<eos>` marks the end of the sentence. `--show-logits` also prints
the score for every token at each step. For the first cat prediction,
`purr=75.289` beats `bark=61.921` and the rest of the vocabulary.
The [recorded log](../results/mini-llm.log.txt) contains both prompts.
Omit `--vvp` to run the same quantized model on the CPU only.

## 2. Follow the data through the decoder

For `the cat can`, the first context is `[<bos>, the, cat, can]`,
where `<bos>` marks the beginning. The model looks up a four-number
embedding for each token and adds an embedding for each position.
The first Transformer block processes that 4 × 4 matrix:

| Stage | Matrix work sent to the tile | Work done by the Python host |
| --- | --- | --- |
| Make queries, keys, and values | Multiply embeddings by `wq`, `wk`, and `wv`. | Look up token and position embeddings. |
| Causal self-attention | Multiply queries by transposed keys to get scores, then multiply attention probabilities by values. | Scale scores, mask future tokens, and use softmax to turn allowed scores into probabilities. |
| Mix features | Apply attention output matrix `wo`, then run the 4 → 8 → 4 feed-forward layers `w1` and `w2`. | Add the inputs back via residual connections and apply ReLU (set negative values to zero) between the two feed-forward layers. |
| Predict one token | Multiply the final token's four features by the 4 × 9 vocabulary matrix. | Pick the highest score and append that token. |

Before each product the host scales each operand matrix to signed
INT8 values. The array accumulates exactly in INT32; the host then
multiplies the integer results by both input scales to restore their
approximate floating-point magnitudes. The model is one attention
head and one block, with no normalization layers or key/value cache.

## 3. Trace one real dot product

In the first cat prediction, consider **row 3, column 0 of the query
matrix**. Row 3 comes from `can` at position 3. After adding its token
and position embeddings and applying the operand scale, its four
integer features are `[-26, 70, 4, -42]`. Column 0 of the quantized
query weights is `[105, -36, 53, 46]`. These arrays come from
[`model.json`](model.json) and the `quantize` operation in
[`run_mini_llm.py`](run_mini_llm.py).

| Inner index `k` | Signed product in cell `(3,0)` | Running INT32 sum |
| --- | --- | --- |
| 0 | `−26 × 105 = −2730` | `−2730` |
| 1 | `70 × (−36) = −2520` | `−5250` |
| 2 | `4 × 53 = 212` | `−5038` |
| 3 | `−42 × 46 = −1932` | `−6970` |

The [array figure](../images/README.md) shows why these operands meet
at `(3,0)`: row 3's first `A` byte starts three steps late, and column
0's first `B` byte takes three steps to move down. Both reach the
cell at step 3. The following pairs reach it at steps 4, 5, and 6.
The host reads the sum through result index `4 × 3 + 0 = 12`,
then applies the two operand scales to get approximately `−0.9493`.

The driver slices larger products into 4 × 4 output tiles and
pads edge tiles with zeros. For instance, the nine vocabulary scores
use three output tiles, with only one useful column in the last tile.
Each generated token uses 12 tiles; three tokens total 36. Every
real integer output is checked against a separate scalar CPU dot
product, and both paths must produce identical logits and tokens.
This validates the quantized inference and RTL data flow. It does not
measure language quality, clock-speed performance, or accuracy
against the original floating-point training model.

## 4. Where the model came from

[`train_toy_model.py`](train_toy_model.py) fits the same architecture
in floating point on two sentences: `the cat can purr .` and
`the dog can bark .`. The task is to predict the next token from
each prefix (using only its last four tokens). The trainer uses a
fixed initialization seed, NumPy, and 600 optimizer steps. The small
checkpoint in [`model.json`](model.json) is included, so running the
example does not need NumPy or network access.

To try a fresh training run with NumPy installed:

```bash
mkdir -p build
python3 designs/tpu/example/train_toy_model.py --output build/tpu-model.json
python3 designs/tpu/example/run_mini_llm.py --model build/tpu-model.json --vvp build/tpu.vvp
```

With the default settings expect a training loss of approximately
`0.1155` per target and the same cat continuation. The checkpoint
contains the vocabulary, context length, embeddings, and weight
matrices. Training runs on the CPU; the tile is used for inference.
