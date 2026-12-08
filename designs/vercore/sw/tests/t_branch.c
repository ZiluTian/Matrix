/* t_branch.c - VerCore branch/jump directed test
 *
 * All branch types taken and not-taken, JAL/JALR, loops with back edges
 * (early branch resolution + 1-cycle penalty paths).
 */
#include "test_util.h"

static unsigned sum_loop(unsigned n)
{
    unsigned s = 0, i = 0;
    while (i < n) {          /* BGE/BLTU path */
        s += i;
        i++;
    }
    return s;
}

static unsigned countdown(unsigned n)
{
    unsigned c = n;
    do {
        c--;
    } while (c > 0);         /* BNE path */
    return c;
}

int main(void)
{
    unsigned i;

    /* --- straight-line branches, both outcomes --- */
    if (1 < 2)  CHECK(1); else test_fail();
    if (2 < 1)  test_fail(); else CHECK(1);
    if (5 == 5) CHECK(1); else test_fail();
    if (5 == 6) test_fail(); else CHECK(1);
    if ((int)-1 < 1) CHECK(1); else test_fail();     /* BLT signed */
    if ((unsigned)-1 > 0) CHECK(1); else test_fail();/* BGEU unsigned */

    /* --- JAL / function call-return --- */
    CHECK(sum_loop(10) == 45u);
    CHECK(sum_loop(0) == 0u);
    CHECK(countdown(5) == 0u);
    CHECK(countdown(1) == 0u);

    /* --- JALR through function pointer --- */
    {
        unsigned (*fp)(unsigned);
        fp = &sum_loop;
        CHECK(fp(3) == 3u);   /* 0+1+2 */
    }

    /* --- nested loops with mixed branch types --- */
    {
        unsigned t = 0;
        for (i = 0; i < 4; i++) {
            unsigned j;
            for (j = 0; j < 4; j++) {
                if (j == i)
                    t += 2;
                else
                    t += 1;
            }
        }
        /* i==0: j=0 match(+2), 1,2,3 (+3) = 5
         * i==1: 1, match, 2, 3        = 5 ... each row = 5, 4 rows = 20 */
        CHECK(t == 20u);
    }

    /* --- long forward branch (crosses several pipeline fills) --- */
    {
        unsigned x = 0;
        if (x == 0xFFFFFFFFu)
            x = 1;
        else if (x == 0xFFFFFFFEu)
            x = 2;
        else
            x = 3;
        CHECK(x == 3u);
    }

    test_pass();
    return 0;
}