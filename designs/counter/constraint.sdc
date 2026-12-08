create_clock -name core_clock -period 1000 [get_ports clk]
set_input_delay 100 -clock core_clock [get_ports {reset enable}]
set_output_delay 100 -clock core_clock [all_outputs]
