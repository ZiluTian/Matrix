"""Run Pico-LLM with CPU or simulated TPU matrix multiplications."""
import argparse
from collections import Counter
from contextlib import nullcontext
import json
import math
from pathlib import Path
from tempfile import TemporaryDirectory

from corpus import recombination_cases, tokenize, training_sentences, validation_cases
from tile_matmul import RtlMatmul, cpu_matmul, transpose


def quantize(matrix):
    maximum = max(abs(value) for row in matrix for value in row)
    scale = maximum / 127 if maximum else 1.0
    return [[max(-127, min(127, round(value / scale))) for value in row]
            for row in matrix], scale


def add(left, right):
    return [[a + b for a, b in zip(row_a, row_b)] for row_a, row_b in zip(left, right)]


def decoder_logits(model, context, matmul):
    weights = model["weights"]

    def multiply(left, right):
        integers_a, scale_a = quantize(left)
        integers_b, scale_b = quantize(right)
        accumulators = matmul(integers_a, integers_b)
        return [[value * scale_a * scale_b for value in row] for row in accumulators]

    x = add([weights["token"][token] for token in context], weights["position"])
    q, k, v = (multiply(x, weights[name]) for name in ("wq", "wk", "wv"))
    scores = multiply(q, transpose(k))
    head_scale = math.sqrt(len(q[0]))
    probabilities = []
    for token, row in enumerate(scores):
        # Exclude future positions. Subtract the largest logit first to
        # keep exp numerically stable; padding stays zero for those keys.
        allowed = [value / head_scale for value in row[:token + 1]]
        peak = max(allowed)
        shifted = [math.exp(value - peak) for value in allowed]
        total = sum(shifted)
        probabilities.append([value / total for value in shifted] +
                             [0.0] * (len(context) - len(shifted)))
    mixed = multiply(probabilities, v)
    hidden = add(x, multiply(mixed, weights["wo"]))
    relu = [[max(0.0, value) for value in row] for row in multiply(hidden, weights["w1"])]
    final = add(hidden, multiply(relu, weights["w2"]))
    return multiply([final[-1]], weights["head"])[0]


def generate(model, prompt, steps, matmul):
    vocab = model["vocab"]
    history = [vocab.index("<bos>")] + [vocab.index(word) for word in tokenize(prompt)]
    continuation, predictions = [], []
    for _ in range(steps):
        logits = decoder_logits(model, history[-model["context_length"]:], matmul)
        token = max(range(len(logits)), key=logits.__getitem__)
        predictions.append(logits)
        history.append(token)
        continuation.append(vocab[token])
        if vocab[token] == "<eos>":
            break
    return continuation, predictions


def evaluate(model, rtl=None):
    # A frequency baseline predicts the single most common next token in the
    # training data at every step. It is weak on purpose: it shows how much of
    # the score comes from sentence structure rather than token frequency.
    held_out = model.get("metadata", {}).get("held_out_animal")
    targets = Counter(token for sentence in training_sentences(held_out)
                      for token in [*tokenize(sentence), "<eos>"])
    baseline = targets.most_common(1)[0][0]

    token_total = token_correct = baseline_correct = unsupported = 0

    def score(cases):
        nonlocal token_total, token_correct, baseline_correct, unsupported
        matches = 0
        for prompt, expected in cases:
            token_total += len(expected)
            baseline_correct += sum(e == baseline for e in expected)
            if any(token not in model["vocab"] for token in tokenize(prompt)):
                unsupported += 1
                print(f"{prompt} → outside the checkpoint vocabulary")
                continue
            actual, logits = generate(model, prompt, len(expected), cpu_matmul)
            if rtl and generate(model, prompt, len(expected), rtl) != (actual, logits):
                raise RuntimeError(f"RTL and CPU disagree for {prompt!r}")
            matches += actual == expected
            token_correct += sum(a == e for a, e in zip(actual, expected))
            print(f"{prompt} → {' '.join(actual)} (expected: {' '.join(expected)})")
        return matches

    cases = validation_cases()
    stress = recombination_cases()
    matches = score(cases)
    stress_matches = score(stress)

    print(f"Pico-LLM validation: {matches}/{len(cases)} held-out continuations match")
    print(f"Pico-LLM recombination stress: {stress_matches}/{len(stress)} "
          "unseen-template continuations match")
    print(f"Pico-LLM token accuracy: {token_correct}/{token_total} "
          f"({100 * token_correct / token_total:.1f}%)")
    print(f"Majority-token baseline ({baseline!r}): {baseline_correct}/{token_total} "
          f"({100 * baseline_correct / token_total:.1f}%)")
    if unsupported:
        print(f"Outside vocabulary: {unsupported} prompts (counted as misses)")
    if rtl:
        print(f"Pico-LLM RTL evaluation: {rtl.calls} tiles match CPU")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=Path(__file__).with_name("model.json"))
    parser.add_argument("--vvp", type=Path, help="use the compiled TPU testbench and check against CPU")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--prompt", default="At night, a little cat can", help="prompt text using the model's vocabulary")
    mode.add_argument("--evaluate", action="store_true", help="score held-out continuations (add --vvp to cross-check RTL)")
    parser.add_argument("--steps", type=int, default=3)
    parser.add_argument("--show-logits", action="store_true", help="print all vocabulary scores at each step")
    args = parser.parse_args()
    model = json.loads(args.model.read_text(encoding="utf-8"))
    if args.evaluate:
        with (TemporaryDirectory(prefix="tpu-") if args.vvp else nullcontext()) as folder:
            rtl = RtlMatmul(args.vvp.resolve(strict=True), Path(folder)) if args.vvp else None
            evaluate(model, rtl)
        return
    if args.steps < 1 or any(word not in model["vocab"] for word in tokenize(args.prompt)):
        parser.error("give a positive step count and a prompt using tokens: " + " ".join(model["vocab"]))

    reference = generate(model, args.prompt, args.steps, cpu_matmul)
    if args.vvp:
        with TemporaryDirectory(prefix="tpu-") as folder:
            backend = RtlMatmul(args.vvp.resolve(strict=True), Path(folder))
            result = generate(model, args.prompt, args.steps, backend)
        if result != reference:
            raise RuntimeError("RTL and CPU logits or generated tokens differ")
        print(f"Pico-LLM: PASS ({backend.calls} RTL tiles; INT32 products and final logits match CPU)")
    else:
        result = reference
        print("Pico-LLM: CPU reference only")
    print(f"prompt: {args.prompt}")
    print("generated: " + " ".join(result[0]))
    if args.show_logits:
        for step, logits in enumerate(result[1], start=1):
            scores = " ".join(f"{token}={score:.3f}" for token, score in zip(model["vocab"], logits))
            print(f"step {step} logits: {scores}")


if __name__ == "__main__":
    main()
