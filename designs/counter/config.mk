COUNTER_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
COUNTER_ROOT := $(abspath $(COUNTER_DIR)/../..)

export DESIGN_NAME := demo_counter
export DESIGN_NICKNAME := counter
export PLATFORM := asap7
export VERILOG_FILES := $(addprefix $(COUNTER_ROOT)/,$(file <$(COUNTER_DIR)/rtl.f))
export SDC_FILE := $(COUNTER_DIR)/constraint.sdc

# Use a small but explicit floorplan with room for the ASAP7 power straps.
export DIE_AREA := 0 0 20 20
export CORE_AREA := 2 2 18 18
export PLACE_DENSITY := 0.30
