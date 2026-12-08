# HANDOVER — `design_conductor_reprod` (resuming a disconnected session)

Read this whole file before doing anything. It is the complete state of the workspace as of **2026-12-08 ~15:25 (+0800)**. The repo reproduces arXiv 2603.08716v1 ("Design Conductor") as VerCore: RV32I+ZMMUL 5-stage RISC-V CPU, cycle-exact vs Spike, CoreMark, OpenROAD+ASAP7 PPA.

---

## 1. The ONE open item: KLayout DRC run

A background job is running (do NOT kill it):

```
wsl -d Ubuntu-24.04 -u root -- bash -c "cd /mnt/c/Users/ruby.tian/Gitlab/design_conductor_reprod && bash tools/run_synth.sh drc"
```

- Started 14:41; 14:41–15:01 was make rebuilding the (then-uncached) finish tail; the KLayout DRC recipe started **15:01** (klayout PID was 2586, ~105% CPU, ~11.5 GB RAM). At ~20% of the rule list (deck line ~186/561, GATE/ACTIVE rules). Estimated total ~1.5–2.5 h → completion ~16:30–17:30 +0800.
- Old-session shell id `sh_254626b79001MxqiQmMfN5k14w`; its output file (may persist at `C:\Users\ruby.tian\.local\share\opencode\shell\e6e9cfee3702fb8bda7c353e87716658a378d587\sh_254626b79001MxqiQmMfN5k14w.out`) only ever printed the make header — monitor via WSL instead.
- If the harness killed it on disconnect (`ps aux | grep klayout` empty), **rerun the same command**: all intermediates are cached now (fill/merge/GDS regenerated 15:00–15:01), so `make drc` goes straight to the KLayout recipe.

### Monitoring (from WSL)

```
ps aux | grep klayout | grep -v
tail -5 /root/ORFS-may/flow/logs/asap7/vercore/base/6_drc.log
bash /mnt/c/Users/ruby.tian/Gitlab/design_conductor_reprod/build/drc_progress.sh
```

### When it completes — exact remaining edits

1. `cat /root/ORFS-may/flow/reports/asap7/vercore/base/6_drc_count.rpt` (DRV count; the `drc` target greps `<value>` out of `6_drc.lyrdb`).
2. `cp` that file into `pnr/runs/v2/` (committed as plain text; binary `6_drc.lyrdb` stays in the ORFS dir).
3. **README.md**: replace the "run in progress" cell in the DRC row of the ASAP7-tutorial mapping table (current text: `run in progress; DRV count committed as `pnr/runs/v2/6_drc_count.rpt``) with the measured verdict (0 → "DRC clean"; >0 → report count + what they are).
4. **pnr/README.md**: same for the stage-table `drc` row hard-gate column; optionally add a §5 verification step with exact expected output.
5. Delete `build/drc_progress.sh` scratch; commit + push per §2; verify remote == HEAD + tree clean.

If it proves impossible within a reasonable window: do NOT fake a number — document the stage as "full ASAP7 KLayout deck run exceeds a practical window here" and lean on route-stage evidence already in the READMEs (`DRT-0199 = 0`, antenna `ANT-0001/0002 = 0`).

---

## 2. Working conventions (standing requirements)

- **Git**: commit as `Zilu Tian <zilu.tian@uzh.ch>` via `git -c user.name='Zilu Tian' -c user.email='zilu.tian@uzh.ch' commit`. **Push with Windows git only** (WSL git hangs on credential prompt). PowerShell prints a *false* `NativeCommandError` on git stderr — ignore it; verify with `git ls-remote --heads origin` == `git rev-parse HEAD` and `git status --short` empty. Commit+push every batch.
- **LFS**: `.gitattributes` tracks `*.elf *.hex *.vcd *.def *.gds *.spef` + `pnr/runs/v1/6_final.v`, `pnr/runs/v2/6_final.v`, `pnr/runs/v2/1_2_yosys.v`. 25 objects / 156 MB uploaded. `.odb` deliberately excluded (documented). Scratch (`build/`, `sw/build/`, `*.vvp`) ignored.
- **Docs**: every result/config documented with its generation command; folder READMEs with per-file instructions; exact reproducible verification steps with exact expected outputs; images inlined; P&R content in `pnr/`; test scripts explicit in names; top-level README explains P&R stages. Show images via the in-app browser. Long work in background shells.
- **PowerShell mangles `$vars`** inside `wsl ... bash -c "..."` — always put complex logic in a script file under `build/` (gitignored) and run `wsl -d Ubuntu-24.04 -u root -- bash build/<script>.sh`.
- **Box-drawing chars** in `COMPANION_BOOK.md` trees defeat the edit tool → line-based Python scripts in `build/`.

