# BankedWarp simulation results

## Simulation results

[`simulation.log.txt`](simulation.log.txt) records a passing RTL run:
the contiguous, split-line, and strided observations, then

```text
bankedwarp: PASS (coalescing, split lines, broadcast, overlap, masking, faults)
```

and `$finish` at 1,891,000 ps. One provenance note: the archived log
quotes the testbench's `$finish` at line 238, while in the current
[`banked_warp_tb.v`](../tb/banked_warp_tb.v) that call is at line 260
— the log was recorded against an earlier testbench revision. The
finish time and every observation line match the current testbench, so
the archive still describes the same run shape.

The run was re-verified on 2026-12-10 against the current RTL with the
same result (identical observations, PASS line, and 1,891,000 ps
`$finish`). It was also re-verified against a scratch copy of the tile
with the **v1 host-readback path restored** (the muxed
`read_word[host_bank]` read in place of the direct `host_word[host_bank]`
decode): same PASS, same finish time. That is the functional evidence
behind the v1 → v2 restructure — the host-readback fix is
function-preserving, so the archived v1 timing numbers describe the
same behavior the testbench checks.

To regenerate the log from the repository root:

```bash
mkdir -p build
bash tools/run_sim.sh bankedwarp build/bankedwarp.vvp > build/bankedwarp.run.log
grep 'bankedwarp: PASS' build/bankedwarp.run.log
```

## Profiler cross-check

`bash tools/benchmarks/run_profile.sh bankedwarp` simulates the same
run with a memory waveform and profiles it
(`tools/benchmarks/sim_profile.py`). Rerun on 2026-12-10, it reports
the schedule the testbench asserts:

- Trace ends at **1,891,000 ps**, **189 clock cycles** sampled — the
  same `$finish` time as the simulation log.
- Grant counts: compute **34** (warp 0) / **12** (warp 1); load **9**
  (warp 0); store **11** (warp 0) + **4** (warp 1).
- Nonzero load bank masks: `0b0001` ×4, `0b0010` ×1, `0b0111` ×1,
  `0b1000` ×1, `0b1111` ×2. These sum to 4 + 1 + 1 + 1 + 2 = **9**,
  exactly the load-grant count, and decompose into the test programs'
  accesses: the 16-byte stride (four bank-0 batches), the single-word
  broadcast load, the split-line load's `0b1000` → `0b0111` replay,
  and the two fully coalesced contiguous loads.
- Nonzero store bank masks: `0b0010` ×1, `0b0111` ×2, `0b1000` ×3,
  `0b1111` ×7.
- Warp 0 spends **173** memory-stall cycles pending (per lane 164 /
  163 / 164 / 166); warp 1, **177** (174 / 177 / 177 / 177).
- A fault is asserted in **3** cycles — the faulting-store test.

The profile artifacts (`build/bankedwarp-profile.vcd` and its log) live
under `build/` and are not archived; the commands above regenerate
them. The archived artifact of this page is
[`simulation.log.txt`](simulation.log.txt). The batch counts and the
per-test expectations behind every number here are in the
[testbench walkthrough](../tb/README.md), and the worked split-line
load is in the [example](../example/README.md).

## What the physical-design reports say (key takeaways)

The two archived P&R runs
([`pnr/runs/v1/`](../pnr/runs/v1/README.md),
[`pnr/runs/v2/`](../pnr/runs/v2/README.md)) turn into four lessons worth
carrying to the next design:

1. **Split the verdict by path type before believing "the design is
   slow."** v1's headline was 17 setup violations, but the worst internal
   register-to-register path met timing with +166.87 ps and the async
   recovery group was met by +1,373 ps. Every violation sat on one output
   bus (`host_rdata_o`). That split is what localized the failure to a
   single structural path instead of the datapath.
2. **A structurally real path can be functionally false — fix the
   structure, not the constraint.** The violating leg (`instr_q →
   warp address logic → host output`) can never be active during a host
   read: `host_ready_o` requires both warps idle, and an idle warp
   asserts no issue or vector request. A `set_false_path` would have
   masked it; instead the RTL was changed so the host reads
   `words[host_row]` directly, which makes the path shallow and true.
3. **Re-verify function before re-running P&R.** The restructure is
   bit-identical for every host read, the testbench passed again (on
   both the current RTL and a rebuilt v1 host path), and the sequential
   cell count came out identical (9,263) — then the re-run was allowed
   to judge timing: 0 setup and 0 hold violations, worst slack
   +223.23 ps, Fmax 562.82 MHz against the 2,000 ps target.
4. **Price the fix and name the residual.** The fix cost +198 µm² of
   area and +12.3 mW of vectorless power (the duplicated host read mux),
   and the max-slew DRV count rose 178 → 262 even though the worst
   transition improved 506.66 → 396.01 ps. Both are recorded in the v2
   README rather than hidden, because a residual you can name is a
   residual you can close with a backend pass if signoff demands it.
