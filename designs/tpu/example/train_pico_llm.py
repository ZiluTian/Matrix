"""Train the Pico-LLM decoder on the bundled corpus (requires NumPy)."""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np

from corpus import SUBJECTS, tokenize, training_sentences


CONTEXT, WIDTH, HIDDEN = 8, 8, 16


def softmax(values):
    exp = np.exp(values - values.max(axis=-1, keepdims=True))
    return exp / exp.sum(axis=-1, keepdims=True)


def linear_gradient(inputs, output_gradients):
    # Sum outer products over every position of every example.
    return np.einsum("bti,btj->ij", inputs, output_gradients)


def batch_gradient(weights, ids, last, targets):
    batch = np.arange(len(ids))
    scale = WIDTH**-0.5
    x = weights["token"][ids] + weights["position"]
    q, k, v = (x @ weights[name] for name in ("wq", "wk", "wv"))
    causal = np.tri(CONTEXT, dtype=bool)
    attention = softmax(np.where(causal, q @ k.swapaxes(-1, -2) * scale, -np.inf))
    mixed = attention @ v
    hidden = x + mixed @ weights["wo"]
    pre_relu = hidden @ weights["w1"]
    activated = np.maximum(pre_relu, 0)
    final = hidden + activated @ weights["w2"]
    probability = softmax(final[batch, last] @ weights["head"])
    loss = -np.log(np.maximum(probability[batch, targets], 1e-300)).mean()

    # Score only the last real position of each padded prefix.
    # Earlier positions receive gradients through causal attention.
    probability[batch, targets] -= 1
    probability /= len(ids)
    gradients = {"head": final[batch, last].T @ probability}
    d_final = np.zeros_like(final)
    d_final[batch, last] = probability @ weights["head"].T
    gradients["w2"] = linear_gradient(activated, d_final)
    d_pre_relu = (d_final @ weights["w2"].T) * (pre_relu > 0)
    gradients["w1"] = linear_gradient(hidden, d_pre_relu)
    d_hidden = d_final + d_pre_relu @ weights["w1"].T
    gradients["wo"] = linear_gradient(mixed, d_hidden)
    d_mixed = d_hidden @ weights["wo"].T
    d_attention = d_mixed @ v.swapaxes(-1, -2)
    d_v = attention.swapaxes(-1, -2) @ d_mixed
    d_scores = attention * (d_attention - (attention * d_attention).sum(axis=-1, keepdims=True))
    d_scores *= scale
    d_q, d_k = d_scores @ k, d_scores.swapaxes(-1, -2) @ q
    d_x = d_hidden.copy()
    for name, derivative in (("wq", d_q), ("wk", d_k), ("wv", d_v)):
        gradients[name] = linear_gradient(x, derivative)
        d_x += derivative @ weights[name].T
    gradients["token"] = np.zeros_like(weights["token"])
    np.add.at(gradients["token"], ids, d_x)
    gradients["position"] = d_x.sum(axis=0)
    return loss, gradients


def train(steps, seed=7, held_out=None):
    rng = np.random.default_rng(seed)
    corpus = training_sentences(held_out)
    sentences = [tokenize(line) for line in corpus]
    vocab = ["<bos>", "<eos>"] + sorted({token for line in sentences for token in line})
    tokens = {word: i for i, word in enumerate(vocab)}
    prefixes, targets = [], []
    for sentence in sentences:
        ids = [tokens["<bos>"]] + [tokens[token] for token in sentence] + [tokens["<eos>"]]
        for end in range(1, len(ids)):
            prefixes.append(ids[max(0, end - CONTEXT):end])
            targets.append(ids[end])
    last = np.array([len(prefix) - 1 for prefix in prefixes])
    # Right padding is after the scored position, hence invisible through
    # the causal mask. Use the BOS id to avoid a separate padding token.
    batch = np.array([prefix + [tokens["<bos>"]] * (CONTEXT - len(prefix)) for prefix in prefixes])
    targets = np.array(targets)

    shapes = {"token": (len(vocab), WIDTH), "position": (CONTEXT, WIDTH),
              **{name: (WIDTH, WIDTH) for name in ("wq", "wk", "wv", "wo")},
              "w1": (WIDTH, HIDDEN), "w2": (HIDDEN, WIDTH), "head": (WIDTH, len(vocab))}
    weights = {name: rng.normal(0, 0.35, size=shape) for name, shape in shapes.items()}
    moment = {name: np.zeros_like(value) for name, value in weights.items()}
    velocity = {name: np.zeros_like(value) for name, value in weights.items()}
    for step in range(1, steps + 1):
        loss, grads = batch_gradient(weights, batch, last, targets)
        for name, value in weights.items():
            gradient = grads[name]
            moment[name] = 0.9 * moment[name] + 0.1 * gradient
            velocity[name] = 0.999 * velocity[name] + 0.001 * gradient**2
            first = moment[name] / (1 - 0.9**step)
            second = velocity[name] / (1 - 0.999**step)
            value -= 0.025 * first / (np.sqrt(second) + 1e-8)
    print(f"Trained on {len(sentences)} sentences, {len(prefixes)} next-token targets, "
          f"{len(vocab)} tokens; loss per target: {loss:.6f}")
    return {"vocab": vocab, "context_length": CONTEXT,
            "metadata": {
                "trainer": "train_pico_llm.py",
                "seed": seed,
                "steps": steps,
                "sentences": len(sentences),
                "targets": len(prefixes),
                "vocab_size": len(vocab),
                "training_loss": round(float(loss), 6),
                "held_out_animal": held_out,
                "corpus_sha256": hashlib.sha256("\n".join(corpus).encode()).hexdigest(),
            },
            "weights": {name: value.round(7).tolist() for name, value in weights.items()}}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--steps", type=int, default=600)
    parser.add_argument("--seed", type=int, default=7,
                        help="NumPy generator seed (default 7, the checked-in checkpoint)")
    parser.add_argument("--hold-out", choices=[animal for animal, _ in SUBJECTS],
                        help="omit one animal and its sound from training")
    args = parser.parse_args()
    if args.steps < 1:
        parser.error("--steps must be positive")
    if args.seed < 0:
        parser.error("--seed must be non-negative")
    model = train(args.steps, args.seed, args.hold_out)
    args.output.write_text(json.dumps(model, separators=(",", ":")) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
