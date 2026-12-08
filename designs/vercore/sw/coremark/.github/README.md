# Upstream GitHub configuration

[`workflows/`](workflows/README.md) holds EEMBC's upstream CI example.
GitHub Actions discovers workflows at the VerCore design directory, so the vendored
copy here is a reference. To reproduce its integrity check locally, run
`(cd sw/coremark && md5sum -c coremark.md5)` from the VerCore root.
In this checkout the five listed C files report `OK`; the existing
`coremark.h` does not match the upstream manifest. See the
[workflow notes](workflows/README.md) for the VerCore verification entry point.
