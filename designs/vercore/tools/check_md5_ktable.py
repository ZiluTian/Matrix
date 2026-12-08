#!/usr/bin/env python3
"""check_md5_ktable.py - verify the K table in sw/tests/t_md5.c against
RFC 1321: K[i] = floor(|sin(i+1)| * 2^32). Prints any mismatching entries."""
import math
import re
import sys
from pathlib import Path

SRC = sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parents[1] / "sw/tests/t_md5.c"
text = open(SRC).read()
m = re.search(r"static const unsigned K\[64\] = \{(.*?)\};", text, re.S)
if not m:
    sys.exit("K table not found")
vals = [int(v, 16) for v in re.findall(r"0x[0-9a-fA-F]+", m.group(1))]
if len(vals) != 64:
    sys.exit(f"expected 64 entries, found {len(vals)}")

bad = 0
for i in range(64):
    want = int(math.floor(abs(math.sin(i + 1)) * 2**32))
    if vals[i] != want:
        bad += 1
        print(f"K[{i:2d}] = 0x{vals[i]:08x}  WRONG, expected 0x{want:08x}")
print("K table OK" if bad == 0 else f"{bad} bad K entries")

# also check the shift table
m2 = re.search(r"static const unsigned S\[64\] = \{(.*?)\};", text, re.S)
svals = [int(v) for v in re.findall(r"\b\d+\b", m2.group(1))]
expect = ([7, 12, 17, 22] * 4 + [5, 9, 14, 20] * 4 +
          [4, 11, 16, 23] * 4 + [6, 10, 15, 21] * 4)
print("S table OK" if svals == expect else f"S table WRONG: {svals}")
