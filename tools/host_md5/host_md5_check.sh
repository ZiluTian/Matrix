#!/usr/bin/env bash
# host_md5_check.sh - build + run the host MD5 harness, print expected values
set -euo pipefail
cd "$(dirname "$0")"
gcc -O2 -Wall -o host_md5 host_md5.c -I.
./host_md5
echo "--- expected (hashlib) ---"
python3 - <<'EOF'
import hashlib
print("empty  :", hashlib.md5(b"").hexdigest())
print("abc    :", hashlib.md5(b"abc").hexdigest())
print("64B    :", hashlib.md5(bytes(range(64))).hexdigest())
print("1000B  :", hashlib.md5(bytes((i*7+3)&0xFF for i in range(1000))).hexdigest())
EOF