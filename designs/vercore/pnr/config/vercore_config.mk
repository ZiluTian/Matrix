# vercore config.mk - ORFS design config for the VerCore reproduction
# (modeled on designs/asap7/gcd; see README "Phase 2")
#
# VerCore is the core ONLY: the instruction/data cache model lives outside
# the core in the testbench (rtl/cache_model.v is TB-side), so synthesizing
# `vercore` yields the paper's "ex-cache" area metric directly.
#
# Variables are kept minimal/version-agnostic so the config works with the
# ORFS checkout used here (/root/ORFS-may, 2026-05) and nearby versions.

export DESIGN_NAME            = vercore
export PLATFORM               = asap7

VERCORE_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../..)
REPO_ROOT := $(abspath $(VERCORE_DIR)/../..)
export VERILOG_FILES := $(addprefix $(REPO_ROOT)/,$(file <$(VERCORE_DIR)/rtl.f))
export VERILOG_INCLUDE_DIRS += $(VERCORE_DIR)/rtl
export SDC_FILE := $(VERCORE_DIR)/pnr/config/vercore.sdc

# Floorplan: small-to-medium core; 55% util, square, 2 um margin
export CORE_UTILIZATION       = 55
export CORE_ASPECT_RATIO      = 1
export CORE_MARGIN            = 2
export PLACE_DENSITY          = 0.60

# Keep the whole design flat: it is small enough that hierarchy would only
# add interface-buffer overhead without QR benefit.
export SYNTH_HIERARCHICAL     ?= 0
