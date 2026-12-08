#!/usr/bin/env python3
"""cm_score.py - compute the CoreMark score from a VerCore timed-region run.

score = iterations * f_Hz / timed_cycles

The timed-region cycle count comes from tb/vercore_tb.v (START/STOP marker
stores at 0x14). Frequency defaults to the paper's 1.48 GHz anchor; override
with --freq for a different clock.

Usage:
    cm_score.py <timed_cycles> <iterations> [--freq 1.48e9]
"""
import argparse
import sys

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("timed_cycles", type=int)
    ap.add_argument("iterations", type=int)
    ap.add_argument("--freq", type=float, default=1.48e9,
                    help="clock frequency in Hz (default: paper anchor 1.48 GHz)")
    ap.add_argument("--cpi", type=float, default=None,
                    help="optional: report CPI cross-check from timed insns")
    a = ap.parse_args()
    score = a.iterations * a.freq / a.timed_cycles
    print(f"timed_cycles = {a.timed_cycles}")
    print(f"iterations   = {a.iterations}")
    print(f"freq         = {a.freq:.4g} Hz")
    print(f"CoreMark score = {score:.1f}  (paper: 3261)")
    print(f"ratio to paper = {score / 3261.0:.3f}x")
    return 0

if __name__ == "__main__":
    sys.exit(main())
