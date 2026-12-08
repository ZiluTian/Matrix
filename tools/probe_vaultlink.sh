#!/usr/bin/env bash
# probe_vaultlink.sh - find the direct .deb URL for the Ubuntu 24.04 OpenROAD build
set -uo pipefail
BASE="https://vaultlink.precisioninno.com"
echo "== headers =="
curl -sIL --max-time 30 "$BASE" | head -20
echo "== page body (first 60 lines) =="
curl -sL --max-time 30 "$BASE" | head -60
echo "== deb links =="
curl -sL --max-time 30 "$BASE" | grep -oiE '(https?://[^"'"'"' ]+\.deb|href="[^"]*"' | head -20
