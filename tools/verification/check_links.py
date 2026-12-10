#!/usr/bin/env python3
"""Check that repository-local Markdown links and anchors resolve.

Usage: python3 tools/verification/check_links.py [--root PATH]

Tracked and unignored files are checked when the repository is a Git checkout;
otherwise every Markdown file below the root is used. External URLs are
ignored. Exits nonzero and prints one line per broken destination.
"""
import argparse
import re
import subprocess
import sys
import urllib.parse
from collections import Counter
from pathlib import Path


FENCE = re.compile(r"^```.*?^```", re.M | re.S)
INLINE_CODE = re.compile(r"`[^`\n]*`")
INLINE_LINK = re.compile(r"!?\[[^\]]*\]\(\s*<?([^)\s>]+)>?(?:\s+['\"][^'\"]*['\"])?\s*\)")
REFERENCE = re.compile(r"^\s*\[[^\]]+\]:\s*<?([^\s>]+)>?", re.M)
HEADING = re.compile(r"^#+\s+(.+?)\s*#*\s*$", re.M)


def slug(text):
    text = text.strip().lower()
    text = re.sub(r"[^\w\- ]", "", text)
    return text.replace(" ", "-")


def headings(path):
    text = FENCE.sub("", path.read_text(encoding="utf-8"))
    seen = Counter()
    result = set()
    for raw in HEADING.findall(text):
        base = slug(raw)
        result.add(f"{base}-{seen[base]}" if seen[base] else base)
        seen[base] += 1
    return result


def markdown_files(root):
    try:
        listed = subprocess.check_output(
            ["git", "-C", str(root), "ls-files", "--cached", "--others",
             "--exclude-standard", "--", "*.md"], text=True).splitlines()
        files = [root / name for name in listed if name.strip()]
        if files:
            return sorted(files)
    except (OSError, subprocess.CalledProcessError):
        pass
    return sorted(root.rglob("*.md"))


def local_target(root, source, link):
    link = urllib.parse.unquote(link)
    path, _, anchor = link.partition("#")
    if path.startswith("/"):
        destination = (root / path.lstrip("/")).resolve()
    elif path:
        destination = (source.parent / path).resolve()
    else:
        destination = source.resolve()
    return destination, anchor


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    args = parser.parse_args()
    root = args.root.resolve()

    files = markdown_files(root)
    if not files:
        print("FAIL: no Markdown files found", file=sys.stderr)
        return 1

    cache = {}
    broken = []
    for source in files:
        try:
            text = source.read_text(encoding="utf-8")
        except OSError as error:
            broken.append((source, str(error)))
            continue
        text = FENCE.sub("", text)
        text = INLINE_CODE.sub("", text)
        targets = INLINE_LINK.findall(text) + REFERENCE.findall(text)
        for link in targets:
            if link.startswith(("http://", "https://", "mailto:", "tel:")):
                continue
            destination, anchor = local_target(root, source, link)
            if not destination.exists():
                broken.append((source, f"{link} (missing file)"))
                continue
            if anchor and destination.suffix.lower() == ".md":
                if destination not in cache:
                    cache[destination] = headings(destination)
                if anchor.lower() not in cache[destination]:
                    broken.append((source, f"{link} (missing anchor)"))

    print(f"checked {len(files)} Markdown files")
    for source, message in broken:
        print(f"BROKEN: {source.relative_to(root)}: {message}")
    if broken:
        print(f"FAIL: {len(broken)} broken local link(s)")
        return 1
    print("OK: every local Markdown link and anchor resolves")
    return 0


if __name__ == "__main__":
    sys.exit(main())
