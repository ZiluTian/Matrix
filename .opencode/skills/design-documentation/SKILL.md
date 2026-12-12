---
name: Design Documentation
description: Write or audit RTL design READMEs, beginner guides, worked examples, figures, simulation and GPGPU-Sim results, and physical-design reports for undergraduate readers, across every design in the repository.
---

## Standard for this repository

Apply this standard to every design in the repository, not to any single
one. Use the depth of the book's Background section and the root quick
tour (`MATRIX_BOOK.md` and `BEGINNERS_GUIDE.md`, from the repository
root) as the reference for what "a complete explanation" means, scaled
to each design. Assume a
reader knows basic programming and binary/hex but is new to the
hardware. Give them one concrete example they can follow from input
through hardware to an observable result. Technical detail should be
proportional to the design; a small design still needs a complete example.

## Required worked-example folder

Every current design profile must have a tracked
`designs/<name>/example/README.md` linked directly from its design
README. On a new design, add it together with the RTL and testbench.
On a whole-repository review, enumerate the profiles from the
`designs/*/rtl.f` manifests and verify this exact path and link for
each one. A walkthrough embedded in the design README or a
`tb/README.md` does not satisfy the folder requirement.

The example must walk an actual runnable case: identify the stimulus
or program and where it lives; trace its numbers through registers,
instructions, addresses, waves, or reports as appropriate; and run a
command that lets the reader observe the result. Keep the source in
its existing location and link to it; do not duplicate a test program
just to put it in `example/`. If the guide is missing or only a stub,
write or complete it before marking the design reviewed.

## Write and check each design independently

1. Start at the design's README as a first-time reader. Define the first
   unfamiliar terms near the example. Give the reader a runnable worked
   example, and link to its `example/README.md` in the sentence that
   first invokes it.
2. For every concrete example value, show where it comes from. Link to the
   source C, testbench inputs, ROM word, or register assignment. Follow
   the data through the relevant RTL, edge, address, lane mask, or grant.
   Then show the expected visible value and where it can be observed.
   Distinguish decimal/hex, PC/memory address, register/memory contents,
   architectural state/control signal, and before/after a clock edge
   wherever those distinctions matter.
3. Show the working directory, prerequisites, exact commands, expected
   output, and artifact locations. Give the smallest useful command first.
   Explain what a `PASS` proves and what separate checks are needed.
4. Provide a reading guide for a relevant diagram or waveform. Introduce
   image labels that refer to the worked example, and link them to its
   inputs and results. Explain the signal order, time units, edges, or
   addresses needed to find a claimed event. Distinguish a logical
   floorplan from measured placement and synthetic teaching examples from
   actual observations.
5. Verify the content against evidence. Regenerate the documented example
   when the tools are available. Compare literal instruction words and
   addresses against the disassembly or ROM, results against simulator
   output, and waveform claims against the VCD. Check the report and the
   run revision before quoting timing, area, or DRC, and identify any
   claim you could only check against an archived result. Resolve links
   and anchors too; link validation alone is insufficient.
6. When asked to review all designs, do this pass for each current profile
   and its linked worked example, not just for the design named in the
   most recent correction. Report the specific gaps fixed and what was
   actually run.

## Trace every number to its source

Copy every figure from an archived artifact, or show it as arithmetic
whose inputs are archived; never invent a number or round one into a new
claim. Cross-check each headline figure against the repository's evidence
ledger, `designs/STATUS.md`, and against the design's own archived run.
If a claim has no archived source, delete it rather than keep an unsourced
number to fill a table.

Keep the different area figures apart and label each with its source. The
synthesized cell area, the final placed standard-cell area, and the flow
log's "Design area" are not the same number, and the flow log's figure
excludes fill cells while including tap cells. Do not let one stand in for
another. The same care applies to dimensions: a figure label or die size
can come from an earlier, unarchived run, so when the image disagrees with
the archived measurement, state both with their provenance instead of
asserting a single die.

Verify flop and cell tallies against the actual netlist, not bit
arithmetic. Constant-zero architectural registers, such as a lane's `x0`,
are optimized away during mapping, so a naive bits-per-register count
overstates the result. An archived log can also cite a testbench line
number from an older revision; record that provenance rather than claim
the line still matches.

Present the headline numbers near the top of the design README as a
"Results at a glance" table with Metric, Result, and Source columns, one
row per ledger figure, each row linking to the artifact it came from.

## Rerun conservatively and verify the whole repository

For physical-design evidence, quote the archived run; do not re-run a
synthesis or place-and-route flow just to produce documentation evidence.
Simulation, profiler, link-check, and book-build reruns are safe and
encouraged. When a physical number can only come from an archive, say so
and name the archived artifact.

Before publishing a change that touches several designs or the book, run
the repository's link checker and the book build test across the whole
tree, and re-verify every cross-design anchor you relied on. Rewriting one
design's headings can move an anchor another design links to, so checking
one design in isolation is not enough.

## Required logical and physical floorplan images

Every design must show two views **inline in its design README**:
a logical diagram of the RTL organization and an annotated physical
floorplan from that design's actual placement. An image link alone,
or an unannotated placement screenshot, does not satisfy this
requirement. The physical image must show cells in their real
coordinates, use colors to identify logic blocks where attribution
is possible, and show measured cell area in µm² for those groups.
Keep raw layout views as supplementary material and link to a local
figure guide for provenance and generation instructions.

