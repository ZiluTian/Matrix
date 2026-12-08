WARP2X4_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
WARP2X4_ROOT := $(abspath $(WARP2X4_DIR)/../..)

export DESIGN_NAME := dual_warp_tile
export DESIGN_NICKNAME := warp2x4
export PLATFORM := asap7
export VERILOG_FILES := $(addprefix $(WARP2X4_ROOT)/,$(file <$(WARP2X4_DIR)/rtl.f))
export VERILOG_INCLUDE_DIRS := $(WARP2X4_ROOT)/designs/warp4/rtl $(WARP2X4_ROOT)/designs/vercore/rtl
export SDC_FILE := $(WARP2X4_DIR)/constraint.sdc

export CORE_UTILIZATION := 45
export CORE_ASPECT_RATIO := 1
export CORE_MARGIN := 4
export PLACE_DENSITY := 0.55
