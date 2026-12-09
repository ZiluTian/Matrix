# Plug another RTL design into the flow

A **design profile** tells the shared scripts which RTL to compile, which
testbench to run, and how to constrain the hardware.
[`default.profile`](default.profile) contains `vercore`.
[`run_synth.sh`](../tools/run_synth.sh) reads it only when `--design`
is omitted. [`run_sim.sh`](../tools/run_sim.sh) always takes a design
name as its first argument. The [counter](counter/README.md) is a worked example
that uses the same tools without any RISC-V software or CPU interfaces.

From the repository root in WSL:

```bash
bash tools/run_sim.sh counter build/counter.vvp
bash tools/run_synth.sh --design counter synth  # gate-level netlist
bash tools/run_synth.sh --design counter        # synthesis through final GDS
```

## Add an accelerator, GPU block, or another core

Run `bash tools/new_design.sh my_accel` to scaffold `designs/my_accel/`
from the counter template, or copy `designs/counter/` yourself. Give the
design a unique profile name and ORFS design nickname. Put the design's
hardware in `rtl/`, its verification in `tb/`, and any software,
reports, or example-specific tools beside them. Use repository-relative
paths in the file lists. The [VerCore folder](vercore/README.md) shows
the same structure on a larger design.

Keep the profile entry files directly in `designs/<name>/`. The
simulation runner reads `rtl.f`, `sim.f`, and `sim.top` there. The
physical-design runner looks there for `config.mk`, which can point
to timing files in any folder; VerCore keeps its settings in `pnr/config/`.
The file lists point to the RTL and testbench sources in their own folders.
Every design README should explain its own profile files.

Include both a logical diagram and a physical floorplan in the design's
figure guide. For the physical view, run through `place` and
[render the placed OpenROAD database](../tools/README.md#render-a-physical-floorplan).
A completed routing run can also supply its archived placement image.

Documentation folders such as
`spec/`, `example/`, `images/`, `results/`, and `pnr/` describe each design
and its artifacts. Add `sw/` when the design runs software workloads and
a design-local `tools/` when it needs scripts beyond the
[shared tools](../tools/README.md).

| File | What to supply |
| --- | --- |
| `rtl.f` | Synthesizable source files in compilation order, one repository-relative path per line. Use a plain list without flags or comments so Icarus and ORFS can consume the same files. Include packages before the modules that use them. |
| `config.mk` | Native ORFS configuration. Set `DESIGN_NAME` to the top RTL module, `DESIGN_NICKNAME` to the output-directory name, `PLATFORM` to the technology, and `SDC_FILE` to your constraints. The counter shows how to load `rtl.f` into `VERILOG_FILES`. Set floorplan, include directories, synthesis defines, and any macro views here. Use `RTL_DEPENDENCIES` for extra inputs such as headers in nested directories. |
| `constraint.sdc` | Timing constraints read from the path in `SDC_FILE`. Describe the clock ports and periods, I/O timing assumptions, and any justified timing exceptions. The counter's 1,000 ps ASAP7 period is only an example. |
| `sim.f` | Testbench and simulation-only models. Icarus options such as `+incdir+path` and `+define+NAME` can go here. |
| `sim.top` | The testbench's top module name. It can differ from `DESIGN_NAME`. |

Then run:

```bash
bash tools/run_sim.sh my_accel build/my_accel.vvp
bash tools/run_synth.sh --design my_accel synth
bash tools/run_synth.sh --design my_accel
```

If you only want physical design, supply the ORFS config and its inputs;
you do not need `sim.f` or `sim.top`. To compile the testbench without
running it, add `--compile-only` after the `.vvp` path. Otherwise, arguments
after the output path go to `vvp`, so the testbench can accept `+...`
options. A self-checking testbench should exit nonzero on a mismatch.
If your RTL requires SystemVerilog features outside Icarus's support,
use your simulator of choice with these sources; the ORFS profile is
independent of the simulation tool.

## What stays shared and what changes

- **Shared:** Icarus compilation and launch, ORFS synthesis → floorplan
  → placement → clock tree → routing → finish, and the standard
  [OpenROAD reports](vercore/pnr/REPORTS.md). `run_synth.sh` passes the profile's
  Make config to ORFS directly; it does not copy RTL or replace `settings.mk`.
- **Design-specific:** stimulus, reference results, clocks/interfaces,
  timing goals, and floorplan. VerCore's Spike trace, bare-metal RAM
  protocol, and CoreMark are tests for the CPU, so they remain under its
  existing [test commands](vercore/tools/README.md#build-software-and-simulate-the-rtl).
  An accelerator could use input vectors and a Python/C reference model.
- **Technology-specific:** supported RTL constructs, SRAM/macro models,
  extraction, and DRC/LVS decks. For a macro, supply the simulation model
  and the matching physical/timing views in ORFS. A large GPU will
  typically need different memory macros and floorplan settings.
  VerCore's architecture drawing and stage-colored placement map are
  specific to its five-stage pipeline.

ORFS defaults to `/root/ORFS-may`; set `ORFS_ROOT` to use a different
checkout. `OPENROAD_EXE`, `OPENSTA_EXE`, `YOSYS_EXE`, and `PYTHON_EXE`
can override the pinned tool defaults. Use paths without spaces for
inputs passed through ORFS Make/Yosys. Outputs normally land under
`$ORFS_ROOT/flow/{results,reports,logs}/<platform>/<nickname>/<variant>/`
where the default variant is `base`. The combined log is
`$ORFS_ROOT/<profile>_flow.log`. ORFS reuses up-to-date stages and
rebuilds when tracked inputs change. Use a fresh variant for experiments
with different command-line settings, such as `synth FLOW_VARIANT=trial`.
