"""A small synthetic corpus with separate training and validation phrasing."""
import re


SUBJECTS = [
    ("cat", "purr"), ("dog", "bark"), ("bird", "sing"),
    ("duck", "quack"), ("bee", "buzz"), ("owl", "hoot"),
]
TRAIN_PATTERNS = [
    "The {animal} can {sound}.",
    "A {animal} can {sound}.",
    "The small {animal} can {sound}.",
    "A little {animal} can {sound}.",
    "At night, the {animal} can {sound}.",
    "In the garden, a {animal} can {sound}.",
    "When it is quiet, the {animal} can {sound}.",
    "Listen: the {animal} can {sound}.",
    "The {animal} likes to {sound}.",
    "A {animal} is able to {sound}.",
    "Can the {animal} {sound}?",
    "Yes, the {animal} can {sound}.",
]
VALIDATION_PREFIXES = [
    "At night, a little {animal} can",
    "In the garden, the small {animal} can",
]
# Templates that never appear verbatim in TRAIN_PATTERNS. Every word is still
# seen, so this measures recombination of learned pieces, not new vocabulary.
RECOMBINATION_PREFIXES = [
    "When it is quiet, a little {animal} can",
    "Listen: a small {animal} can",
]


def tokenize(text):
    """Split words and punctuation, case-insensitively."""
    return re.findall(r"[a-z]+(?:'[a-z]+)?|\d+|[^\s]", text.lower())


def training_sentences(held_out=None):
    return [pattern.format(animal=animal, sound=sound)
            for animal, sound in SUBJECTS if animal != held_out
            for pattern in TRAIN_PATTERNS]


def validation_cases():
    return [(prefix.format(animal=animal), [sound, ".", "<eos>"])
            for animal, sound in SUBJECTS for prefix in VALIDATION_PREFIXES]


def recombination_cases():
    return [(prefix.format(animal=animal), [sound, ".", "<eos>"])
            for animal, sound in SUBJECTS for prefix in RECOMBINATION_PREFIXES]
