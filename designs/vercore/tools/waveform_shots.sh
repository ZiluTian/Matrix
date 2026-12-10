#!/usr/bin/env bash
# waveform_shots.sh - render GTKWave waveform PNGs (authentic GTKWave
# PostScript renderer, headless via Xvfb + Tcl API).
#
# Three renders from build/t_mul.vcd:
#   1. window  [940 ns,1200 ns)  : case {0,0} zero-product handshake + stalls
#   2. products [2000 ns,2300 ns): directed cases with real products in result_q
#   3. full run overview       : all 9,295 cycles
#
# PS -> PNG with ImageMagick (rotate +90 = GTKWave's portrait-page rotation,
# then trim white margins).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

render() {  # render <vcd> <t0|-> <t1|-> <out.png> <ps-file>
  local vcd=$1 t0=$2 t1=$3 out=$4 ps=$5
  if [ "$t0" != "-" ]; then
    python3 ../../tools/visualization/vcd_slice.py "$vcd" \
      "build/w_$(basename "$out" .png).vcd" "$t0" "$t1" || return 1
    vcd="build/w_$(basename "$out" .png).vcd"
  fi
  xvfb-run -a -s '-screen 0 1900x1100x24 -nolisten tcp' \
    env PS_OUT="$ROOT/$ps" timeout 240 gtkwave "$vcd" \
    --script tools/t_mul_export.tcl >/dev/null 2>&1 || return 1
  convert -density 150 -background white -rotate 90 -trim +repage \
    "$ROOT/$ps" "$out" || return 1
  convert "$out" -colorspace Gray \
    -format "$out mean=%[fx:mean] %wx%h\n" info:
}

render build/t_mul.vcd 940000 1200000 \
  results/waveforms/gtkwave_t_mul_window.png build/gtkwave_window.ps
render build/t_mul.vcd 2000000 2300000 \
  results/waveforms/gtkwave_t_mul_products.png build/gtkwave_products.ps
render build/t_mul.vcd - - \
  results/waveforms/gtkwave_t_mul_full.png build/gtkwave_full.ps

echo WAVEFORM_SHOTS_DONE