## 3. Repo state

HEAD `92d83aa` == `origin/main`, tree clean. Pushed history (oldest→newest): `9bd4baf` restructure → `220cd17` renames → `3aaac0c` README flow → `3ea168a` reading guide → `2167c56`+`0e0910c` vias+Appendix F+rtl table → `db72f55` example/ → `8b891b6` LFS batch → `e5f905a` tutorial mapping + arch figure → `9ef9930` top-level `images/` → `92d83aa` layer overview via dots/counts + panel-difference explanation.

## 4. Everything already done (do not redo)

- Directed suite 5/5 vs Spike; CoreMark 3,765 iter/s (CPI 1.2497, 3,930,554 cycles, CRCs 0xe714/0x1fd7/0x8e3a).
- v2 P&R: Fmax 1,167.9 MHz, 2,505 µm² ex-cache, WNS −180.20 ps vs 676 ps (honest miss on multiplier stage-2), 16.2 mW, IR 0.51–0.59 %. v1: 834.9 MHz, −521.63 ps. Post-synth ~2,260 µm²; hier twin 2,463 µm² (EX-MUL 1,008 µm² 40.9 %, regfile 813 µm² 33.0 %, TOP 352 µm²).
- `example/` worked example (hello.c tour; Appendix F pointer; `run_test.sh hello` PASS cycles=29 insns=24 writes=16 CPI=1.2083).
- README flow mapped to Chipyard ASAP7 tutorial (syn/par/DRC/LVS/sim/power-rail/sign-off) with missing-step explanations (LVS no open deck + structural equivalence; VCS commercial, Icarus+Spike stronger; Voltus dynamic → static/vectorless = finish).
- Figures: `images/vercore_pipeline.png` (gen `python3 tools/arch_diagram.py images/vercore_pipeline.png`) + `images/floorplan_modules.png`, both embedded top-level.
- `pnr/images/layers/` incl. `metal_all.png` (via dots, 215,617 instances, per-panel counts); §4.3 explains panel differences (M1 rails/pin-access only; M2–M7 signals; M5/M6 PDN straps 0.12 µm vertical / 0.288 µm horizontal @5.4 µm pitch; M8/M9 empty). Book §8.2 + appendix aligned.
- Re-emitted `6_final.def`/`6_final.v` byte-identical to committed LFS copies; `6_final.spef` differs only in `*DATE` (benign).

## 5. Environment facts

- Repo: `C:\Users\ruby.tian\Gitlab\design_conductor_reprod` = `/mnt/c/...` in WSL (`wsl -d Ubuntu-24.04 -u root`).
- ORFS `/root/ORFS-may` (b23706a6) + prebuilt OpenROAD 26Q2; results/logs/reports under `flow/{results,logs,reports}/asap7/vercore/base/`. v1 `.spef` lost (overwritten) — historical note.
- Present: klayout, openroad, yosys (flow uses `/root/yosys/build-rel/yosys`), spike, iverilog. Missing: vcs, netgen, magic, xrun.
- DRC deck `platforms/asap7/drc/asap7.lydrc` (561 lines). LVS not runnable (no `KLAYOUT_LVS_FILE` for ASAP7) — documented in README.

## 6. File map

`README.md` top-level; `pnr/README.md` (stage tables, §4.3, §5 verify); `rtl/README.md`; `results/README.md`; `example/README.md`; `COMPANION_BOOK.md`; `tools/` (`run_synth.sh`, `run_all_tests.sh`, `run_coremark_test.sh`, `def_layer_images.py`, `arch_diagram.py`, `floorplan_modules.py`, `synth_hier.sh`); `pnr/runs/v1|v2/`; `pnr/images/`; `images/`; `build/` scratch.
