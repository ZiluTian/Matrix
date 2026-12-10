# Verification status by design

This table is the single place to answer "how far has each profile actually
been taken?" It records the CI simulation paths and archived physical evidence.

## How to read this table

Every column is a stage of the physical-design flow; every cell is the
check that decides whether that stage's output may be trusted. The words
below are used in the table and the bullets that follow, so they are
defined here first. The Matrix Book explains the [general
flow](../MATRIX_BOOK.md#from-rtl-to-layout) and the [checks used in
Matrix](../MATRIX_BOOK.md#stage-gates-in-matrix).

**The flow — what the stage columns mean**

- **Simulation** (the first column) runs the design's testbench — code that
  drives the hardware and checks its outputs — under CI, the software that
  re-runs every check on each push. "yes" means the testbench passed;
  VerCore's "fixture smoke in CI" means a small precompiled program (a
  *fixture*) runs there as a quick *smoke test*. The physical-design stages
  below happen only after this gate.
- **Synthesis** turns the RTL (the "what it does on each clock edge"
  description) into a *netlist*: the library's actual logic cells and the
  wires between them.
- **Place** decides where every cell physically sits on the die.
- **CTS** (clock-tree synthesis) builds the buffer network that carries
  the clock to every register, so it arrives at (nearly) the same moment.
- **Route** connects the placed cells with real metal wires.
- **GDS** is the finished layout geometry — the file a foundry would turn
  into masks. **DEF** holds the placed-and-routed geometry; **SPEF** holds
  the *extracted parasitics* (wire resistance and capacitance).
  *Extraction* is the step that measures those wire numbers from the
  routed layout.

**The checks — what the evidence columns prove**

- **DRC** (design rule check) verifies the layout obeys the process's
  geometry rules (no overlaps, minimum spacing, …). "router 0" = the
  detailed router found zero violations; "flat KLayout markers" = a
  separate geometry check on the streamed GDS, run with KLayout, the
  layout viewer. One flagged marker = one rule flagging one location.
- **LVS** (layout versus schematic) verifies the drawn layout actually
  matches the circuit. It has not been run for any profile here.
- **Extracted STA** (static timing analysis) computes delays along timing
  paths from the library's timing models and the constraints, without
  running the design. "Extracted" = it uses the routed, parasitic-
  extracted layout, so it is the first *real* timing verdict.

**Timing words in the cells**

- **Setup / hold**: the two timing checks. Setup asks whether data arrives
  *early enough* before a register's clock edge; hold asks whether the old
  data *stays* long enough after it. "0 setup/hold" = zero violations.
- **Slack** is a path's timing margin — how much later it could be and
  still meet the clock. Negative = missed. **WNS** (worst negative slack)
  is the worst single path; **TNS** (total negative slack) sums all
  negative slacks.
- **Min period** is the shortest clock period the design meets; its
  reciprocal is the **MHz estimate** (Fmax). "@ 1,000 ps" = a 1,000 ps
  (1 GHz) clock target.
- **Slew** is how fast a signal rises or falls; a **slew violation** is a
  transition too slow (a signal-quality issue). **DRV** (design rule
  violation) is any flagged timing/electrical rule (max slew, max
  capacitance, max fanout — how many gates one signal drives, …).
  **Skew** is the difference in clock arrival time between two registers.

**Power and IR**

- **Vectorless power** is OpenROAD's `report_power` estimate that assumes
  a typical switching activity without replaying a real simulation trace
  ("vectorless" = no input vectors). It is an estimate, not a measurement.
- **Dynamic power** is spent charging and discharging capacitance as
  signals switch (activity-dependent); **static (leakage) power** is spent
  even when idle.
- **IR drop** is voltage lost as current ("I") flows through the power
  grid's resistance ("R"), sagging a supply rail below its nominal value.
  **Static IR** here = the worst steady-state (DC) rail drop, as a
  percentage of the 0.77 V nominal supply.

**Other words**

- **Utilization** = cell area ÷ available core area. **Sign-off** = the
  complete, foundry-qualified checks that certify a design for
  manufacture; nothing in this table is sign-off ready. **Antenna** and
  **EM** (electromigration) are fabrication charge-collection and wire-wear
  effects the router only partially checks.
- (VerCore only) **GCC** = the cross-compiler for RISC-V (an open CPU
  instruction set), **Spike** = the reference ISA (instruction set
  architecture) simulator, an **ELF image** = a compiled program, and the
  **MD5 K-table** = a known-answer test table for the multiply extension.

Legend: **yes** = archived result in the repository; **text archive** =
the run is archived as text reports, but its large binaries (GDS, DEF,
SPEF) are not committed here and are regenerated by the flow command;
**—** = no result recorded here.

