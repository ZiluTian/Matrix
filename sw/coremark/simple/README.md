# Upstream simple native port

`core_portme.c`, `core_portme.h`, and `core_portme.mak` are the example
self-hosted port. On a compatible host with GCC, run
`make PORT_DIR=simple` from `sw/coremark`. For verification, inspect
`run1.log` and `run2.log` for `Correct operation validated.`; see the
[upstream build guide](../README.md#building-and-running).
