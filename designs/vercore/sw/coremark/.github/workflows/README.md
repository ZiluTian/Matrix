# Upstream CoreMark CI workflow

[`c-cpp.yml`](c-cpp.yml) describes EEMBC's Ubuntu job: check the upstream
file digests and run `make` in the CoreMark directory. To inspect the
digest results, use `cd sw/coremark` and `md5sum -c coremark.md5`.
The five C files report `OK`; `coremark.h` in this checkout reports
`FAILED` against the bundled manifest. The header predates these notes.
To check the VerCore benchmark itself, use the
[VerCore port's CRC verification](../../../coremark_port/README.md).
