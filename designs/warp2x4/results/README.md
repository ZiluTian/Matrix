# Warp2x4 simulation results

This folder archives the RTL regression output for the tile. Both logs
were produced by rerunning the documented commands from the repository
root in WSL (Icarus Verilog); neither is a physical-design artifact.

```bash
mkdir -p build
bash tools/run_sim.sh warp2x4 build/warp2x4.vvp            # plain regression
bash tools/benchmarks/run_profile.sh warp2x4               # same run + trace + profiler
```

## The PASS line

[`simulation.log.txt`](simulation.log.txt) is the plain regression. It
ends with the two lines the [testbench](../tb/README.md) promises:

```
warp 1 finished with warp 0 stalled at PC=00000014 (10 bypass grants)
warp2x4: PASS (divergence, join, independent issue, fault isolation)
```

The `branch case=` rows read the scratchpad back through the host port:
warp 0 stores `[10, 20, 20, 20]` at `0x20`–`0x2c` and warp 1 the same
values at `0x40`–`0x4c`; the `uniform` case stores `10` in all four
lanes and the `bne` case `[20, 10, 10, 10]`. The [worked
example](../example/README.md#4-reproduce-and-read-the-outputs) traces
where each word comes from.

What the PASS proves is functional behavior of the RTL: divergence,
join reconvergence, round-robin issue while one warp's fetch is
withheld, fault isolation, and the lane readbacks. It says nothing
about whether the placed layout meets its clock; that verdict is in
[`pnr/`](../pnr/README.md).

## Profiler numbers

[`profile.log.txt`](profile.log.txt) is the same regression with a
waveform trace, sampled on every rising clock edge by
[`sim_profile.py`](../../../tools/benchmarks/sim_profile.py). The
sampled count matches the `$finish` timestamp exactly (1,151,000 ps,
115 cycles). The numbers the [book](../../../MATRIX_BOOK.md) and the
[example](../example/README.md#disassemble-and-profile-the-trace) quote
for this design:

| Quantity | Value | Meaning |
| --- | --- | --- |
| Total cycles | 115 | Whole regression, both warps, all scenarios. |
| Warp 0 fetch-stall cycles | 17 | Cycles warp 0's `FETCH` state persisted while the testbench withheld the instruction at `0x14`. |
| Warp 0 split-state timeline | `NO_SPLIT=73`, `TAKEN_PATH=28`, `FALLTHROUGH_PATH=14` | The reconvergence protocol counted in cycles. |
| Grant arbitration | idle 62, warp 0 41, warp 1 12 | The round-robin issue bus over the run; warp 1's 12 grants are the "bypass" evidence while warp 0 waits. |
| Fault cycles | 2 | The mismatched-join test, which faults warp 0 only. |

## Independent checks

This design has no standalone Python result checker (unlike Warp4's
[`check_vectors.py`](../../warp4/tb/check_vectors.py)); the
testbench's own host readback and one-hot/round-robin assertions are
the functional gate. Two independent references exist outside the
testbench:

- The [GPGPU-Sim adapter](../../../tools/benchmarks/gpgpu_sim/README.md)
  translates the same ROM words to PTX and compares lane outputs in a
  GPU simulator. Its [recorded comparison](../../../tools/benchmarks/gpgpu_sim/reference-results.txt)
  passes 24/24 lane outputs; the comparator takes the eight vector-add
  observations from Warp4's log and all sixteen branch observations —
  including both warps of the `beq` case — from Warp2x4's log.
- The profiler cross-checks the sampled cycle count against the
  `$finish` timestamp (`$finish // 10,000`); any drift between the two
  prints an explicit `MISMATCH` note in the report, so the cycle
  accounting cannot quietly disagree with the simulation it describes.

## Artifact locations

- `build/` holds the re-runnable outputs (`warp2x4.vvp`, the logs, and
  the traces); it is local scratch, not tracked.
- The archived waveform trace is
  [`images/warp2x4_simt.vcd`](../images/warp2x4_simt.vcd), a Git LFS
  object retrieved with `git lfs pull`; its annotated window is in the
  [figure guide](../images/README.md#simt-waveform-branch-split-join-and-a-waiting-warp).
- The physical-design evidence is under
  [`pnr/runs/initial/`](../pnr/runs/initial/README.md); the layout
  binaries of that run were not preserved and are regenerated with
  `bash tools/run_synth.sh --design warp2x4`.