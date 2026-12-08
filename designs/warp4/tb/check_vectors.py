"""Check the eight lane results printed by warp4_tb.v independently."""
import argparse
import re
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("log", type=Path, help="simulation output from warp4_tb.v")
args = parser.parse_args()

rows = re.findall(
    r"^vector mask=([0-9a-f]) lane=([0-3]) a=([0-9a-f]{8}) "
    r"b=([0-9a-f]{8}) out=([0-9a-f]{8})$",
    args.log.read_text(encoding="utf-8"),
    re.MULTILINE,
)
expected_cases = {(mask, lane) for mask in (0xF, 0xB) for lane in range(4)}
for row in rows:
    mask, lane, a, b, observed = (int(value, 16) for value in row)
    if (mask, lane) not in expected_cases:
        raise SystemExit(f"unexpected or repeated mask={mask:x}, lane={lane}")
    expected_cases.remove((mask, lane))
    expected = (a + b) & 0xFFFFFFFF if mask & (1 << lane) else 0xDEADBEEF
    if observed != expected:
        raise SystemExit(
            f"mask={mask:x}, lane={lane}: got {observed:08x}, expected {expected:08x}"
        )
if expected_cases:
    raise SystemExit(f"missing cases: {sorted(expected_cases)}")
print("Python reference: 8/8 lane outputs match")
