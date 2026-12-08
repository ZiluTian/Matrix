/* t_md5.c - VerCore MD5 functional test + workload
 *
 * RFC 1321 MD5 implementation (pure C, no div/rem), checked against
 * known-answer vectors, then exercised as a compute workload.
 *
 * Vectors (computed with host hashlib):
 *   md5("")      = d41d8cd98f00b204e9800998ecf8427e
 *   md5("abc")   = 900150983cd24fb0d6963f7d28e17f72
 *   md5(0x00..0x3f) = b2d3f56bc197fd985d5965079b5e7148
 *   md5((i*7+3)&0xff, i<1000) = 10046f077f2082ac19676b8079f1cb1a
 */
#include "test_util.h"

/* ---------------- MD5 core ---------------- */

static const unsigned K[64] = {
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
    0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391
};

static const unsigned S[64] = {
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
    5,  9, 14, 20, 5,  9, 14, 20, 5,  9, 14, 20, 5,  9, 14, 20,
    4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
    6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21
};

#define ROTL(x, n) (((x) << (n)) | ((x) >> (32 - (n))))

static unsigned rd_le32(const unsigned char *p)
{
    return (unsigned)p[0] | ((unsigned)p[1] << 8) |
           ((unsigned)p[2] << 16) | ((unsigned)p[3] << 24);
}

static void md5_block(unsigned h[4], const unsigned char *blk)
{
    unsigned M[16];
    int i;
    unsigned a = h[0], b = h[1], c = h[2], d = h[3];

    for (i = 0; i < 16; i++)
        M[i] = rd_le32(blk + 4 * i);

    for (i = 0; i < 64; i++) {
        unsigned f;
        int g;
        if (i < 16)      { f = (b & c) | ((~b) & d); g = i; }
        else if (i < 32) { f = (d & b) | ((~d) & c); g = (5 * (unsigned)i + 1) & 15; }
        else if (i < 48) { f = b ^ c ^ d;            g = (3 * (unsigned)i + 5) & 15; }
        else             { f = c ^ (b | (~d));       g = (7 * (unsigned)i) & 15; }
        f = f + a + K[i] + M[g];
        a = d;
        d = c;
        c = b;
        b = b + ROTL(f, S[i]);
    }
    h[0] += a; h[1] += b; h[2] += c; h[3] += d;
}

/* MD5 of msg[0..len-1] into out[16] (digest bytes, little-endian order) */
static void md5(const unsigned char *msg, unsigned len, unsigned char out[16])
{
    unsigned h[4] = { 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476 };
    unsigned total_bits = len * 8u;
    unsigned padded_len;
    unsigned char buf[1024 + 128];
    unsigned i;

    /* padding: 0x80, zeros, 64-bit little-endian bit length */
    for (i = 0; i < len; i++)
        buf[i] = msg[i];
    buf[len] = 0x80;
    padded_len = len + 1;
    while ((padded_len % 64) != 56) {
        buf[padded_len] = 0x00;
        padded_len++;
    }
    /* 64-bit little-endian bit length. NB: total_bits is 32-bit, so the
     * upper 4 bytes must come from len>>29 (== (len*8)>>32); shifting a
     * 32-bit value by >=32 is UB (x86/RISC-V mask the count to 5 bits,
     * which would duplicate the low bytes into the high ones). */
    {
        unsigned lo = total_bits;      /* low 32 bits of the bit count */
        unsigned hi = len >> 29;       /* high 32 bits */
        for (i = 0; i < 4; i++)
            buf[padded_len + i] = (unsigned char)((lo >> (8 * i)) & 0xFF);
        for (i = 0; i < 4; i++)
            buf[padded_len + 4 + i] = (unsigned char)((hi >> (8 * i)) & 0xFF);
    }
    padded_len += 8;

    for (i = 0; i < padded_len; i += 64)
        md5_block(h, buf + i);

    for (i = 0; i < 4; i++) {
        out[4 * i + 0] = (unsigned char)(h[i] & 0xFF);
        out[4 * i + 1] = (unsigned char)((h[i] >> 8) & 0xFF);
        out[4 * i + 2] = (unsigned char)((h[i] >> 16) & 0xFF);
        out[4 * i + 3] = (unsigned char)((h[i] >> 24) & 0xFF);
    }
}

/* ---------------- test ---------------- */

static int cmp_digest(const unsigned char *got, const unsigned char *want)
{
    int i;
    for (i = 0; i < 16; i++)
        if (got[i] != want[i])
            return 0;
    return 1;
}

static void check_vec(const unsigned char *msg, unsigned len,
                      const unsigned char *want)
{
    unsigned char got[16];
    md5(msg, len, got);
    if (!cmp_digest(got, want))
        test_fail();
}

int main(void)
{
    unsigned char empty[1] = { 0 };
    unsigned char abc[3] = { 'a', 'b', 'c' };
    unsigned char buf64[64];
    unsigned char buf1000[1000];
    unsigned i;

    /* vector 1: empty string */
    static const unsigned char want_empty[16] = {
        0xd4, 0x1d, 0x8c, 0xd9, 0x8f, 0x00, 0xb2, 0x04,
        0xe9, 0x80, 0x09, 0x98, 0xec, 0xf8, 0x42, 0x7e
    };
    check_vec(empty, 0, want_empty);

    /* vector 2: "abc" */
    static const unsigned char want_abc[16] = {
        0x90, 0x01, 0x50, 0x98, 0x3c, 0xd2, 0x4f, 0xb0,
        0xd6, 0x96, 0x3f, 0x7d, 0x28, 0xe1, 0x7f, 0x72
    };
    check_vec(abc, 3, want_abc);

    /* vector 3: bytes 0x00..0x3f */
    for (i = 0; i < 64; i++)
        buf64[i] = (unsigned char)i;
    static const unsigned char want_64[16] = {
        0xb2, 0xd3, 0xf5, 0x6b, 0xc1, 0x97, 0xfd, 0x98,
        0x5d, 0x59, 0x65, 0x07, 0x9b, 0x5e, 0x71, 0x48
    };
    check_vec(buf64, 64, want_64);

    /* vector 4: 1000-byte pattern (i*7+3)&0xff */
    for (i = 0; i < 1000; i++)
        buf1000[i] = (unsigned char)((i * 7u + 3u) & 0xFFu);
    static const unsigned char want_1000[16] = {
        0x10, 0x04, 0x6f, 0x07, 0x7f, 0x20, 0x82, 0xac,
        0x19, 0x67, 0x6b, 0x80, 0x79, 0xf1, 0xcb, 0x1a
    };
    check_vec(buf1000, 1000, want_1000);

    test_pass();
    return 0;
}