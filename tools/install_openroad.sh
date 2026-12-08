#!/usr/bin/env bash
# install_openroad.sh - install OpenROAD (prebuilt deb) + yosys on WSL Ubuntu 24.04
set -euo pipefail
cd /root
DEB="openroad_26Q2-1164-g08f67ee5ec_amd64-ubuntu-24.04.deb"
URL="https://vaultlink.precisioninno.com/api/releases/26Q2-1164-g08f67ee5ec/${DEB}/download"

if [ ! -f "$DEB" ]; then
    echo "[install] downloading $DEB ..."
    curl -sL --max-time 600 -o "$DEB" "$URL"
fi
ls -l "$DEB"
echo "[install] apt install openroad deb ..."
export DEBIAN_FRONTEND=noninteractive
apt-get install -y "./$DEB" 2>&1 | tail -5
echo "[install] apt install yosys ..."
apt-get install -y yosys 2>&1 | tail -3
echo "[install] verify:"
openroad -version 2>&1 | head -3
yosys -V 2>&1 | head -1
echo "[install] DONE"
