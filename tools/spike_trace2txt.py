#!/usr/bin/env python3
"""spike_trace2txt.py - convert a Spike commit log into the simple trace
format consumed by the VerCore testbench.

Spike invocation:
    spike --no-dm --disable-dtb --log-commits --isa=rv32izmmul \
          -m0:65536 --instructions=<N> <program.elf> > commit.log

Output: one line per committed register write:
    <pc> <rd> <value>
(all hex, no 0x prefix, whitespace separated), in commit order.

Writes to x0 are dropped (the DUT never writes x0). Spike's commit lines
have the form:

    core   0: 3 0x00002000 (0x00500293) x5  0x00000005

(memory-write lines "mem 0xADDR 0xVAL" and non-write commits are ignored;
stores are checked implicitly through subsequent register state.)
"""
import re
import sys

# register-write line: core N: M 0xPC (0xINSTR) xRD 0xVAL
# (loads append an optional " mem 0xADDR [0xVAL]" suffix on the same line)
RE_WRITE = re.compile(
    r"^core\s+\d+:\s+\d+\s+0x([0-9a-fA-F]+)\s+\(0x[0-9a-fA-F]+\)\s+"
    r"x(\d+)\s+0x([0-9a-fA-F]+)"
    r"(?:\s+mem\s+0x[0-9a-fA-F]+(?:\s+0x[0-9a-fA-F]+)?)?\s*$"
)
# memory-write line: core N: M 0xPC (0xINSTR) mem 0xADDR 0xVAL
RE_MEM = re.compile(
    r"^core\s+\d+:\s+\d+\s+0x[0-9a-fA-F]+\s+\(0x[0-9a-fA-F]+\)\s+"
    r"mem\s+0x([0-9a-fA-F]+)\s+0x([0-9a-fA-F]+)\s*$"
)

RESULT_ADDR = 0x10  # magic word address (see tb/vercore_tb.v)


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(1)
    in_path, out_path = sys.argv[1], sys.argv[2]

    n_writes = 0
    n_lines = 0
    stopped = False
    with open(in_path, "r", errors="replace") as fin, \
            open(out_path, "w") as fout:
        for line in fin:
            n_lines += 1
            s = line.strip()
            mm = RE_MEM.match(s)
            if mm:
                # stop emitting once the program writes the magic word
                if int(mm.group(1), 16) == RESULT_ADDR:
                    stopped = True
                    break
                continue
            m = RE_WRITE.match(s)
            if not m:
                continue
            pc = int(m.group(1), 16)
            rd = int(m.group(2))
            val = int(m.group(3), 16)
            if rd == 0:
                continue
            fout.write("%08x %02x %08x\n" % (pc, rd, val))
            n_writes += 1

    if not stopped:
        print("WARNING: no store to 0x%02x seen; trace may be truncated "
              "by --instructions limit" % RESULT_ADDR, file=sys.stderr)
    print("parsed %d lines, emitted %d register writes" % (n_lines, n_writes))


if __name__ == "__main__":
    main()