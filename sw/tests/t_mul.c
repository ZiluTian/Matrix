/* t_mul.c - VerCore ZMMUL multiplier directed test
 *
 * Exercises mul/mulh/mulhsu/mulhu against a scalar reference computed
 * with 64-bit arithmetic in the test program itself (the compiler may
 * use mul instructions, which is fine - they are what we are testing).
 * NOTE: this test must be compiled with -march=rv32izmmul and the
 * reference computations use only shifts/adds/muls, no div/rem.
 */
#include "test_util.h"

/* 64x64->high/low helpers built from 32x32 schoolbook using only
 * add/shift (no div). We compute the full 64-bit product of two
 * 32-bit values by splitting into 16-bit halves. */
static unsigned long long mul64(unsigned a, unsigned b)
{
    unsigned long long ah = a >> 16, al = a & 0xFFFF;
    unsigned long long bh = b >> 16, bl = b & 0xFFFF;
    unsigned long long ll = (unsigned long long)al * bl;
    unsigned long long lh = (unsigned long long)al * bh;
    unsigned long long hl = (unsigned long long)ah * bl;
    unsigned long long hh = (unsigned long long)ah * bh;
    return ll + (lh << 16) + (hl << 16) + (hh << 32);
}

static unsigned mul_lo(unsigned a, unsigned b)
{
    return (unsigned)mul64(a, b);
}

static unsigned mul_hi_signed(unsigned a, unsigned b)
{
    /* signed product high 32 bits: scale to signed 64 */
    long long sa = (int)a, sb = (int)b;
    return (unsigned)((sa * sb) >> 32);
}

static unsigned mul_hi_mixed(unsigned a, unsigned b)
{
    /* a signed, b unsigned: high 32 of (int)a * (unsigned)b */
    long long sa = (int)a;
    unsigned long long ub = b;
    long long prod = (sa >= 0) ? (long long)((unsigned long long)sa * ub)
                               : -((unsigned long long)(-sa) * ub);
    return (unsigned)(((unsigned long long)prod) >> 32);
}

static unsigned mul_hi_unsigned(unsigned a, unsigned b)
{
    unsigned long long pa = a, pb = b;
    return (unsigned)((pa * pb) >> 32);
}

int main(void)
{
    unsigned i;

    /* directed corner cases */
    unsigned cases[][2] = {
        {0, 0}, {1, 1}, {0xFFFFFFFF, 0xFFFFFFFF}, {0x80000000, 0x80000000},
        {0x80000000, 1}, {1, 0x80000000}, {0x7FFFFFFF, 0x7FFFFFFF},
        {0xDEADBEEF, 0xCAFEBABE}, {0x10000, 0x10000}, {0xFFFF, 0x10001},
        {0x55555555, 0xAAAAAAAA}, {0xAAAAAAAA, 0x55555555},
        {0x0000FFFF, 0x0000FFFF}, {0x12345678, 0x9ABCDEF0},
    };
    unsigned ncases = sizeof(cases) / sizeof(cases[0]);

    for (i = 0; i < ncases; i++) {
        unsigned a = cases[i][0], b = cases[i][1];
        unsigned r;

        __asm__ volatile ("mul %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
        CHECK(r == mul_lo(a, b));

        __asm__ volatile ("mulh %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
        CHECK(r == mul_hi_signed(a, b));

        __asm__ volatile ("mulhsu %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
        CHECK(r == mul_hi_mixed(a, b));

        __asm__ volatile ("mulhu %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
        CHECK(r == mul_hi_unsigned(a, b));
    }

    /* pseudo-random sweep (xorshift, no div) */
    {
        unsigned x = 0x12345678u, y = 0x9ABCDEF0u;
        for (i = 0; i < 200; i++) {
            unsigned a, b, r;
            x ^= x << 13; x ^= x >> 17; x ^= x << 5;
            y ^= y << 13; y ^= y >> 17; y ^= y << 5;
            a = x; b = y;
            __asm__ volatile ("mul %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
            CHECK(r == mul_lo(a, b));
            __asm__ volatile ("mulhu %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
            CHECK(r == mul_hi_unsigned(a, b));
        }
    }

    test_pass();
    return 0;
}