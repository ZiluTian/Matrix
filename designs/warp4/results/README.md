# Warp4 simulation results

[`simulation.log.txt`](simulation.log.txt) records the RTL regression:
the two vector-add launches, the mask and register-snapshot checks, and
the PASS line. Rerunning the documented commands reproduces every checked
line of the archive (see the provenance note below).

## What the log contains

Eight `vector mask=...` lines — one per lane per launch — then the PASS
line and the `$finish` timestamp:

| Mask | Lane 0 | Lane 1 | Lane 2 | Lane 3 |
| --- | --- | --- | --- | --- |
| `0xf` (all lanes active) | `0000000e` | `00000001` | `0000002a` | `80000000` |
| `0xb` (lane 2 masked) | `0000000e` | `00000001` | `deadbeef` | `80000000` |

The operands are on the log lines themselves: lane 2 runs `a=00000021`
(33) plus `b=00000009` (9) = `0x2a` (42) when the lane is active, and
leaves the host's `0xdeadbeef` sentinel when it is masked. Lane 3 is the
wraparound case: `0x7fffffff + 1 = 0x80000000`. Lane 1 wraps the other
way: `0xffffffff + 2 = 0x00000001`. `$finish called at 1930000 (1ps)` is
1,930 ns — 193 clock cycles at the testbench's 10 ns period.

## The independent cross-check

[`check_vectors.py`](../tb/check_vectors.py) parses the eight
`vector mask=...` lines with a regular expression and recomputes each
result in Python — 32-bit wrapping addition for active lanes, the
sentinel for masked ones — without touching the RTL. The testbench's own
assertions and this oracle are two independent readers of the same log;
both must agree:

```bash
python3 designs/warp4/tb/check_vectors.py designs/warp4/results/simulation.log.txt
# Python reference: 8/8 lane outputs match
```

## Reproduce it

From the repository root in WSL, with Icarus Verilog and Python 3
(the [worked example](../example/README.md#generate-and-read-the-results)
commands):

```bash
mkdir -p build
bash tools/run_sim.sh warp4 build/warp4.vvp > build/warp4.run.log
grep 'warp4: PASS' build/warp4.run.log
python3 designs/warp4/tb/check_vectors.py build/warp4.run.log
```

Expect `warp4: PASS (vector add, mask, shared scratchpad, faults)` and
`Python reference: 8/8 lane outputs match`.

One provenance note: a fresh run matches the archived log except for the
runner's banner lines (not archived) and the `$finish` source annotation —
the archive says `warp4_tb.v:175` while the current testbench prints
`:206`, because the testbench grew after the run was archived. Every
checked value is identical.

## Where else results live

- The [profiler output](../example/README.md#disassemble-and-profile-the-trace)
  regenerates with `bash tools/benchmarks/run_profile.sh warp4`; its
  artifacts land in `build/` and are not archived.
- The [SIMT waveform](../images/README.md#simt-in-a-simulation-waveform)
  is archived at [`../images/warp4_simt.vcd`](../images/warp4_simt.vcd).
- The [GPGPU-Sim adapter](../../../tools/benchmarks/gpgpu_sim/README.md)
  translates the same ROM words into PTX and compares the eight outputs
  against a functional GPU reference.
- Layout, timing, power, and the slew residual: the
  [physical-design guide](../pnr/README.md).