/* hello.c - the worked example of the pipeline tour (example/README.md).
 *
 * The smallest program that still walks every interesting path:
 * a store, a load, a dependent add (forwarding), a branch, and one
 * ZMMUL multiply whose operands are opaque to the compiler (so the
 * core really executes `mul`, not a shift-add expansion of it).
 * The tour disassembly is built at -O0 so each C statement maps to
 * instructions 1:1; the regression build (tools/run_test.sh hello)
 * uses -O2 and folds the multiply away (same semantics, still
 * verified against Spike).
 */
#include "test_util.h"

static unsigned get_b(void)
{
    return *(volatile unsigned *)0x408;   /* opaque: no IPA at -O0 */
}

int main(void)
{
    volatile unsigned *io = (volatile unsigned *)0x400; /* scratch area */

    io[0] = 41u;          /* store 41             */
    io[2] = 3u;           /* the other mul operand lives in memory  */
    unsigned a = io[0];   /* load it back         */
    a = a + 1u;           /* dependent add        */
    io[1] = a;            /* store the result     */

    if (a != 42u) {       /* branch on the value  */
        test_fail();
        return 1;
    }

    unsigned m = a * get_b();   /* ZMMUL: 42 * 3 */
    CHECK(m == 126u);

    test_pass();
    return 0; /* not reached */
}
