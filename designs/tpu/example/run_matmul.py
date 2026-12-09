"""Run a JSON INT8 matrix product on the CPU or the Icarus TPU testbench."""
import argparse
import csv
import io
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from tile_matmul import MAX_K, MAX_STALL_CYCLES, RtlMatmul, cpu_matmul


def load_matrices(path):
    workload = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(workload, dict) or set(workload) != {"a", "b"}:
        raise ValueError("workload must be a JSON object with matrices 'a' and 'b'")
    for name, matrix in workload.items():
        if not isinstance(matrix, list) or not matrix:
            raise ValueError(f"{name} must be a nonempty matrix")
        if any(not isinstance(row, list) or not row or len(row) != len(matrix[0])
               for row in matrix):
            raise ValueError(f"{name} must have nonempty rows of equal width")
        if any(type(value) is not int or not -128 <= value <= 127
               for row in matrix for value in row):
            raise ValueError(f"{name} entries must be integers in [-128, 127]")
    left, right = workload["a"], workload["b"]
    if len(left[0]) != len(right):
        raise ValueError("a's column count must equal b's row count")
    if len(right) > MAX_K:
        raise ValueError(f"the shared dimension K must be at most {MAX_K}")
    return left, right


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workload", type=Path, help="JSON with keys 'a' and 'b'")
    parser.add_argument("--vvp", type=Path, help="run and cross-check RTL instead of CPU only")
    parser.add_argument("--profile", type=Path, help="write one CSV row per RTL tile")
    parser.add_argument("--emit-dir", type=Path, help="save packed RTL inputs in a new directory")
    parser.add_argument("--stall-cycles", type=int, default=0,
                        help="idle edges after the first input beat of each tile (K > 1)")
    args = parser.parse_args()
    if not args.vvp and (args.profile or args.emit_dir or args.stall_cycles):
        parser.error("--profile, --emit-dir and --stall-cycles require --vvp")
    if not 0 <= args.stall_cycles <= MAX_STALL_CYCLES:
        parser.error(f"--stall-cycles must be in the range 0..{MAX_STALL_CYCLES}")
    try:
        left, right = load_matrices(args.workload)
        if args.vvp:
            executable = args.vvp.resolve(strict=True)
            if args.profile and args.profile.resolve() in (executable, args.workload.resolve()):
                raise ValueError("--profile must not overwrite the workload or the simulator")
            profile_text = io.StringIO()
            profile = None
            if args.profile:
                profile = csv.writer(profile_text, lineterminator="\n")
                profile.writerow(["row", "col", "rows", "cols", "k", "busy_cycles",
                                  "accepted_beats", "stall_cycles", "drain_cycles",
                                  "useful_macs", "peak_mac_slots"])
            if args.emit_dir:
                args.emit_dir.mkdir(parents=True)
            with TemporaryDirectory(prefix="tpu-") as folder:
                rtl = RtlMatmul(executable, Path(folder), profile=profile,
                                stall_cycles=args.stall_cycles, emit_dir=args.emit_dir)
                result = rtl(left, right)
            if args.profile:
                args.profile.write_text(profile_text.getvalue(), encoding="utf-8")
        else:
            result = cpu_matmul(left, right)
    except (OSError, ValueError, RuntimeError, subprocess.TimeoutExpired) as error:
        parser.exit(1, f"matmul: {error}\n")
    print(json.dumps(result))


if __name__ == "__main__":
    main()
