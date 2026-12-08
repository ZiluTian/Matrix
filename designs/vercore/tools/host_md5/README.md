# Host-side MD5 checks

`host_md5.c` and `test_util.h` let the MD5 test run with a host C compiler.
`host_md5_check.sh` builds it and prints Python `hashlib` reference values.
`diff_md5.py` is a Python debugging aid for the implementation.

## Run and verify

From the VerCore design directory in WSL, run `bash tools/host_md5/host_md5_check.sh`.
The four host digests should match the `hashlib` digests for the empty,
`abc`, 64-byte, and 1000-byte inputs. For the actual CPU check, run
`bash tools/run_test.sh t_md5` and expect `RESULT: PASS` and `mismatches=0`.
