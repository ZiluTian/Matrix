# Warp4 verification

[`warp4_tb.v`](warp4_tb.v) loads two four-element vectors into scratchpad,
supplies a short instruction stream, and reads the outputs back. It
checks all lanes with masks `0xf` and `0xb`, then unmasks to confirm the
inactive lane's register was unchanged. It also checks a delayed fetch,
busy-time host gating, serialized stores to one address, a masked
out-of-range load, an unaligned active load, and illegal decode.

Run the [simulation commands](../README.md#run-and-verify-in-simulation)
from the repository root. [`check_vectors.py`](check_vectors.py) parses
the simulator's lane results and compares them with 32-bit wrapping
addition in Python. Expect both the RTL pass line and `8/8 lane outputs
match`. Spike is useful for the scalar VerCore regression; the warp's
mask and lane semantics are checked here.
