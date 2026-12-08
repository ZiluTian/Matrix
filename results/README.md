# `results/` — reports and waveform renders

This directory holds the reproduction's *reports* and the waveform
renders. Everything physical-design — the run artifacts (flow logs,
`6_finish.rpt`), the config inputs, and every layout image — lives under
`../pnr/`, and its reading guides (flow log, `6_finish.rpt` block by
block, image catalog) are in `../pnr/README.md` §3–4.

**Environment convention:** all commands run from the repo root inside WSL
(`Ubuntu-24.04`, as root). Paths such as `/root/ORFS-may/...` are WSL-side;
the ORFS checkout is paired with the prebuilt OpenROAD binary
(see the header of `tools/run_synth.sh` for why that pair).

```
results/
├── README.md                  <- this file
├── paper_comparison.md        <- live verdict table: reproduction vs paper
└── waveforms/                 <- real GTKWave renders of the t_mul run
    ├── gtkwave_t_mul_window.png    <- zero-product handshake window
    ├── gtkwave_t_mul_products.png  <- window with real products
    └── gtkwave_t_mul_full.png      <- whole-run overview
```

---

## 1. `paper_comparison.md` — the verdict

The single live document comparing every reproduction number against the
paper's claims (CoreMark score, CPI, frequency, area, GDS, verification
method): paper claims table → functional verification → CoreMark (v1/v2) →
physical design (v1/v2) → per-metric verdict with ✅/⚠️.

It is deliberately hand-maintained: each row records *which run* produced
the number, so there is no single command that regenerates it. The numbers
it quotes come from the artifacts under `../pnr/runs/`.

## 2. `waveforms/` — real GTKWave renders of the t_mul run

These are **not** redrawn plots: they are GTKWave's own PostScript renderer
driven headless (Xvfb + GTKWave's Tcl API), converted to PNG. What you see
is what GTKWave draws.

### 2.1 The source VCD

```bash
vvp build/t_mul.vvp +hex=sw/build/t_mul.hex \
    +trace=sw/build/t_mul.trace +max=5000000 +vcd=build/t_mul.vcd
```

(`build/t_mul.vvp` comes from `tools/run_test.sh t_mul`, which also builds
the ELF, the Spike reference trace and the hex image; 21 MB VCD, 9,295
cycles at the 10 ns TB clock.)

Probe signal transitions anywhere with:

```bash
python3 tools/vcd_changes.py build/t_mul.vcd result_q 940000 1200000
```

### 2.2 Time windows (readable zooms)

The full run is too dense to read, so two windows are sliced out. The
slicer carries over each signal's last pre-window value so signals show
their true held value at the window start instead of `x`:

```bash
python3 tools/vcd_slice.py build/t_mul.vcd build/w_gtkwave_t_mul_window.vcd \
    940000 1200000     # case {0,0}: four zero-product muls
python3 tools/vcd_slice.py build/t_mul.vcd build/w_gtkwave_t_mul_products.vcd \
    2000000 2300000    # directed cases with real products
```

### 2.3 The renders

`tools/waveform_shots.sh` runs the whole chain (slice → GTKWave Tcl PS
export → ImageMagick rotate/trim) for all three images:

```bash
bash tools/waveform_shots.sh
```

| File | Shows |
| --- | --- |
| `gtkwave_t_mul_window.png` | directed case {0,0}: `mul_start` → `v1_q` → `valid_q` → `mul_out_valid/ready` handshake, `global_stall`/`mul_stall` pulses; `result_q` correctly holds `00000000` (0×0) |
| `gtkwave_t_mul_products.png` | real products landing in `result_q` (`00000001`, then `FFFE0001` = 0xFFFF², the reference schoolbook partial product) with operand buses `mul_a`/`mul_b` (`FFFFFFFF`, `0000FFFF`, …) |
| `gtkwave_t_mul_full.png` | whole-run overview: all 9,295 cycles, all 16 signals — density shows the stall-heavy multiply phases |

Single manual render (same pipeline, one window):

```bash
xvfb-run -a env PS_OUT=$PWD/build/out.ps \
  gtkwave build/w_gtkwave_t_mul_products.vcd --script tools/t_mul_export.tcl
convert -density 150 -background white -rotate 90 -trim +repage \
  build/out.ps results/waveforms/gtkwave_t_mul_products.png
```

(`-rotate 90` undoes GTKWave's portrait-page rotation of the landscape
waveform drawing; `tools/t_mul_export.tcl` holds the 16-signal list.)

## 3. End-to-end reproduction checklist

```bash
tools/run_all_tests.sh                 # all directed tests vs Spike (5/5 PASS)
tools/run_test.sh t_mul                # one test: build + Spike trace + sim
tools/run_coremark_test.sh 10          # CoreMark 2K run, N=10 (EEMBC CRC check)
tools/run_synth.sh                     # RTL-to-GDS (v2 current tree)
bash tools/synth_hier.sh /root/vercore_hier.v          # for module floorplan
bash tools/waveform_shots.sh           # for the waveform images
```