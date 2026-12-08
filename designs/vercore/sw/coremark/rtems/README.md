# Upstream RTEMS support

[`core_portme.mak`](core_portme.mak) configures the shared POSIX port
without `librt`. [`init.c`](init.c) supplies RTEMS initialization.
Use these sources with a configured RTEMS SDK and board or simulator,
following the [upstream build guide](../README.md#building-and-running).
On that target, verify both benchmark inputs against the upstream CRC
validation message, `Correct operation validated.`.
