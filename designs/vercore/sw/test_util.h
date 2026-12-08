/* test_util.h - VerCore bare-metal test harness
 *
 * Completion protocol: write the magic word to RESULT_ADDR (0x10), then
 * spin forever. The testbench watches that word:
 *   0x00000001       PASS
 *   0x0000BAAD       FAIL
 *   0xDEADC0DE       DONE (no pass/fail semantics, e.g. benchmarks)
 */
#ifndef TEST_UTIL_H
#define TEST_UTIL_H

#define RESULT_ADDR  0x10u
#define MAGIC_PASS   0x00000001u
#define MAGIC_FAIL   0x0000BAADu
#define MAGIC_DONE   0xDEADC0DEu

static inline void result_write(unsigned v)
{
    volatile unsigned *p = (volatile unsigned *)RESULT_ADDR;
    *p = v;
}

static inline void test_pass(void)
{
    result_write(MAGIC_PASS);
    for (;;)
        ;
}

static inline void test_fail(void)
{
    result_write(MAGIC_FAIL);
    for (;;)
        ;
}

static inline void test_done(void)
{
    result_write(MAGIC_DONE);
    for (;;)
        ;
}

/* Compare-based check: fail fast on first mismatch. */
#define CHECK(cond) \
    do { if (!(cond)) test_fail(); } while (0)

/* Counting check for loops: record mismatches, report at end. */
typedef struct {
    unsigned long fails;
} check_state_t;

#define CHECK_ACCUM(st, cond) \
    do { if (!(cond)) (st).fails++; } while (0)

#endif /* TEST_UTIL_H */