/* host test_util.h - stubs for host-side testing of t_md5.c */
#ifndef TEST_UTIL_H
#define TEST_UTIL_H
static void test_pass(void) { }
static void test_fail(void) { }
#define CHECK(cond) do { if (!(cond)) test_fail(); } while (0)
#endif