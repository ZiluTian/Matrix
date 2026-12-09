RNG_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
RNG_ROOT := $(abspath $(RNG_DIR)/../..)

export DESIGN_NAME := xorshift32_rng
export DESIGN_NICKNAME := rng
export PLATFORM := asap7
export VERILOG_FILES := $(addprefix $(RNG_ROOT)/,$(file <$(RNG_DIR)/rtl.f))
export SDC_FILE := $(RNG_DIR)/constraint.sdc

# Leave room along the die edges for the two 32-bit buses.
export DIE_AREA := 0 0 40 40
export CORE_AREA := 2 2 38 38
export PLACE_DENSITY := 0.35
