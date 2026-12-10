#!/usr/bin/env python3
"""Count value changes of signals matching a name pattern inside a ps window."""
import sys
from collections import deque

vcd, pattern, t0, t1 = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
ids = {}
scope = []
cur = None
changes = 0
first = []
last = deque(maxlen=8)
with open(vcd, 'rb') as f:
    inbody = False
    for raw in f:
        line = raw.decode('ascii', 'replace').strip()
        if not inbody:
            if '$scope' in line:
                scope.append(line.split()[2])
            elif '$upscope' in line and scope:
                scope.pop()
            elif '$var' in line and pattern in line:
                ids[line.split()[3]] = ' '.join(scope + [line])
            if line.startswith('$enddefinitions'):
                inbody = True
            continue
        if line.startswith('#'):
            cur = int(line[1:])
            continue
        if not line or not (t0 <= (cur or 0) < t1):
            continue
        if line[0] == 'b':
            parts = line[1:].split()
            if len(parts) == 2 and parts[1] in ids:
                changes += 1
                if len(first) < 8:
                    first.append((cur, parts[0][:14]))
                last.append((cur, parts[0][:14]))
        elif line[1:] in ids:
            changes += 1
            if len(first) < 8:
                first.append((cur, line[0]))
            last.append((cur, line[0]))
for v in ids.values():
    print('VAR:', v)
print(f'changes in [{t0},{t1}) ps: {changes}')
print('first:', first)
print('last:', list(last))