For a missing physical view, run the shared ORFS runner through `place`
or `finish`, then render the resulting placed database. Use
`tools/visualization/placement_geometry.tcl` and `tools/visualization/plot_placement_blocks.py`.
`3_place.odb` is sufficient for a physical floorplan; label it
pre-route. Identify the design, technology, stage, and generation
command. Keep anonymous flattened logic in a separate group and
explain any exclusions. Die dimensions describe an outline, and the
sum of cell areas describes the cells inside it; neither tells you
that a logical block occupies a contiguous region.

In a cross-design review, verify both inline images for every
tracked profile, confirm that each physical plot has nonempty named
groups and real area numbers, and check that the images render.

## Diagnose and fix timing violations

Every design that has a physical-design run must have its timing
violations diagnosed and fixed before it can be marked reviewed. Do not
leave a negative-slack result undocumented or unaddressed: root-cause it,
drive the fix, and re-verify. Work each design on its own — one design's
fix does not transfer to another.

1. **Read the verdict before the path.** From the run's finish report
   (`6_finish.rpt`) pull `wns max`, `tns max`, `setup violation count`,
   `hold violation count`, and `report_clock_min_period` (the implied
   `period_min` / `fmax`). Classify before fixing: setup vs hold, and
   localized (one bad path — few endpoints, TNS only a few times WNS) vs
   widespread (many endpoints). The classification picks the fix, so
   write it down.
2. **Keep timing separate from DRC.** KLayout marker counts and router
   `DRT` counts are geometry and manufacturability flags, not timing.
   Never report a DRC or marker count as a timing violation, and never
   read a clean DRC as proof that timing is met. Keep the same discipline
   for electrical checks: slew, IR drop, and capacitance are measured per
   net and pin, not per timing endpoint, so a design can meet setup and
   hold and still carry max-slew violations. Report those as an electrical
   residual with the violator composition, what the flow already tried,
   and the fix levers, rather than folding them into the timing verdict or
   omitting them.
3. **Follow the worst path.** In the finish report's `max` path group for
   the core clock, find `slack (VIOLATED)`. Read data arrival against
   data required; slack is required minus arrival. Do not compare arrival
   directly to the clock period — arrival includes launch-clock travel.
   Name the launch and capture registers, the RTL module the path runs
   through, and the gates/wires that dominate its delay.
4. **Check constraints before blaming hardware.** Confirm the SDC clock
   period and I/O budgets match the design's intent, and look for
   missing, false, or multicycle constraints and unconstrained endpoints.
   A "violation" is sometimes a constraint bug rather than a slow path.
5. **Fix in cost order, re-reading STA after each change.**
   - Back end first (cheap): cell sizing/buffering, useful skew,
     placement density, pin assignment, promoting the critical net to a
     higher metal layer.
   - Constraints next, if step 4 found a bug: correct the SDC.
   - RTL/microarchitecture last (expensive): pipeline the critical path
     (insert a register stage), restructure or retime the logic, or relax
     the operation.
6. **Never trade function for timing.** An RTL change can close slack but
   break behavior, so it must pass the design's own functional gate chain
   (testbench `PASS` / directed suite / independent oracle, per the
   stage-gate table in `MATRIX_BOOK.md`'s "Stage gates in Matrix" section,
   from the repository root) before P&R is re-run.
   After any RTL edit: re-verify function, then re-run P&R, then re-read
   STA. A fix that misses timing but breaks verification is not a fix.
7. **Record the outcome in the design's own docs.** Update that design's
   timing/results material with the violation, root cause, the fix applied
   (or the concrete next lever if closure needs another iteration), and
   the before/after WNS and Fmax. Keep it live, not a one-off note. A
   residual violation is only acceptable when documented with root cause,
   a measured number, and a concrete fix lever — the default is to fix it.

## Audit what belongs in the design folders

For a whole-design review, inventory the actual tracked files (for
example, `git ls-files -- designs/`) as well as the README links.
Read loose documents at each design root and document-like files
elsewhere. A file can be obsolete even when every link to it works.
Treat session handoffs, temporary status notes, stale roadmaps, and
duplicate guides as candidates for removal, regardless of their names
or whether they appear in a file map.

Before removing or moving a file, check for local edits and inbound
references. Compare its useful content against the current source,
guide, or archived report. If a fact or procedure is still useful and
missing, put it alongside the source or result it explains. Keep
historical notes only where they help interpret a retained artifact;
use Git history for session history. Update links and file maps, then
verify that the obsolete file and its references are gone.

## Explain files beside the folders

List the tracked files immediately inside each design directory
(`git ls-files ':(glob)designs/*/*'` from the repository root).
Compare that inventory against each design README. Except for the
README itself, every retained loose file must have a local link and an
explanation of what it contains, why the design needs it, who or what
reads it, and through which command or workflow. Give the actual values
for that design, such as the simulation and synthesis top module names
or the timing target. A link to a generic guide or a grouped list of
filenames does not replace this explanation.

For tool-discovered files, inspect the caller before reorganizing.
Explain why the file is at the design root and how the tool locates it.
Distinguish the simulation source list and testbench top from the
synthesis top and timing constraints; run the commands or inspect the
call chain to verify the description. Treat a missing explanation as a
review finding, even if the file is valid and intentionally retained.
