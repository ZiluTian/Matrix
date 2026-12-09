"""Train the example's tiny decoder on two sentences (requires NumPy)."""
import argparse
import json
from pathlib import Path

import numpy as np


VOCAB = ["<bos>", "the", "cat", "dog", "can", "purr", "bark", ".", "<eos>"]
CORPUS = ["<bos> the cat can purr . <eos>", "<bos> the dog can bark . <eos>"]
CONTEXT, WIDTH, HIDDEN = 4, 4, 8


def softmax(values):
    exp = np.exp(values - values.max(axis=-1, keepdims=True))
    return exp / exp.sum(axis=-1, keepdims=True)


def example_gradient(weights, ids, target, gradients):
    x = weights["token"][ids] + weights["position"][:len(ids)]
    q, k, v = (x @ weights[name] for name in ("wq", "wk", "wv"))
    causal = np.tri(len(ids), dtype=bool)
    attention = softmax(np.where(causal, q @ k.T / np.sqrt(WIDTH), -1e9))
    mixed = attention @ v
    hidden = x + mixed @ weights["wo"]
    pre_relu = hidden @ weights["w1"]
    activated = np.maximum(pre_relu, 0)
    final = hidden + activated @ weights["w2"]
    probability = softmax(final[-1] @ weights["head"])
    loss = -np.log(max(probability[target], 1e-300))

    # Differentiate only the last token prediction. Earlier tokens can
    # still receive gradients through keys and values in causal attention.
    probability[target] -= 1
    gradients["head"] += np.outer(final[-1], probability)
    d_final = np.zeros_like(final)
    d_final[-1] = probability @ weights["head"].T
    gradients["w2"] += activated.T @ d_final
    d_pre_relu = (d_final @ weights["w2"].T) * (pre_relu > 0)
    gradients["w1"] += hidden.T @ d_pre_relu
    d_hidden = d_final + d_pre_relu @ weights["w1"].T
    gradients["wo"] += mixed.T @ d_hidden
    d_mixed = d_hidden @ weights["wo"].T
    d_attention = d_mixed @ v.T
    d_v = attention.T @ d_mixed
    d_scores = attention * (d_attention - (attention * d_attention).sum(axis=1, keepdims=True))
    d_scores /= np.sqrt(WIDTH)
    d_q, d_k = d_scores @ k, d_scores.T @ q
    d_x = d_hidden.copy()
    for name, derivative in (("wq", d_q), ("wk", d_k), ("wv", d_v)):
        gradients[name] += x.T @ derivative
        d_x += derivative @ weights[name].T
    np.add.at(gradients["token"], ids, d_x)
    gradients["position"][:len(ids)] += d_x
    return loss


def train(steps):
    rng = np.random.default_rng(7)
    shapes = {"token": (len(VOCAB), WIDTH), "position": (CONTEXT, WIDTH),
              **{name: (WIDTH, WIDTH) for name in ("wq", "wk", "wv", "wo")},
              "w1": (WIDTH, HIDDEN), "w2": (HIDDEN, WIDTH), "head": (WIDTH, len(VOCAB))}
    weights = {name: rng.normal(0, 0.35, size=shape) for name, shape in shapes.items()}
    moment = {name: np.zeros_like(value) for name, value in weights.items()}
    velocity = {name: np.zeros_like(value) for name, value in weights.items()}
    samples = []
    for sentence in CORPUS:
        ids = [VOCAB.index(word) for word in sentence.split()]
        samples.extend((ids[max(0, end-CONTEXT):end], ids[end]) for end in range(1, len(ids)))

    for step in range(1, steps + 1):
        grads = {name: np.zeros_like(value) for name, value in weights.items()}
        loss = sum(example_gradient(weights, ids, target, grads) for ids, target in samples)
        for name, value in weights.items():
            gradient = grads[name] / len(samples)
            moment[name] = 0.9 * moment[name] + 0.1 * gradient
            velocity[name] = 0.999 * velocity[name] + 0.001 * gradient**2
            first = moment[name] / (1 - 0.9**step)
            second = velocity[name] / (1 - 0.999**step)
            value -= 0.025 * first / (np.sqrt(second) + 1e-8)
    print(f"Training loss per target: {loss / len(samples):.6f}")
    return {"vocab": VOCAB, "context_length": CONTEXT,
            "weights": {name: value.round(7).tolist() for name, value in weights.items()}}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--steps", type=int, default=600)
    args = parser.parse_args()
    if args.steps < 1:
        parser.error("--steps must be positive")
    model = train(args.steps)
    args.output.write_text(json.dumps(model, separators=(",", ":")) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
