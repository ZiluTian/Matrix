#!/usr/bin/env bash
# Run the ASAP7 KLayout rule expressions on the archived v2 GDS in flat mode.
set -euo pipefail

cd "$(dirname "$0")/.."
gds="$PWD/pnr/runs/v2/6_final.gds"
deck=/root/ORFS-may/flow/platforms/asap7/drc/asap7.lydrc
out="$PWD/build/drc-flat"
mkdir -p "$out"

# Change the execution mode only: flatten, disable tiling, and use one thread.
sed -e '/^tiles(/d' -e '/^tile_borders(/d' \
    -e 's/^deep\r\?$/flat/' -e 's/^threads(8)/threads(1)/' \
    "$deck" > "$out/asap7-flat.lydrc"
grep -qx flat "$out/asap7-flat.lydrc"

sha256sum "$gds" "$deck" "$out/asap7-flat.lydrc" | tee "$out/inputs.sha256"
klayout -v
/usr/bin/time -v klayout -zz -rd "in_gds=$gds" \
    -rd "report_file=$out/6_drc.lyrdb" -r "$out/asap7-flat.lydrc" \
    > "$out/klayout.log" 2>&1

python3 - "$out/6_drc.lyrdb" <<'PY' > "$out/6_drc_count.rpt"
import sys
import xml.etree.ElementTree as ET

report = ET.parse(sys.argv[1]).getroot()
if report.tag != "report-database" or report.find("items") is None:
    raise SystemExit("not a KLayout report database with an items section")
print(len(report.findall("./items/item")))
PY
cat "$out/6_drc_count.rpt"
