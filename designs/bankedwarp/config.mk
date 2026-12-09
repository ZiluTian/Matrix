BANKEDWARP_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
BANKEDWARP_ROOT := $(abspath $(BANKEDWARP_DIR)/../..)

export DESIGN_NAME := banked_warp_tile
export DESIGN_NICKNAME := bankedwarp
export PLATFORM := asap7
export VERILOG_FILES := $(addprefix $(BANKEDWARP_ROOT)/,$(file <$(BANKEDWARP_DIR)/rtl.f))
export VERILOG_INCLUDE_DIRS := $(BANKEDWARP_ROOT)/designs/warp4/rtl $(BANKEDWARP_ROOT)/designs/vercore/rtl
export SDC_FILE := $(BANKEDWARP_DIR)/constraint.sdc

export CORE_UTILIZATION := 45
export CORE_ASPECT_RATIO := 1
export CORE_MARGIN := 4
export PLACE_DENSITY := 0.55
