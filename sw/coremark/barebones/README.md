# Upstream barebones port template

`core_portme.c`, `.h`, and `.mak` define the upstream port hooks;
`cvt.c` and `ee_printf.c` provide minimal output support. Follow
the [barebones porting guide](../barebones_porting.md) to adapt these
files and build with `PORT_DIR=barebones`.

On an adapted target, verify the timer and output hooks before checking
the benchmark's CRC validation. For this repo's target, use the
[VerCore port](../../coremark_port/README.md) and its recorded CRCs.
