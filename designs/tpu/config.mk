TPU_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
TPU_ROOT := $(abspath $(TPU_DIR)/../..)

export DESIGN_NAME := tpu_tile
export DESIGN_NICKNAME := tpu
export PLATFORM := asap7
export VERILOG_FILES := $(addprefix $(TPU_ROOT)/,$(file <$(TPU_DIR)/rtl.f))
export SDC_FILE := $(TPU_DIR)/constraint.sdc

export CORE_UTILIZATION := 45
export CORE_ASPECT_RATIO := 1
export CORE_MARGIN := 4
export PLACE_DENSITY := 0.55
