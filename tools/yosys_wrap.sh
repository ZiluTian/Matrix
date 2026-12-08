#!/usr/bin/env bash
# yosys_wrap.sh - dump the environment ORFS passes to yosys, then exec real yosys
env | sort > /tmp/yosys_env_dump.txt
echo "=== argv: $*" >> /tmp/yosys_env_dump.txt
exec /usr/bin/yosys "$@"
