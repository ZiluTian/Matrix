# GTKWave headless export: add VerCore mul signals, zoom full, print PS.
# Run: xvfb-run gtkwave <vcd> --script export.tcl   (see tools/gtkwave_export.sh)
set sigs [list \
  vercore_tb.clk \
  vercore_tb.reset_n \
  vercore_tb.u_dut.global_stall \
  vercore_tb.u_dut.mul_stall \
  vercore_tb.u_dut.id_mul_en \
  vercore_tb.u_dut.mulen_idex \
  vercore_tb.u_dut.mul_start \
  vercore_tb.u_dut.u_mul.v1_q \
  vercore_tb.u_dut.u_mul.valid_q \
  vercore_tb.u_dut.mul_out_valid \
  vercore_tb.u_dut.mul_out_ready \
  vercore_tb.u_regfile.we3 \
  vercore_tb.u_dut.mul_a \
  vercore_tb.u_dut.mul_b \
  vercore_tb.u_dut.u_mul.result_q \
  vercore_tb.u_regfile.wd3 \
]
set n [ gtkwave::addSignalsFromList $sigs ]
puts "added: $n signals"
gtkwave::/Edit/Set_Trace_Max_Hier 0
gtkwave::/Time/Zoom/Zoom_Full
set out_ps $env(PS_OUT)
gtkwave::/File/Print_To_File PS {Letter (8.5" x 11")} Full $out_ps
gtkwave::/File/Quit