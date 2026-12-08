/* core_portme.h - VerCore (RV32I + ZMMUL) CoreMark port configuration
 *
 * Bare-metal port for the Design Conductor reproduction:
 *   - no FPU (RV32I base only; the matrix benchmark uses the integer
 *     MATDAT path - coremark.h hardcodes MATDAT_INT=1 - so no floating
 *     point is ever needed and HAS_FLOAT=0 is correct)
 *   - no OS, no stdio, no wall-clock time: the testbench measures cycles
 *     directly (see cm_main.c START/STOP markers and tb/vercore_tb.v)
 *   - static data block (no malloc)
 *   - fixed iteration count supplied via -DITERATIONS=n (no auto-calibration,
 *     which would require a wall clock)
 */
#ifndef CORE_PORTME_H
#define CORE_PORTME_H

#ifndef HAS_FLOAT
#define HAS_FLOAT 0
#endif
#ifndef HAS_TIME_H
#define HAS_TIME_H 0
#endif
#ifndef USE_CLOCK
#define USE_CLOCK 0
#endif
#ifndef HAS_STDIO
#define HAS_STDIO 0
#endif
#ifndef HAS_PRINTF
#define HAS_PRINTF 0
#endif
#ifndef CORE_DEBUG
#define CORE_DEBUG 0
#endif

#ifndef COMPILER_VERSION
#ifdef __GNUC__
#define COMPILER_VERSION "GCC" __VERSION__
#else
#define COMPILER_VERSION "unknown"
#endif
#endif
#ifndef COMPILER_FLAGS
#define COMPILER_FLAGS "-march=rv32izmmul -mabi=ilp32 -O2"
#endif
#ifndef MEM_LOCATION
#define MEM_LOCATION "STATIC"
#endif

/* Data types */
typedef signed short   ee_s16;
typedef unsigned short ee_u16;
typedef signed int     ee_s32;
typedef double         ee_f32;   /* unused: HAS_FLOAT=0 */
typedef unsigned char  ee_u8;
typedef unsigned int   ee_u32;
typedef ee_u32         ee_ptr_int;
typedef unsigned int   ee_size_t;
#define NULL ((void *)0)
#define align_mem(x) (void *)(4 + (((ee_ptr_int)(x) - 1) & ~3))

/* Timing type: cycles are counted by the testbench, not by the program,
 * so the in-program tick type is irrelevant (kept for coremark.h). */
#define CORETIMETYPE ee_u32
typedef ee_u32 CORE_TICKS;

#ifndef SEED_METHOD
#define SEED_METHOD SEED_VOLATILE
#endif
#ifndef MEM_METHOD
#define MEM_METHOD MEM_STATIC
#endif
#ifndef MULTITHREAD
#define MULTITHREAD 1
#define USE_PTHREAD 0
#define USE_FORK    0
#define USE_SOCKET  0
#endif
#ifndef MAIN_HAS_NOARGC
#define MAIN_HAS_NOARGC 1
#endif
#ifndef MAIN_HAS_NORETURN
#define MAIN_HAS_NORETURN 0
#endif

extern ee_u32 default_num_contexts;

typedef struct CORE_PORTABLE_S
{
    ee_u8 portable_id;
} core_portable;

void portable_init(core_portable *p, int *argc, char *argv[]);
void portable_fini(core_portable *p);

#if !defined(PROFILE_RUN) && !defined(PERFORMANCE_RUN) && !defined(VALIDATION_RUN)
#if (TOTAL_DATA_SIZE == 1200)
#define PROFILE_RUN 1
#elif (TOTAL_DATA_SIZE == 2000)
#define PERFORMANCE_RUN 1
#else
#define VALIDATION_RUN 1
#endif
#endif

/* VerCore has no printf. cm_main.c provides a no-op definition so the
 * kernels link even if CORE_DEBUG were ever enabled. */
int ee_printf(const char *fmt, ...);

#endif /* CORE_PORTME_H */