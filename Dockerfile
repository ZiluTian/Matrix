# syntax=docker/dockerfile:1
# Pinned Ubuntu 24.04 environment for simulation and the ORFS flow.
# Build:  docker build -t rtl-playground .
# Use:    docker run --rm -it -v "$PWD:/work" rtl-playground
#
# The image runs as an unprivileged user and keeps every tool outside /root,
# so the repository works the same on a laptop, in CI, and in a devcontainer.
FROM ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive
# ORFS worktree contemporary with the prebuilt OpenROAD 26Q2 build.
ARG ORFS_REF=b23706a6c819d073aa826bc51a6f2267a4697d70
ARG YOSYS_REF=bc7e35f27133e965440d3a3ae6bd818ad71de735
ARG OPENROAD_DEB=openroad_26Q2-1164-g08f67ee5ec_amd64-ubuntu-24.04.deb
ARG OPENROAD_URL=https://vaultlink.precisioninno.com/api/releases/26Q2-1164-g08f67ee5ec/${OPENROAD_DEB}/download
# Digest of the package used for the archived runs.
ARG OPENROAD_SHA256=f3f1eeaa18f327503f72cc45dcef5b1514ec2e89726ec53b4553bf4f951168a3

RUN apt-get update && apt-get install -y --no-install-recommends \
        autoconf automake bison build-essential ca-certificates clang cmake \
        curl flex git git-lfs iverilog jq libffi-dev libreadline-dev libtcl8.6 \
        make ninja-build pkg-config python3 python3-dev python3-venv \
        tcl-dev xvfb zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

# Python helpers used by the Pico-LLM checks and placement figures.
RUN python3 -m venv /opt/flow-python \
    && /opt/flow-python/bin/pip install --no-cache-dir \
        matplotlib==3.9.4 numpy==1.26.4 klayout==0.30.14

# Build the recorded Yosys revision with Tcl support.
RUN git clone --no-checkout https://github.com/YosysHQ/yosys /opt/yosys-src \
    && cd /opt/yosys-src \
    && git checkout "${YOSYS_REF}" \
    && git submodule update --init --recursive \
    && cmake --preset release -DCMAKE_INSTALL_PREFIX=/opt/yosys \
    && cmake --build build-rel --parallel 4 \
    && cmake --install build-rel \
    && rm -rf /opt/yosys-src

# Pinned OpenROAD/OpenSTA prebuilt package.
RUN curl -fsSL --retry 3 -o /tmp/openroad.deb "${OPENROAD_URL}" \
    && echo "${OPENROAD_SHA256}  /tmp/openroad.deb" | sha256sum -c - \
    && apt-get update \
    && apt-get install -y /tmp/openroad.deb \
    && rm -f /tmp/openroad.deb \
    && rm -rf /var/lib/apt/lists/*

# ORFS flow scripts at the commit the repository documents.
RUN git clone https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts.git /opt/ORFS \
    && cd /opt/ORFS \
    && git checkout "${ORFS_REF}" \
    && git submodule update --init --recursive

ARG FLOW_UID=1000
RUN test "$FLOW_UID" -gt 0 \
    && useradd --non-unique --uid "$FLOW_UID" --create-home --shell /bin/bash flow \
    && chown -R flow:flow /opt/ORFS \
    && mkdir -p /work \
    && chown flow:flow /work

ENV PATH="/opt/flow-python/bin:/opt/yosys/bin:${PATH}" \
    ORFS_ROOT=/opt/ORFS \
    OPENROAD_EXE=/usr/bin/openroad \
    YOSYS_EXE=/opt/yosys/bin/yosys

USER flow
WORKDIR /work
CMD ["bash"]
