# Counter testbench

[`counter_tb.v`](counter_tb.v) drives reset and enable, checks each count
through wraparound, and exits with `$fatal` on a mismatch. It is listed
only in `sim.f`, so ORFS does not synthesize it. From the repository root
run `bash tools/run_sim.sh counter build/counter.vvp`; it should print
`counter: PASS (reset, hold, increment, wrap)`.
