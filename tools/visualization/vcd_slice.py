#!/usr/bin/env python3
"""Slice a VCD to a time window for readable viewer screenshots.

The last value-change of every signal before t0 is carried over and
re-emitted at t=0, so signals show their true held value at the window
start instead of x (standard VCD-slicing practice).

Usage: vcd_slice.py <in.vcd> <out.vcd> <t0_ps> <t1_ps>
"""
import sys

src, dst = sys.argv[1], sys.argv[2]
t0, t1 = int(sys.argv[3]), int(sys.argv[4])

# pass 1: last value-change line per signal id strictly before t0
carry = {}
with open(src, 'rb') as f:
    in_body = False
    cur = None
    for raw in f:
        line = raw.decode('ascii', 'replace').rstrip('\r\n')
        if not in_body:
            if line.startswith('$enddefinitions'):
                in_body = True
            continue
        if line.startswith('#'):
            cur = int(line[1:])
            continue
        if not line or line.startswith('$') or cur is None or cur >= t0:
            continue
        if line[0] == 'b':
            parts = line[1:].split()
            if len(parts) == 2:
                carry[parts[1]] = line
        else:
            carry[line[1:]] = line

# pass 2: header + carry-overs at t=0 + events in [t0, t1)
with open(src, 'rb') as f, open(dst, 'wb') as fo:
    in_body = False
    cur = None
    wrote_carry = False
    for raw in f:
        line = raw.decode('ascii', 'replace').rstrip('\r\n')
        if not in_body:
            fo.write((line + '\n').encode())
            if line.startswith('$enddefinitions'):
                in_body = True
            continue
        if line.startswith('#'):
            cur = int(line[1:])
            if cur >= t1:
                break
            if cur >= t0:
                if not wrote_carry:
                    fo.write(b'#0\n')
                    for v in carry.values():
                        fo.write((v + '\n').encode())
                    wrote_carry = True
                    if cur == t0:
                        continue  # carry sits at #0; events follow under it
                fo.write(f'#{cur - t0}\n'.encode())
            continue
        if line and not line.startswith('$'):
            if cur is not None and t0 <= cur < t1:
                fo.write((line + '\n').encode())
    if not wrote_carry and carry:
        fo.write(b'#0\n')
        for v in carry.values():
            fo.write((v + '\n').encode())
print(f"sliced {src} [{t0},{t1}) ps -> {dst} "
      f"({len(carry)} signals carried over)")