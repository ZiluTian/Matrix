"""Lower an INT8 matrix product to the TPU testbench's 4×4 tile interface."""
import subprocess


TILE = 4
MAX_K = 255
MAX_STALL_CYCLES = 1000


def transpose(matrix):
    return list(zip(*matrix))


def cpu_matmul(left, right):
    columns = transpose(right)
    return [[sum(a * b for a, b in zip(row, col)) for col in columns]
            for row in left]


def pack_bytes(values):
    return sum((value & 0xFF) << (8 * byte) for byte, value in enumerate(values))


def signed_word(value):
    return value if value < (1 << 31) else value - (1 << 32)


class RtlMatmul:
    def __init__(self, executable, folder, *, profile=None, stall_cycles=0, emit_dir=None):
        self.executable = executable
        self.inputs = folder / "tile.in"
        self.outputs = folder / "tile.out"
        self.calls = 0
        self.profile = profile
        self.emit_dir = emit_dir
        self.options = []
        if profile is not None:
            self.options.append("+matrix_profile")
        if stall_cycles:
            self.options.append(f"+matrix_stall={stall_cycles}")

    def __call__(self, left, right):
        rows, inner, cols = len(left), len(right), len(right[0])
        if not 1 <= inner <= MAX_K:
            raise ValueError(f"the tile needs K in the range 1..{MAX_K}")
        result = [[0] * cols for _ in range(rows)]
        for row in range(0, rows, TILE):
            for col in range(0, cols, TILE):
                # Unused byte positions are implicitly zero. K is unchanged.
                tile_rows, tile_cols = min(TILE, rows - row), min(TILE, cols - col)
                beats = []
                for k in range(inner):
                    a = pack_bytes(left[row + i][k] for i in range(tile_rows))
                    b = pack_bytes(right[k][col + j] for j in range(tile_cols))
                    beats.append(f"{a:08x} {b:08x}\n")
                inputs = (self.emit_dir / f"tile-{row}-{col}.in"
                          if self.emit_dir is not None else self.inputs)
                inputs.write_text(f"{inner}\n" + "".join(beats), encoding="ascii")
                self.outputs.unlink(missing_ok=True)
                run = subprocess.run(
                    ["vvp", str(self.executable), f"+matrix_in={inputs}",
                     f"+matrix_out={self.outputs}", *self.options],
                    text=True, capture_output=True, timeout=10,
                )
                if run.returncode:
                    raise RuntimeError(run.stdout + run.stderr)
                words = [signed_word(int(word, 16)) for word in self.outputs.read_text().split()]
                if len(words) != TILE * TILE:
                    raise RuntimeError("simulator did not return a complete tile")
                self.calls += 1
                if self.profile is not None:
                    samples = [line.split()[1:] for line in run.stdout.splitlines()
                               if line.startswith("TPU_PROFILE ")]
                    if len(samples) != 1 or len(samples[0]) != 4:
                        raise RuntimeError("expected exactly one TPU_PROFILE row from vvp")
                    busy, accepted, stalled, drained = map(int, samples[0])
                    if accepted != inner or busy != accepted + stalled + drained:
                        raise RuntimeError("invalid TPU cycle accounting")
                    useful = tile_rows * tile_cols * inner
                    self.profile.writerow([row, col, tile_rows, tile_cols, inner, busy,
                                           accepted, stalled, drained, useful, TILE * TILE * busy])
                for i in range(tile_rows):
                    start = i * TILE
                    result[row + i][col:col + tile_cols] = words[start:start + tile_cols]
        if result != cpu_matmul(left, right):
            raise RuntimeError(f"RTL and CPU disagree on a {rows}x{inner}x{cols} product")
        return result
