# vercore constraint.sdc - ORFS style (mirrors designs/asap7/gcd/constraint.sdc)
#
# Target clock: the paper's reported 1.48 GHz -> period = 676 ps
# (ASAP7 ORFS times in picoseconds; ORFS default corner = BC/fast).

current_design vercore

set clk_name core_clock
set clk_port_name clk
set clk_period 676
set clk_io_pct 0.2

set clk_port [get_ports $clk_port_name]

create_clock -name $clk_name -period $clk_period $clk_port
set clk_io_name vclk_$clk_name
create_clock -name $clk_io_name -period $clk_period
# pre-CTS ideal-clock latency model (same ~12% of period as gcd's 36.225/310)
set_clock_latency [expr 0.117 * $clk_period] [get_clocks $clk_name]
set_clock_latency [expr 0.117 * $clk_period] [get_clocks $clk_io_name]

set non_clock_inputs [all_inputs -no_clocks]

set_input_delay [expr $clk_period * $clk_io_pct] -clock $clk_io_name $non_clock_inputs
set_output_delay [expr $clk_period * $clk_io_pct] -clock $clk_io_name [all_outputs]
