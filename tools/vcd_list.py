#!/usr/bin/env python3
"""List VCD signal inventory with full hierarchical paths.

Usage: vcd_list.py <file.vcd> [regex-filter]
"""
import re, sys

path = sys.argv[1]
filt = sys.argv[2] if len(sys.argv) > 2 else None

stack = []          # scope stack
vars_ = {}          # full path -> (id, width)
with open(path, 'rb') as f:
    for raw in f:
        line = raw.decode('ascii', 'replace').strip()
        if line.startswith('$scope'):
            stack.append(line.split()[2])
        elif line.startswith('$upscope'):
            if stack:
                stack.pop()
        elif line.startswith('$var'):
            # $var <type> <width> <id> <name> [$end]  (iverilog order)
            parts = line.split()
            if len(parts) >= 5 and parts[-1] == '$end':
                width = parts[2]
                vid = parts[3]
                name = parts[4]
                full = '.'.join(stack + [name])
                vars_[full] = (vid, width)
        elif line.startswith('$enddefinitions'):
            break

print(f"{len(vars_)} signals")
if filt:
    pat = re.compile(filt)
    vars_ = {k: v for k, v in vars_.items() if pat.search(k)}
for name, (vid, width) in sorted(vars_.items()):
    print(f"{vid:>6}  w{width:>3}  {name}")
