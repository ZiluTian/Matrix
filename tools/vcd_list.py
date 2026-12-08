#!/usr/bin/env python3
"""List VCD signal inventory (hierarchy paths) for selecting waveform signals."""
import re, sys

path = sys.argv[1]
filt = sys.argv[2] if len(sys.argv) > 2 else None
vars_ = {}
with open(path, 'rb') as f:
    for raw in f:
        line = raw.decode('ascii', 'replace').strip()
        if line.startswith('$var'):
            # $var wire 1 ! name id $end  (or $var wire 32 [31:0] name id $end)
            parts = line.split()
            # parts: $var <type> <width> <msb?> <name> <id> $end  (msb optional)
            if len(parts) >= 6 and parts[-1] == '$end':
                name = parts[-3]
                vid = parts[-2]
                width = parts[2]
                vars_[name] = (vid, width)
        elif line.startswith('$enddefinitions'):
            break

print(f"{len(vars_)} signals")
if filt:
    pat = re.compile(filt)
    vars_ = {k: v for k, v in vars_.items() if pat.search(k)}
for name, (vid, width) in sorted(vars_.items()):
    print(f"{vid:>6}  w{width:>3}  {name}")
