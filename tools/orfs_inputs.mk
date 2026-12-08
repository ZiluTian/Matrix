# Included after the pinned ORFS Makefile. ORFS already tracks the source
# files it reads; also invalidate synthesis when a list, config, or header
# changes (including when a source is removed from a list).
$(RESULTS_DIR)/1_1_yosys_canonicalize.rtlil: $(abspath $(MAKEFILE_LIST)) \
  $(wildcard $(dir $(DESIGN_CONFIG))rtl.f) $(RTL_DEPENDENCIES) $(VERILOG_INCLUDE_DIRS) \
  $(foreach dir,$(VERILOG_INCLUDE_DIRS),$(wildcard $(dir)/*.vh $(dir)/*.svh))
