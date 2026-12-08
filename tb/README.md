# RTL testbench

[`vercore_tb.v`](vercore_tb.v) drives the clock and reset, loads a byte image
into RAM, compares RTL register writes with a Spike trace, and detects
test completion from the word at `0x10`. It also accepts CoreMark timing
markers and can write a VCD waveform.

See [the Icarus compile and `vvp` commands](../rtl/README.md#compile-the-verilog-and-run-it)
for how to build `vercore_tb.v` together with the RTL and replay a
committed program image without rebuilding the software.

## Run and verify

From the repository root in WSL, run `bash tools/run_test.sh hello`.
Expect `[TB] RESULT: PASS`, `[TB] cycles=29 insns=24 writes=16 CPI=1.2083`,
and `[TB] mismatches=0`. Also check that the output says
`[TB] opened trace file:`; a pass flag from the program alone does not
establish that the trace comparison ran. A mismatch line prints the
RTL and Spike values for the PC, register, and data.
Use [`results/waveforms/`](../results/waveforms/README.md)
to replay a simulation with `+vcd=`. The trace checks write order and
values; Spike does not model VerCore's clock cycles.
