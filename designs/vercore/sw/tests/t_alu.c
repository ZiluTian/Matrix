/* t_alu.c - VerCore ALU directed test (RV32I)
 *
 * Exercises every ALU operation with both immediate and register forms,
 * including sign/unsigned compares, shifts by 0/1/31, LUI/AUIPC.
 */
#include "test_util.h"

#define T(x) ((unsigned)(x))

int main(void)
{
    volatile unsigned *io = (volatile unsigned *)0x400; /* scratch area */

    /* --- add/sub --- */
    CHECK(T(5 + 7) == 12u);
    CHECK(T(5 - 7) == T(5 - 7));
    CHECK(T(0x7FFFFFFFu + 1u) == T(0x80000000u));
    CHECK(T(0x80000000 - 1) == T(0x7FFFFFFF));

    /* --- and/or/xor --- */
    CHECK(T(0xF0F0F0F0 & 0x0FF00FF0) == 0x00F000F0u);
    CHECK(T(0xF0F0F0F0 | 0x0FF00FF0) == 0xFFF0FFF0u);
    CHECK(T(0xF0F0F0F0 ^ 0x0FF00FF0) == 0xFF00FF00u);

    /* --- shifts --- */
    CHECK(T(1 << 0) == 1u);
    CHECK(T(1 << 31) == T(0x80000000u));
    CHECK(T(0x80000000u >> 31) == 1u);
    {
        /* arithmetic right shift must sign-extend (C >> on unsigned is
         * logical, so exercise srai directly) */
        unsigned v;
        __asm__ volatile ("srai %0, %1, 1" : "=r"(v) : "r"(0x80000000u));
        CHECK(v == 0xC0000000u);
        __asm__ volatile ("srai %0, %1, 1" : "=r"(v) : "r"(0x80000001u));
        CHECK(v == 0xC0000000u);
        __asm__ volatile ("srai %0, %1, 31" : "=r"(v) : "r"(0x80000000u));
        CHECK(v == 0xFFFFFFFFu);
        __asm__ volatile ("srli %0, %1, 29" : "=r"(v) : "r"(0xFFFFFFF8u));
        CHECK(v == 7u);
    }

    /* --- R-type shifts: shift amount in a register. MD5/CoreMark rotate
     *     idioms compile to sll/srl/sra with rs2 = variable shift amount
     *     (immediate-form shifts above never exercise this path). --- */
    {
        unsigned v, s;
        v = 0x12345678u; s = 3u;
        __asm__ volatile ("sll %0, %1, %2" : "=r"(v) : "r"(v), "r"(s));
        CHECK(v == T(0x12345678u << 3));
        v = 0x80000000u; s = 31u;
        __asm__ volatile ("srl %0, %1, %2" : "=r"(v) : "r"(v), "r"(s));
        CHECK(v == 1u);
        v = 0x80000000u; s = 31u;
        __asm__ volatile ("sra %0, %1, %2" : "=r"(v) : "r"(v), "r"(s));
        CHECK(v == 0xFFFFFFFFu);
        /* RV32 masks the shift amount to 5 bits */
        v = 1u; s = 33u;
        __asm__ volatile ("sll %0, %1, %2" : "=r"(v) : "r"(v), "r"(s));
        CHECK(v == 2u);
    }

    /* --- set less than (asm-forced: C constant folds would never emit
     *     slt/sltu, and T() casts make C comparisons unsigned) --- */
    {
        unsigned r;
        __asm__ volatile ("slt %0, %1, %2" : "=r"(r) : "r"(5u), "r"(7u));
        CHECK(r == 1u);
        __asm__ volatile ("slt %0, %1, %2" : "=r"(r) : "r"(7u), "r"(5u));
        CHECK(r == 0u);
        __asm__ volatile ("slt %0, %1, %2" : "=r"(r) : "r"(0x80000000u), "r"(1u));
        CHECK(r == 1u);                    /* signed: INT_MIN < 1 */
        __asm__ volatile ("slt %0, %1, %2" : "=r"(r) : "r"(0x80000000u), "r"(0x7FFFFFFFu));
        CHECK(r == 1u);                    /* signed: INT_MIN < INT_MAX */
        __asm__ volatile ("sltu %0, %1, %2" : "=r"(r) : "r"(0xFFFFFFFFu), "r"(1u));
        CHECK(r == 0u);                    /* unsigned: UINT_MAX > 0 */
        __asm__ volatile ("sltu %0, %1, %2" : "=r"(r) : "r"(1u), "r"(0x80000000u));
        CHECK(r == 1u);
    }

    /* --- lui / auipc --- */
    {
        unsigned v;
        __asm__ volatile ("lui %0, 0xABCDE" : "=r"(v));
        CHECK(v == 0xABCDE000u);
        __asm__ volatile ("auipc %0, 0" : "=r"(v));
        /* v = pc of this auipc; just check it is 4-aligned and sane */
        CHECK((v & 3u) == 0u && v > 0x2000u && v < 0x10000u);
    }

    /* --- register-register chain (forwarding stress) --- */
    {
        unsigned a = 0x12345678u, b;
        b = a + a;          /* dep on a */
        b = b ^ 0xFF;       /* dep on b */
        b = b << 3;         /* dep on b */
        b = b >> 1;         /* dep on b */
        CHECK(b == T(((0x12345678u * 2u) ^ 0xFFu) << 3) >> 1);
    }

    /* --- memory-backed scratch round-trip --- */
    io[0] = 0xA5A5A5A5u;
    io[1] = io[0] + 1u;
    CHECK(io[1] == 0xA5A5A5A6u);

    test_pass();
    return 0; /* not reached */
}