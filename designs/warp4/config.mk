WARP4_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
WARP4_ROOT := $(abspath $(WARP4_DIR)/../..)

export DESIGN_NAME := gpu_warp_tile
export DESIGN_NICKNAME := warp4
export PLATFORM := asap7
export VERILOG_FILES := $(addprefix $(WARP4_ROOT)/,$(file <$(WARP4_DIR)/rtl.f))
export VERILOG_INCLUDE_DIRS := $(WARP4_DIR)/rtl $(WARP4_ROOT)/designs/vercore/rtl
export SDC_FILE := $(WARP4_DIR)/constraint.sdc

export CORE_UTILIZATION := 45
export CORE_ASPECT_RATIO := 1
export CORE_MARGIN := 4
export PLACE_DENSITY := 0.55