| Design | Simulation | Synthesis | Place | CTS | Route | GDS | DRC | Extracted STA | LVS | Power / IR |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [Counter](counter/README.md) | yes | yes | yes | yes | yes | yes | router 0; 553 flat KLayout markers | 0 setup/hold @ 1,000 ps; 201.41 ps min period (4,965 MHz estimate) | not run | 0.027 mW estimate; IR not archived |
| [RNG](rng/README.md) | yes | yes | yes | yes | yes | yes | router 0; 2,870 flat KLayout markers | 0 setup/hold @ 2,000 ps; 387.70 ps min period (2,579.33 MHz estimate); 0 slew violations | not run | 0.125 mW estimate; 0.05–0.06% static IR |
| [VerCore](vercore/README.md) | fixture smoke in CI; full suite needs GCC + Spike | yes | yes | yes | yes | yes | router 0; 24,363 flat KLayout markers | **−180.20 ps WNS**, 152 setup violations @ 676 ps; 1,167.9 MHz estimate | not run | 16.2 mW estimate; 0.51–0.59% static IR |
| [Warp4](warp4/README.md) | yes | yes | yes | yes | yes | yes | router 0; no flat KLayout DRC | 0 setup/hold @ 2,000 ps; 554.1 MHz estimate; 90 slew violations | not run | 35.3 mW estimate; 1.3% worst static IR |
| [Warp2x4](warp2x4/README.md) | yes | yes | yes | yes | yes | text archive | router 0; no flat KLayout DRC | 0 setup/hold @ 2,000 ps; 543.54 MHz estimate; 0 slew violations | not run | 67.9 mW estimate; 1.4% worst static IR |
| [BankedWarp](bankedwarp/README.md) | yes | yes | yes | yes | yes | text archive | router 0; no flat KLayout DRC | 0 setup/hold @ 2,000 ps; 562.82 MHz estimate (v2); 262 slew DRV | not run | 51.7 mW estimate; 0.9% worst static IR |
| [TPU](tpu/README.md) | yes | yes | yes | yes | yes | yes | router 0; no flat KLayout DRC | 0 setup/hold @ 2,000 ps; 933.6 MHz estimate; 0 slew | not run | 1.6 mW estimate; 0.2% worst static IR |

## What the columns mean, and what they do not prove

- **DRC** reports two different checks. "router 0" is the OpenROAD
  detailed router's own DRC: the archived `5_route_drc.rpt` is empty
  because the router recorded zero violations. The flat KLayout marker
  counts are a separate geometry check on the streamed GDS, archived
  only for Counter and VerCore. Neither check proves or disproves
  timing; the Extracted STA column is the timing evidence.
- **LVS** has not been run for any profile. The layouts are DRC-checked to
  different degrees, but none is LVS-clean or sign-off ready.
- **Power / IR** is recorded for every profile, as an estimate. The Power
  figure is OpenROAD's `report_power` *vectorless* estimate: it assumes a
  typical switching activity and blends **dynamic power** (spent charging
  and discharging capacitance as signals switch) with **static leakage**,
  without replaying a real simulation trace. Treat it as an
  order-of-magnitude comparison between designs, not a measured
  consumption. The IR figure is *static IR*: the worst DC drop across the
  power grid's rails, as a percentage of the 0.77 V nominal supply — how
  far the supply sags under load. It is archived for every profile except
  Counter, whose run predates the power-grid archive. Neither number is
  sign-off grade; the definitions above say why.
- **Antenna**: VerCore's archive records zero router antenna violations.
  That result does not establish foundry antenna, EM, or IR sign-off.
- **Flow logs**: every profile except Counter has its full OpenROAD flow
  transcript archived beside the run (`<name>_flow.log`). The per-stage
  `Report metrics` blocks record the design area and utilization after
  floorplan, place, CTS, route, and finish, plus the CTS clock-tree sink
  count.
- **Warp2x4** and **BankedWarp** have full-flow runs archived:
  [warp2x4 initial](warp2x4/pnr/runs/initial/README.md) and
  [bankedwarp v1 → v2](bankedwarp/pnr/runs/README.md) (v1 missed the
  2,000 ps target on the host-readback output; v2 meets it after a
  function-preserving RTL fix). Their archives are text-only: the
  original runs produced GDS/DEF/SPEF layouts, but those binaries were
  not preserved, so the reports and flow transcripts are the evidence
  and `bash tools/run_synth.sh --design <name>` regenerates the
  binaries. This is not a tooling limit — `git-lfs` is installed here
  and carries the committed GDS files of the other five designs — it
  is a record-keeping gap in these two runs, stated as such.
- **BankedWarp v2** keeps 262 max-slew DRV violations (worst 396.01 ps
  against the 320 ps limit) as a documented signal-quality residual;
  timing itself is fully met. See the
  [v2 residual note](bankedwarp/pnr/runs/v2/README.md#residual-max-slew-honest-accounting).
- **VerCore** is the only profile whose software stack (GCC, Spike, ELF
  images) is required for a full regression. CI runs a small hand-encoded
  program and checks the MD5 K-table; the full regression is
  `bash designs/vercore/tools/run_all_tests.sh`.

## Reproduce a row

Every command below works for any design. `counter` is only the default
example (the smallest profile, and the Makefile's `DESIGN` default), not a
special case. Swap `<name>` for `counter`, `rng`, `warp4`, `warp2x4`,
`bankedwarp`, or `tpu` to reproduce that design's row. The `sim-all`, `compile-all`, and
`check` targets already loop over every profile, so they take no design name.

| Goal | Command |
| --- | --- |
| Simulate a standalone profile | `make sim DESIGN=<name>` |
| Simulate every standalone profile | `make sim-all` |
| Compile every profile, including VerCore | `make compile-all` |
| Run a full physical flow | `make synth DESIGN=<name>` |
| Stop after placement | `make synth DESIGN=<name> STAGE=place` |
| Rebuild a grouped floorplan figure | `make floorplan DESIGN=<name>` |
| Check links, profiles, and script syntax | `make check` |

The per-design `pnr/runs/<name>/README.md` remains the detailed evidence
log; this table only points at it.
