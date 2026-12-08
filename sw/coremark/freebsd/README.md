# Upstream FreeBSD port

[`core_portme.mak`](core_portme.mak) configures the upstream hosted build
for FreeBSD. With the required compiler and GNU Make on FreeBSD, run
`gmake PORT_DIR=freebsd` from `sw/coremark`. Check `run1.log` and
`run2.log` for `Correct operation validated.` using the
[upstream run rules](../README.md#run-rules).
