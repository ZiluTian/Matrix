# Upstream Zephyr module metadata

[`module.yml`](module.yml) names the CoreMark module and declares
external CMake and Kconfig integration. It is read by a Zephyr workspace
that provides that integration; this folder does not contain a complete
Zephyr application. Verify that the workspace discovers `coremark` and
that the target application's benchmark output passes the
[upstream CRC checks](../README.md#validation).
