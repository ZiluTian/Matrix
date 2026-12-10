#!/usr/bin/env bash
# list_sim_designs.sh - profiles whose self-checking testbench runs with only
# Icarus Verilog. A profile opts out by adding sim.requires-toolchain, which
# documents the extra compiler, ISS, or data fixture it needs.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

shopt -s nullglob
for rtl in designs/*/rtl.f; do
    dir="$(dirname "$rtl")"
    name="$(basename "$dir")"
    [[ -s "$dir/sim.f" && -s "$dir/sim.top" ]] || continue
    [[ -f "$dir/sim.requires-toolchain" ]] && continue
    echo "$name"
done
