#!/usr/bin/env python3
"""Parse ORFS flow log: per-step wall-clock times.

Each ORFS tool invocation ends with an 'Elapsed time: H:MM:SS...' line
followed by a summary table whose first row names the step. We pair them.
"""
import re, sys

log = sys.argv[1]
lines = open(log, encoding='utf-8', errors='replace').read().splitlines()

steps = []  # (name, elapsed_s)
i = 0
while i < len(lines):
    m = re.match(r'Elapsed time:\s*([\d:]+(?:\.\d+)?)\[h:\]min:sec', lines[i])
    if m:
        parts = [float(p) for p in m.group(1).split(':')]
        if len(parts) == 3:      # H:MM:SS
            tot = parts[0]*3600 + parts[1]*60 + parts[2]
        else:                    # M:SS(.frac)
            tot = parts[0]*60 + parts[1]
        # find the step name: first table row after this line
        name = '?'
        j = i + 1
        while j < len(lines) and j < i + 5:
            tok = lines[j].split()
            if tok and not tok[0].startswith('Log') and tok[0] not in ('',):
                name = tok[0]
                break
            j += 1
        steps.append((name, tot))
        i = j + 1
    else:
        i += 1

total = 0.0
for name, el in steps:
    total += el
    print(f"{name:28s} {el:8.1f}s  ({el/60:5.1f} min)")
print(f"{'TOTAL':28s} {total:8.1f}s  ({total/3600:5.2f} h)  [{len(steps)} steps]")
