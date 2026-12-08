# Upstream Linux port

[`core_portme.mak`](core_portme.mak) selects the POSIX implementation and
Linux build settings. On Linux, run `make PORT_DIR=linux` from `sw/coremark`.
Check `run1.log` and `run2.log` for `Correct operation validated.` using
the [upstream run rules](../README.md#run-rules). This exercises the host,
not the VerCore RTL.
