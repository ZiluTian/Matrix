#!/usr/bin/env python3
"""Quick v1-vs-v2 CoreMark arithmetic check (numbers from TB logs)."""
v1_cycles, v1_insns = 3836594, 3145131
v2_cycles, v2_insns = 3930554, 3145131
F = 1.48e9
for tag, c, i in (("v1", v1_cycles, v1_insns), ("v2", v2_cycles, v2_insns)):
    score = 10 * F / c
    print(f"{tag}: cycles={c} cpi={c/i:.4f} score@1.48GHz={score:.0f} "
          f"CoreMark/MHz={score/1480:.3f}")
print(f"cycle delta: {(v2_cycles-v1_cycles)/v1_cycles*100:+.2f}%")
print(f"vs paper 3261: v2 = {10*F/v2_cycles/3261:.3f}x")
