# BankedWarp simulation results

[`simulation.log.txt`](simulation.log.txt) records a passing RTL run.
The batch observations distinguish a contiguous four-bank access from
a split-line access and a same-bank stride.

To regenerate the log from the repository root:

```bash
mkdir -p build
bash tools/run_sim.sh bankedwarp build/bankedwarp.vvp > build/bankedwarp.run.log
grep 'bankedwarp: PASS' build/bankedwarp.run.log
```

The expected batch counts and checks are in the
[testbench walkthrough](../tb/README.md).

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
   bit-identical for every host read, the testbench passed again, and
   the sequential cell count came out identical (9,263) — then the
   re-run was allowed to judge timing: 0 setup and 0 hold violations,
   worst slack +223.23 ps, Fmax 562.82 MHz against the 2,000 ps target.
4. **Price the fix and name the residual.** The fix cost +198 µm² of
   area and +12.3 mW of vectorless power (the duplicated host read mux),
   and the max-slew DRV count rose 178 → 262 even though the worst
   transition improved 506.66 → 396.01 ps. Both are recorded in the v2
   README rather than hidden, because a residual you can name is a
   residual you can close with a backend pass if signoff demands it.

