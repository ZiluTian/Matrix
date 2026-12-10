#!/usr/bin/env bash
# install_klayout.sh - KLayout python module for the ORFS GDS step
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get install -y --no-install-recommends python3-pip 2>&1 | tail -1
pip3 install --break-system-packages -q klayout 2>&1 | tail -2
python3 -c 'import klayout; print("klayout", klayout.__version__, "OK")'
