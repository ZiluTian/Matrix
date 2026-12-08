/* host_md5.c - run the MD5 core from sw/tests/t_md5.c natively and print
 * the digest of each test vector, to compare against hashlib. */
#define main t_md5_orig_main
#include "../../sw/tests/t_md5.c"
#undef main

#include <stdio.h>

static void show(const char *name, const unsigned char *msg, unsigned len)
{
    unsigned char got[16];
    int i;
    md5(msg, len, got);
    printf("%-7s: ", name);
    for (i = 0; i < 16; i++)
        printf("%02x", got[i]);
    printf("\n");
}

int main(void)
{
    unsigned char buf64[64], buf1000[1000];
    int i;
    for (i = 0; i < 64; i++)
        buf64[i] = (unsigned char)i;
    for (i = 0; i < 1000; i++)
        buf1000[i] = (unsigned char)((i * 7u + 3u) & 0xFFu);
    show("empty", (const unsigned char *)"", 0);
    show("abc", (const unsigned char *)"abc", 3);
    show("64B", buf64, 64);
    show("1000B", buf1000, 1000);
    return 0;
}