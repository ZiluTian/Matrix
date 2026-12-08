# Upstream POSIX support

`core_portme.c`, `core_portme.h`, `core_portme_posix_overrides.h`, and
`core_portme.mak` provide the hosted timing, configuration, and build
hooks used by several operating system ports. To exercise them on Linux,
run `make PORT_DIR=linux` from `sw/coremark`. The generated `run1.log`
and `run2.log` should report `Correct operation validated.`.
