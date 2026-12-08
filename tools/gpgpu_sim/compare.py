"""Compare lane outputs from the CUDA reference and the two RTL testbenches."""
import argparse
import re
from pathlib import Path


VECTOR = re.compile(r"vector mask=([fb]) lane=([0-3]) a=([0-9a-f]{8}) "
                    r"b=([0-9a-f]{8}) out=([0-9a-f]{8})")
BRANCH = re.compile(r"branch case=(beq|uniform|bne) warp=([01]) lane=([0-3]) out=([0-9a-f]{8})")
VECTOR_CASES = {("vector", mask, str(lane)) for mask in "fb" for lane in range(4)}
BRANCH_CASES = {("branch", case, str(warp), str(lane))
                for case, count in (("beq", 2), ("uniform", 1), ("bne", 1))
                for warp in range(count) for lane in range(4)}


def read_outputs(path, expected):
    rows = {}
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith("vector "):
            match = VECTOR.fullmatch(line)
            if not match:
                raise SystemExit(f"{path}: malformed result: {line}")
            mask, lane, a, b, out = match.groups()
            key, value = ("vector", mask, lane), (a, b, out)
        elif line.startswith("branch "):
            match = BRANCH.fullmatch(line)
            if not match:
                raise SystemExit(f"{path}: malformed result: {line}")
            case, warp, lane, out = match.groups()
            key, value = ("branch", case, warp, lane), (out,)
        else:
            continue
        if key in rows or key not in expected:
            raise SystemExit(f"{path}: duplicate or unexpected case {key}")
        rows[key] = value
    if missing := expected - rows.keys():
        raise SystemExit(f"{path}: missing cases {sorted(missing)}")
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("warp4", type=Path)
    parser.add_argument("warp2x4", type=Path)
    args = parser.parse_args()
    reference = read_outputs(args.reference, VECTOR_CASES | BRANCH_CASES)
    rtl = read_outputs(args.warp4, VECTOR_CASES) | read_outputs(args.warp2x4, BRANCH_CASES)
    for case, expected in sorted(reference.items()):
        if rtl[case] != expected:
            raise SystemExit(f"{case}: RTL {rtl[case]} differs from reference {expected}")
    print(f"Reference comparison: {len(rtl)}/{len(reference)} lane outputs match")


if __name__ == "__main__":
    main()
