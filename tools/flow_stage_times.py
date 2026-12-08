#!/usr/bin/env python3
"""Parse ORFS flow log: extract per-step elapsed times from the summary tables."""
import re, sys

log = sys.argv[1]
lines = open(log, encoding='utf-8', errors='replace').read().splitlines()

steps = []  # (name, elapsed_s, peak_mb)
i = 0
while i < len(lines):
    m = re.match(r'Elapsed time:\s*(\d+):(\d\d):(\d\d(?:\.\d+)?)', lines[i])
    if m:
        # table follows within a few lines
        h, mi, s = int(m.group(1)), int(m.group(2)), float(m.group(3))
        tot = h*3600 + mi*60 + s
        # scan forward for table rows: NAME  <int>  <int> ...
        j = i + 1
        while j < len(lines) and j < i + 6:
            row = re.match(r'^(\S+)\s+(\d+)\s+(\d+)\s+(\S+)', lines[j])
            if row:
                steps.append((row.group(1), float(row.group(2)), row.group(4)))
                j += 1
            elif lines[j].strip() == '' and j > i + 1:
                break
            else:
                j += 1
        i = j
    else:
        i += 1

# dedupe consecutive duplicates (table may repeat), preserve order
seen = []
for name, el, mem in steps:
    if not seen or seen[-1][0] != name:
        seen.append((name, el, mem))

total = 0
for name, el, mem in seen:
    total += el
    print(f"{name:28s} {el:8.1f}s  ({el/60:5.1f} min)  peak {mem} MB")
print(f"{'TOTAL':28s} {total:8.1f}s  ({total/3600:5.2f} h)")
