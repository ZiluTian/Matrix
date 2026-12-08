#!/usr/bin/env python3
"""diff_md5.py - transliterate the C md5() from sw/tests/t_md5.c literally
into Python, run it on 'abc', and diff round states against a canonical
RFC 1321 implementation to find the first divergence."""
import struct

K = [
    0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee,
    0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
    0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
    0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
    0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa,
    0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
    0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed,
    0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
    0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
    0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
    0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05,
    0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
    0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039,
    0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
    0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
    0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
]
S = ([7, 12, 17, 22] * 4 + [5, 9, 14, 20] * 4 +
     [4, 11, 16, 23] * 4 + [6, 10, 15, 21] * 4)
M32 = 0xFFFFFFFF


def rotl(x, n):
    return ((x << n) | (x >> (32 - n))) & M32


def rd_le32(p, i):
    return p[i] | (p[i + 1] << 8) | (p[i + 2] << 16) | (p[i + 3] << 24)


def md5_block_c(h, blk, trace=None):
    """Literal transliteration of md5_block() from t_md5.c."""
    a, b, c, d = h[0], h[1], h[2], h[3]
    M = [rd_le32(blk, 4 * i) for i in range(16)]
    for i in range(64):
        if i < 16:
            f = (b & c) | ((~b & M32) & d)
            g = i
        elif i < 32:
            f = (d & b) | ((~d & M32) & c)
            g = (5 * i + 1) & 15
        elif i < 48:
            f = b ^ c ^ d
            g = (3 * i + 5) & 15
        else:
            f = c ^ (b | ((~d) & M32))
            g = (7 * i) & 15
        f = (f + a + K[i] + M[g]) & M32
        a, d, c = d, c, b
        b = (b + rotl(f, S[i])) & M32
        if trace is not None:
            trace.append((i, g, f, a, b, c, d))
    return [(h[j] + x) & M32 for j, x in enumerate((a, b, c, d))]


def md5_c(msg):
    """Literal transliteration of md5() from t_md5.c."""
    h = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476]
    total_bits = (len(msg) * 8) & M32  # 'unsigned' 32-bit in C
    buf = bytearray(msg)
    buf.append(0x80)
    padded_len = len(msg) + 1
    while padded_len % 64 != 56:
        buf.append(0x00)
        padded_len += 1
    for i in range(8):
        buf.append((total_bits >> (8 * i)) & 0xFF)
    padded_len += 8
    for i in range(0, padded_len, 64):
        h = md5_block_c(h, buf[i:i + 64])
    return b"".join(struct.pack("<I", x) for x in h)


def md5_ref(msg):
    """Canonical RFC 1321 implementation for comparison."""
    import hashlib
    return hashlib.md5(msg).digest()


msg = b"abc"
got = md5_c(msg)
want = md5_ref(msg)
print("md5_c(abc)  :", got.hex())
print("hashlib(abc):", want.hex())
print("MATCH" if got == want else "MISMATCH")

# round-state trace of the C transliteration for inspection
trace = []
h = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476]
blk = bytearray(msg) + b"\x80"
while len(blk) % 64 != 56:
    blk += b"\x00"
blk += struct.pack("<I", (len(msg) * 8) & 0xFFFFFFFF) + b"\x00\x00\x00\x00"
md5_block_c(h, blk, trace)
print("\nfirst 8 rounds (i, g, f, a, b, c, d):")
for row in trace[:8]:
    print("  ", [hex(v) if isinstance(v, int) else v for v in row])