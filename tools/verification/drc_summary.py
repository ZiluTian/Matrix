#!/usr/bin/env python3
"""Summarize a KLayout report database (.lyrdb) by DRC category.

Usage: python3 tools/verification/drc_summary.py PATH [--top N]

The marker database is the machine-readable output of
tools/verification/run_gds_drc.sh. Counting by category turns "553 markers" into an
actionable list: which rule fires, and how often.
"""
import argparse
from collections import Counter
import sys
import xml.etree.ElementTree as ET


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("database")
    parser.add_argument("--top", type=int, default=0,
                        help="show only the N most frequent categories")
    args = parser.parse_args()

    try:
        root = ET.parse(args.database).getroot()
    except (OSError, ET.ParseError) as error:
        print(f"ERROR: cannot read {args.database}: {error}", file=sys.stderr)
        return 1

    counts = Counter()
    for item in root.iter("item"):
        category = (item.findtext("category") or "").strip().strip("'") or "(unnamed)"
        try:
            multiplicity = int((item.findtext("multiplicity") or "1").strip())
        except ValueError:
            multiplicity = 1
        counts[category] += multiplicity

    if not counts:
        print(f"{args.database}: no markers")
        return 0

    print(f"{args.database}: {sum(counts.values())} markers in {len(counts)} categories")
    rows = counts.most_common(args.top or None)
    width = max(len(name) for name, _ in rows)
    for name, count in rows:
        print(f"  {name:<{width}}  {count:>7}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
