/* t_mem.c - VerCore load/store directed test
 *
 * Byte/half/word stores and sign/zero-extended loads, unaligned-ish
 * patterns within aligned words, scratch area round-trips.
 */
#include "test_util.h"

#define SCRATCH 0x500   /* scratch data area (avoid code at 0x2000+) */

int main(void)
{
    volatile unsigned char  *b = (volatile unsigned char *)SCRATCH;
    volatile unsigned short *h = (volatile unsigned short *)SCRATCH;
    volatile unsigned       *w = (volatile unsigned *)SCRATCH;

    /* --- word store/load --- */
    w[0] = 0xDEADBEEFu;
    CHECK(w[0] == 0xDEADBEEFu);

    /* --- byte store/load, sign + zero extend --- */
    b[0] = 0x7F;
    CHECK(b[0] == 0x7Fu);
    CHECK((signed char)b[0] == 0x7F);
    b[1] = 0x80;
    CHECK(b[1] == 0x80u);
    CHECK((signed char)b[1] == -128);
    /* LB of byte 1 should sign-extend to 0xFFFFFF80 */
    {
        unsigned v;
        __asm__ volatile ("lb %0, 1(%1)" : "=r"(v) : "r"(b));
        CHECK(v == 0xFFFFFF80u);
        __asm__ volatile ("lbu %0, 1(%1)" : "=r"(v) : "r"(b));
        CHECK(v == 0x80u);
    }

    /* --- half store/load, sign + zero extend --- */
    h[0] = 0x1234;
    CHECK(h[0] == 0x1234u);
    h[1] = 0x8000;
    {
        unsigned v;
        __asm__ volatile ("lh %0, 2(%1)" : "=r"(v) : "r"(b));
        CHECK(v == 0xFFFF8000u);
        __asm__ volatile ("lhu %0, 2(%1)" : "=r"(v) : "r"(b));
        CHECK(v == 0x8000u);
    }

    /* --- byte stores must not clobber neighbors --- */
    w[1] = 0x11223344u;
    b[4] = 0xFF;             /* overwrites low byte of w[1] */
    CHECK(w[1] == 0x112233FFu);
    b[5] = 0x00;
    CHECK(w[1] == 0x112200FFu);
    h[2] = 0xA5A5;           /* bytes 4,5 */
    CHECK(w[1] == 0x1122A5A5u);

    /* --- load-use chain through memory (hazard stress) --- */
    {
        unsigned a = w[1];       /* load */
        a = a + 1u;              /* immediate use: load-use stall */
        a = a ^ a;               /* back-to-back dep */
        CHECK(a == 0u);
    }

    test_pass();
    return 0;
}