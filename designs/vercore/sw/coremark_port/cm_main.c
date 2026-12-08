/* cm_main.c - VerCore CoreMark driver (2K performance run)
 *
 * Replaces core_main.c's OS/reporting machinery with the bare-metal
 * magic-word protocol, but runs the UNMODIFIED EEMBC benchmark kernels
 * (core_list_join.c, core_matrix.c, core_state.c, core_util.c) through
 * the stock iterate() loop (copied verbatim from core_main.c below).
 *
 * Configuration == core_main.c's "2K performance run" (known_id = 3):
 *   seed1 = 0, seed2 = 0, seed3 = 0x66, TOTAL_DATA_SIZE = 2000
 *   (666 bytes per algorithm), all three algorithms, fixed ITERATIONS.
 * EEMBC published CRCs for this configuration (core_main.c known_id = 3):
 *   crclist = 0xe714, crcmatrix = 0x1fd7, crcstate = 0x8e3a
 *
 * Measurement: the program cannot read the cycle counter, so START/STOP
 * marker words are stored to 0x14 around the timed iterate() region; the
 * testbench (tb/vercore_tb.v) records cycle/instruction counts at those
 * stores and reports the timed region. The CoreMark score is computed
 * offline:  score = ITERATIONS * f_Hz / timed_cycles.
 *
 * Memory map additions (directed tests never touch these):
 *   0x14  timing marker ('STAR' = 0x53544152, 'STOP' = 0x53544F50)
 *   0x18  crclist    0x1c  crcmatrix   0x20  crcstate   0x24  crc
 *   0x10  completion magic (test_util.h): PASS / FAIL
 */
#include "coremark.h"
#include "test_util.h"

#define CM_MARK_ADDR  0x14u
#define CM_START_MARK 0x53544152u   /* 'STAR' */
#define CM_STOP_MARK  0x53544F50u   /* 'STOP' */

/* core_util.c (SEED_VOLATILE method) references these symbols */
volatile ee_s32 seed1_volatile = 0;
volatile ee_s32 seed2_volatile = 0;
volatile ee_s32 seed3_volatile = 0x66;
volatile ee_s32 seed4_volatile = ITERATIONS;
volatile ee_s32 seed5_volatile = 0;

/* port stubs (declared by core_portme.h; not used by this driver's flow,
 * provided so the kernels and any core_main.c-style code link cleanly) */
ee_u32 default_num_contexts = 1;

void portable_init(core_portable *p, int *argc, char *argv[])
{
    (void)argc;
    (void)argv;
    p->portable_id = 1;
}

void portable_fini(core_portable *p)
{
    p->portable_id = 0;
}

int ee_printf(const char *fmt, ...)
{
    (void)fmt;
    return 0;
}

static ee_u8 static_memblk[TOTAL_DATA_SIZE] __attribute__((aligned(4)));

/* ----------------------------------------------------------------------
 * iterate() - verbatim from coremark/core_main.c (EEMBC CoreMark 1.x).
 * Runs the stock benchmark loop: core_bench_list(+1/-1) per iteration;
 * the matrix and state kernels execute inside via calc_func caching.
 * ---------------------------------------------------------------------- */
void *
iterate(void *pres)
{
    ee_u32        i;
    ee_u16        crc;
    core_results *res        = (core_results *)pres;
    ee_u32        iterations = res->iterations;
    res->crc                 = 0;
    res->crclist             = 0;
    res->crcmatrix           = 0;
    res->crcstate            = 0;

    for (i = 0; i < iterations; i++)
    {
        crc      = core_bench_list(res, 1);
        res->crc = crcu16(crc, res->crc);
        crc      = core_bench_list(res, -1);
        res->crc = crcu16(crc, res->crc);
        if (i == 0)
            res->crclist = res->crc;
    }
    return NULL;
}

/* ---------------------------------------------------------------------- */

static void mark_write(unsigned v)
{
    (*(volatile unsigned *)CM_MARK_ADDR) = v;
}

int main(void)
{
    core_results res;
    ee_u32 per_alg;

    /* --- 2K performance run configuration (core_main.c known_id = 3) --- */
    res.seed1      = 0;
    res.seed2      = 0;
    res.seed3      = 0x66;
    res.iterations = ITERATIONS;
    res.execs      = ALL_ALGORITHMS_MASK;
    res.err        = 0;
    res.crc        = 0;
    res.crclist    = 0;
    res.crcmatrix  = 0;
    res.crcstate   = 0;

    res.memblock[0] = (void *)static_memblk;
    res.size        = TOTAL_DATA_SIZE;
    per_alg         = res.size / NUM_ALGORITHMS;   /* 666 for 2000 */

    /* same block partitioning as core_main.c (j-th block at + size*j) */
    res.memblock[1] = (char *)static_memblk;
    res.memblock[2] = (char *)static_memblk + per_alg;
    res.memblock[3] = (char *)static_memblk + 2 * per_alg;

    /* data init (core_main.c lines: core_list_init / core_init_matrix /
     * core_init_state with results[0].size per algorithm) */
    res.list = core_list_init(per_alg, res.memblock[1], res.seed1);
    core_init_matrix(per_alg, res.memblock[2],
                     (ee_s32)res.seed1 | (((ee_s32)res.seed2) << 16),
                     &res.mat);
    core_init_state(per_alg, res.seed1, res.memblock[3]);

    /* --- timed region: exactly core_main.c's start_time/iterate/stop_time */
    mark_write(CM_START_MARK);
    iterate(&res);
    mark_write(CM_STOP_MARK);

    /* --- publish results for post-run inspection --- */
    (*(volatile unsigned *)0x18u) = res.crclist;
    (*(volatile unsigned *)0x1cu) = res.crcmatrix;
    (*(volatile unsigned *)0x20u) = res.crcstate;
    (*(volatile unsigned *)0x24u) = res.crc;

    /* --- validate against EEMBC published CRCs (known_id = 3) ---
     * (from core_main.c tables: list_known_crc[3]=0xe714,
     *  matrix_known_crc[3]=0x1fd7, state_known_crc[3]=0x8e3a;
     *  NB 0x8d84 is state_known_crc[4] = validation run, not this one) */
    if (res.crclist   != 0xe714u ||
        res.crcmatrix != 0x1fd7u ||
        res.crcstate  != 0x8e3au)
        test_fail();

    test_pass();
    return 0; /* not reached */
}