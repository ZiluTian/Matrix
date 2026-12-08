#!/usr/bin/env bash
# probe_vaultlink2.sh - dig the VaultLink JS bundle for API/download endpoints
set -uo pipefail
BASE="https://vaultlink.precisioninno.com"
JS=$(curl -sL --max-time 30 "$BASE" | grep -oE '/assets/index-[^"]+\.js' | head -1)
echo "bundle: $JS"
curl -sL --max-time 60 "$BASE$JS" -o /tmp/vl.js
wc -c /tmp/vl.js
echo "== strings with deb/api/download =="
grep -oE '"[^"]*(deb|api|download|release)[^"]*"' /tmp/vl.js | sort -u | head -40
echo "== fetch/axios urls =="
grep -oE '(https?://[^"'"'"' ]+|/api/[a-zA-Z0-9/_-]+)' /tmp/vl.js | sort -u | head -40
