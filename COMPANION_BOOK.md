# Companion Book — environment, tools, and the shared flow

This book is the shared technical companion to the repository: how the
working environment is set up, which tools drive each stage, how every
design plugs into the same simulation and physical-design flow, and how
each stage decides its output may be trusted. The CPU reproduction's
narrative — the paper, its requirements, the bugs, and the final
verdict — lives in the [VerCore reproduction guide](designs/vercore/VERCORE_REPRODUCTION.md);
the beginner's tour of the whole repository is
[BEGINNERS_GUIDE.md](BEGINNERS_GUIDE.md).

Every claim in this book is backed by a file in the repo, a log, or a
command you can rerun.

---

## Contents

1. [Setting the Stage: Environment and Tools](#2-setting-the-stage-environment-and-tools)
2. [The Shape of the Whole Flow](#3-the-shape-of-the-whole-flow)
3. [Every Design Is a Profile](#4-every-design-is-a-profile)
4. [Stage Runtimes and Correctness Gates](#5-stage-runtimes-and-correctness-gates)
- [Appendix A: Reproduction Commands](#appendix-a-reproduction-commands)
- [Appendix B: Tool Versions](#appendix-b-tool-versions)

*(The numbered headings keep their original names and anchors so links
from the design guides keep working.)*

---

## 2. Setting the Stage: Environment and Tools

### 2.1 Why WSL

The work happens on a Windows machine, but every EDA tool involved is
Linux-native. The original setup runs everything inside WSL Ubuntu 24.04
as root:

```
wsl -d Ubuntu-24.04 -u root -- bash <script>
```

The [Dockerfile](Dockerfile) and [devcontainer](.devcontainer/devcontainer.json)
are set up for an unprivileged `flow` user with the repository mounted
at `/work`. The image checks the downloaded OpenROAD package digest and
builds recorded ORFS and Yosys revisions. `tools/run_synth.sh` discovers ORFS and Yosys from
`ORFS_ROOT`, `PATH`, `~/ORFS*`, and `/opt/ORFS` instead of assuming
`/root`. Run `bash tools/install/bootstrap.sh --check` to see which tools a host
is missing and the shortest fix.

Two hard-won environment lessons:

- **PowerShell mangles complex shell logic.** `$(...)`, nested quotes, and
  `$_` get eaten or reinterpreted on the way through. The rule adopted:
  any non-trivial logic lives in a shell script under `tools/` and is invoked through
  WSL; one-liners are kept trivial. Several debugging sessions were lost to
  this before the rule was adopted.
- **WSL `/tmp` is not durable across separate `wsl` invocations** in this
  setup; anything that must survive between steps goes into the repo tree
  or a named path like `/root/...`.

### 2.1a Installing on a plain Linux host (no sudo, no Docker)

The WSL root setup and the Dockerfile both assume you can install system
packages. On a shared Linux server where you have neither root nor Docker,
[`tools/install/install_linux.sh`](tools/install/install_linux.sh) reproduces the same
pinned toolchain entirely in user space:

```bash
bash tools/install/install_linux.sh                  # install under ~/.local/share/rtl-toolchain
source ~/.local/share/rtl-toolchain/env.sh   # set ORFS_ROOT and the tool paths
bash tools/install/bootstrap.sh --check              # confirm every tool resolves
bash tools/run_synth.sh --design counter     # RTL through GDS
```

It needs no root because it never installs system packages. Instead it:

- fetches [micromamba](https://mamba.readthedocs.io/), a single static
  binary, and uses it to pull a prebuilt **Yosys 0.71+** and the OpenROAD
  **runtime libraries** (Qt5, yaml-cpp, tclreadline, readline) from
  conda-forge into a prefix;
- downloads the pinned **OpenROAD deb** from VaultLink with a resume-aware
  loop (the backend is slow) and extracts it with `dpkg-deb -x` — no root —
  because the deb already bundles its OR-Tools and absl libraries;
- clones **ORFS** and checks out the pinned commit;
- writes an `env.sh` that exports `ORFS_ROOT`, `OPENROAD_EXE`,
  `OPENSTA_EXE`, `YOSYS_EXE`, and the `LD_LIBRARY_PATH`/`LD_PRELOAD` the
  extracted OpenROAD needs (it links tclreadline but not readline, so the
  conda readline must be preloaded for its `rl_*` symbols to resolve).

`--sim` installs only the simulation check, and `--check` reports status
without installing. The result is the same flow
[`run_synth.sh`](tools/run_synth.sh) drives on WSL, on a host that started
with nothing but `git`, `curl`, and `dpkg-deb`.

### 2.2 The toolchain

**Frontend / verification:**

| Tool | Version | Role |
| --- | --- | --- |
| `riscv64-unknown-elf-gcc` | 13.2 | Bare-metal cross-compiler for VerCore's tests and CoreMark |
| Spike | 1.1.1-dev | RISC-V ISA simulator; golden reference for trace comparison (`--log-commits`) |
| Icarus Verilog | 12.0 | RTL simulation for every design: testbench + design, cycle/insn/CPI measurement |
| Python 3 | 3.12 | Score math, trace post-processing, MD5 host harness |
| CUDA + GPGPU-Sim 4.2.0 | 12.4.131 / pinned commit | Optional independent GPU check of the warp designs' kernels in PTX ([tutorial](tools/benchmarks/gpgpu_sim/TUTORIAL.md)) |

**Backend / physical design:**

| Tool | Version | Role |
| --- | --- | --- |
| Yosys | 0.71+ (built from master, CMake) | Logic synthesis RTL → ASAP7 gate netlist |
| OpenROAD + OpenSTA | 26Q2-1164-g08f67ee5ec (prebuilt deb) | Place & route, static timing, area |
| ORFS (OpenROAD Flow Scripts) | commit `b23706a6` (2026-05-19) | The RTL→GDS orchestration flow |
| ASAP7 PDK | bundled with ORFS platform | 7 nm predictive standard-cell libraries (RVT) |
| KLayout (Python module) | 0.30 | GDS handling / DRC support in the finish stage |

Tool acquisition notes:

- The OpenROAD/OpenSTA prebuilt deb comes from VaultLink
  (`https://vaultlink.precisioninno.com/api/releases/latest` → versioned
  `.deb` download). At the time of this work the latest release was 26Q2,
  built 2026-05-14.
- Yosys had to be **built from master**: the ORFS synthesis scripts use
  `read_verilog -defer -sv` and (on master) `read_liberty -unit_delay`,
  neither of which exists in the distro's 0.33. The build is a CMake
  build ([`tools/install/build_yosys.sh`](tools/install/build_yosys.sh)) with two traps
  documented there: the vendored ABC submodule must be initialized, and
  `pkg-config` must be installed *before* configuring or CMake silently
  drops Tcl support (losing the `-c/--tcl-scriptfile` option the ORFS
  scripts depend on).
- ORFS itself is a shallow clone at `/root/ORFS` (master) plus a worktree
  at `/root/ORFS-may` pinned to the May-2026 commit. The
  [reproduction guide's §7.3](designs/vercore/VERCORE_REPRODUCTION.md#73-the-toolchain-journey-the-honest-part)
  explains why the May commit — not master — is the one that runs the
  flow.

## 3. The Shape of the Whole Flow

Every design follows the same pipeline; only the hardware inside it
changes. VerCore is the running example because it exercises every stage:

```
design decision (spec → proposal)
        │
        ▼
rtl/*.v   synthesizable hardware, listed in rtl.f
        │
        ▼   simulation loop (tools/run_sim.sh)
tb/       self-checking testbench → explicit PASS line
        │   independent oracles where available (Spike for VerCore,
        │   Python checkers, GPGPU-Sim in PTX for the warp designs)
        ▼   physical design (tools/run_synth.sh)
ORFS: synth → floorplan → place → cts → route → finish
        │   constraints from constraint.sdc; ASAP7 platform
        ▼
reports + GDS in the ORFS workspace, archived per design
```

The two runner commands and what they require:

```bash
bash tools/run_sim.sh <design> <out.vvp>     # needs only Icarus Verilog
bash tools/run_synth.sh --design <design>    # needs the pinned ORFS toolchain
```

`run_synth.sh` passes the profile's Make configuration directly to ORFS
and captures the full log; it does not copy RTL or replace the ORFS
user's `settings.mk`. `--design` selects the folder under `designs/`,
defaulting to the design named in
[`designs/default.profile`](designs/default.profile).

## 4. Every Design Is a Profile

The [designs README](designs/README.md) defines the profile contract;
the short version:

| File | Read by | Purpose |
| --- | --- | --- |
| `rtl.f` | Icarus and ORFS | Hardware sources in compilation order |
| `sim.f`, `sim.top` | Icarus | Extra testbench sources and the top testbench module |
| `config.mk` | ORFS | Top module, technology, floorplan, and the SDC file |
| `constraint.sdc` | ORFS | Clock period and I/O timing budgets |

`bash tools/new_design.sh NAME` scaffolds a new profile from the counter
template — placeholder RTL, a self-checking testbench, and the profile
files — and proves the placeholder with the simulation runner before you
replace anything.

Each design also keeps a tracked `example/README.md`, a runnable worked
example from stimulus to observable result, linked from its design
README. This is the repository's documentation standard: the beginner's
guide and every design guide are written against it.

## 5. Stage Runtimes and Correctness Gates

Every stage of the pipeline has (a) a measured wall-clock runtime on this
reproduction's host (WSL, 14 cores) and (b) an explicit correctness gate —
the check that decides whether the stage's output may be trusted and the
next stage started. The gate descriptions below are shared by every
design; VerCore's measured runtimes per stage are recorded in
[its reproduction guide's Appendix D](designs/vercore/VERCORE_REPRODUCTION.md#appendix-d-stage-runtimes-and-correctness-gates)
and are parseable from any flow log with
[`tools/benchmarks/flow_stage_times.py`](tools/benchmarks/flow_stage_times.py).

### 5.1 Front end: RTL → verified behavior

| Stage | What it needs | Correctness gate (how to verify) |
| --- | --- | --- |
| RTL compile | Icarus, inside `run_sim.sh` | Zero errors/warnings. Necessary but not sufficient — elaboration catches syntax mistakes only. |
| Self-checking testbench | Icarus | The explicit `PASS` line, and what it proves: every assertion the testbench makes (output words, register snapshots, ordering, fault cases). A single wrong value fails the run. |
| Independent oracle | Design-specific | VerCore compares every committed register write against Spike. The warp designs cross-check lane outputs against an independent Python checker and, optionally, a live GPGPU-Sim run in PTX ([tutorial](tools/benchmarks/gpgpu_sim/TUTORIAL.md)). |

Rule adopted: **no RTL change is accepted until the design's own
testbench passes.** VerCore additionally requires its full directed suite
to be 5/5 PASS with zero mismatches before any physical-design run.

### 5.2 Back end: netlist → GDS (ORFS stages)

The gates are read off each stage's own report or log — no separate
tooling needed:

| Stage | What it produces | Correctness gate |
| --- | --- | --- |
| synth (Yosys) | Gate-level netlist `1_2_yosys.v` + `synth_stat.txt` | Cell/area report is sane vs RTL complexity; **no latches inferred** (grep the yosys log for `$dlatch`/`$_DLATCH_` — every state element must be a DFF); the SDC clock period is extracted. ORFS does not run formal equivalence checking here — the downstream STA plus the fact that the *same RTL* passed simulation is the practical assurance. |
| floorplan | Die/core region, PDN grid, tap/endcap cells | Utilization equals the configured target; core area reported; **PDN connectivity check passes** (`PSM-0040 All shapes on net VDD are connected`); tap cell count > 0 (latch-up protection). |
| place | Legalized placement, timing-driven | Detail-place DRC clean (no overlaps); half-perimeter wire length (HPWL) reported; place-stage slack is a sanity signal only — it is optimistic pre-CTS and pre-route. |
| cts | Clock tree | **Clock skew report** (setup skew ≪ clock period); insertion delays balanced; the CTS-stage STA gives the first Fmax estimate. |
| route | Routed metal (the long pole: roughly three quarters of flow time) | **DRC violations = 0** (`DRT-0199 Number of violations = 0`); **antenna = 0**; post-route STA is the first *real* timing verdict (wire + slew delays now included). |
| finish | Final STA, power/IR, GDS | Final STA vs SDC: WNS/TNS + `report_clock_min_period`; IR drop reported; cell-type area breakdown sums to the reported design area; **GDS merge integrity**: KLayout must report `All LEF cells have matching GDS/OAS cells` and `No orphan cells in the final layout` — an orphan-cell warning means the GDS is not a faithful mirror of the routed netlist. |

### 5.3 The gate chain, end to end

```
RTL edit ──► iverilog clean ──► testbench PASS (+ independent oracle)
         ──► synth stat sane, no latches ──► floorplan PDN connected
         ──► place DRC clean ──► cts skew ok ──► route DRC/antenna 0
         ──► finish: STA vs SDC + GDS orphan-check ──► results recorded
```

Each arrow is a place where work can be thrown away cheaply: a bug
caught at the testbench stage costs minutes; the same bug caught
post-route costs a full flow run plus a redesign cycle.

### 5.4 What is not checked

The gate chain above is still short of sign-off. Read the
[per-design status table](designs/STATUS.md) before quoting a result:

| Missing check | Consequence |
| --- | --- |
| LVS (layout vs schematic) | A layout can be DRC-clean and still connect the wrong nets. No profile in this repository has an archived LVS-clean result. |
| Foundry DRC sign-off | OpenROAD's router DRC and a flat KLayout deck are not the same as a qualified foundry deck. Counter and VerCore archive nonzero marker counts. |
| Activity-based power | VerCore has an estimate and static IR drop, not simulation-driven dynamic power. Other profiles have no power archive. |
| Antenna and EM/IR sign-off | Router antenna checks are a floor, not a full electrical sign-off. |
| Gate-level timing simulation | RTL simulation and extracted STA are separate; there is no SDF-annotated gate-level regression in the repository. |

The Counter [equivalence lab](designs/counter/example/gate-level.md) closes
one narrower gap: it proves synthesis preserved the logic. That is not a
substitute for LVS or timing sign-off.

---

## Appendix A: Reproduction Commands

Commands run from the repository root through WSL:

```bash
# simulate any design (example: the counter)
make sim DESIGN=counter
# equivalent without make:
bash tools/run_sim.sh counter build/counter.vvp

# physical design: full ORFS flow (synth..finish), or a single stage
make synth DESIGN=counter            # or: make synth DESIGN=counter STAGE=place
bash tools/run_synth.sh --design counter
bash tools/run_synth.sh --design counter synth
# set ORFS_ROOT if the checkout is not ~/ORFS-may or /opt/ORFS
# full flow log: $ORFS_ROOT/<design>_flow.log
# results:       $ORFS_ROOT/flow/results/asap7/<nickname>/base/

# grouped placement figure plus a CSV of the measured areas
make floorplan DESIGN=counter

# per-metal-layer images from a routed DEF
wsl -d Ubuntu-24.04 -u root -- python3 tools/visualization/def_layer_images.py \
    /root/ORFS-may/flow/results/asap7/counter/base/6_final.def \
    build/counter-layers

# VerCore's C tests and benchmarks (needs the RISC-V toolchain and LFS)
wsl -d Ubuntu-24.04 -u root -- bash designs/vercore/tools/run_all_tests.sh
wsl -d Ubuntu-24.04 -u root -- bash designs/vercore/tools/run_coremark_test.sh 10 6000000

# GPGPU-Sim comparison of the warp designs (needs CUDA + the simulator)
wsl -d Ubuntu-24.04 -u root -- bash tools/benchmarks/gpgpu_sim/run.sh "$GPGPUSIM_ROOT/configs/tested-cfgs/SM7_QV100" compute_70
```

## Appendix B: Tool Versions

| Tool | Version / identifier |
| --- | --- |
| Host | Windows + WSL Ubuntu 24.04 (root) |
| GCC (cross) | riscv64-unknown-elf-gcc 13.2 |
| Spike | 1.1.1-dev |
| Icarus Verilog | 12.0 |
| Python | 3.12 |
| Yosys | 0.71+ (git bc7e35f27, CMake release build, /root/yosys/build-rel/yosys) |
| OpenROAD / OpenSTA | 26Q2-1164-g08f67ee5ec (prebuilt deb, /usr/bin) |
| ORFS | master clone /root/ORFS (5d5989f, 2026-12-07); **used**: worktree /root/ORFS-may (b23706a6, 2026-05-19) |
| ASAP7 | ORFS-bundled platform (asap7sc7p5t_* libs, RVT) |
| KLayout | 0.30.14 (python module) |
| GPGPU-Sim | 4.2.0 (c3eeb6d19016960ab66789efdd8a3200cc30222a), CUDA 12.4.131, `SM7_QV100` config |

---

*End of the shared companion book. The reproduction's own story and
verdict live in the
[VerCore reproduction guide](designs/vercore/VERCORE_REPRODUCTION.md).*
