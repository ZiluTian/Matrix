# Multiplier waveforms

`t_mul.vcd` is the full simulation, and `w_gtkwave_t_mul_window.vcd` and
`w_gtkwave_t_mul_products.vcd` are slices around handshakes and products.
The corresponding `gtkwave_t_mul_*.png` files were rendered with GTKWave.

## Read the plots from left to right

| Image | When to use it |
| --- | --- |
| [`gtkwave_t_mul_full.png`](gtkwave_t_mul_full.png) | Survey the whole 9,295-cycle test. Dense activity shows where much of the test spends time exercising multiplications; individual clock edges are easier to see in the slices. |
| [`gtkwave_t_mul_window.png`](gtkwave_t_mul_window.png) | Follow the zero-input case. The result can stay at zero even when a new result is ready; use `mul_out_valid`, not just changes on `result_q`, to identify completions. |
| [`gtkwave_t_mul_products.png`](gtkwave_t_mul_products.png) | Line up operands, stall pulses and hexadecimal products for nonzero inputs. |

![Nonzero multiplier products and their handshake](gtkwave_t_mul_products.png)

Time runs along the top in simulated nanoseconds. The left column names
each signal; compare different rows at the same horizontal position.
A high or low trace represents 1 or 0. A row such as `mul_a[31:0]`
is a 32-bit bus, drawn as one hexadecimal value until it changes.
The 10 ns testbench clock is for counting cycles and does not show the
physical design's clock period.

For one operation, locate `mul_start` and read `mul_a` and `mul_b` at
the beginning of the request. Move right across `v1_q` (stage one has
valid partial results) to `valid_q` and `mul_out_valid` (result
available). While the result is pending, `mul_stall` and `global_stall`
are high. When `mul_out_valid` and `mul_out_ready` are both high, the
core can take the result. In the figure, inputs `FFFFFFFF` and `FFFFFFFF`
produce the low word `00000001`; `0000FFFF × 0000FFFF` produces
`FFFE0001`. Use the VCD in GTKWave to zoom in or inspect other cases.

## Generate the waveform artifacts

From the VerCore design directory in WSL, build the multiplier test and replay
it with waveform dumping enabled:

```bash
bash tools/run_test.sh t_mul
vvp build/t_mul.vvp +hex=sw/build/t_mul.hex \
  +trace=sw/build/t_mul.trace +max=5000000 +vcd=build/t_mul.vcd
python3 ../../tools/visualization/vcd_slice.py build/t_mul.vcd \
  build/w_gtkwave_t_mul_window.vcd 940000 1200000
python3 ../../tools/visualization/vcd_slice.py build/t_mul.vcd \
  build/w_gtkwave_t_mul_products.vcd 2000000 2300000
```

The three VCDs at `build/` correspond to the archived files of the same
names here. The two slice windows are in picoseconds. Expect the full
run to report 9295 cycles and `mismatches=0`.

`bash tools/waveform_shots.sh` takes `build/t_mul.vcd`, makes the
slices above, and exports `gtkwave_t_mul_window.png`,
`gtkwave_t_mul_products.png`, and `gtkwave_t_mul_full.png` into
`results/waveforms/`. It uses GTKWave, Xvfb, and ImageMagick. The
[manual export commands](../README.md#23-the-renders) show the same
steps for a single PNG.

## Replay and verify the archive

Fetch the committed VCDs with `git lfs pull`, then open the product
window from the VerCore design directory:

```bash
gtkwave results/waveforms/w_gtkwave_t_mul_products.vcd
```

Inspect `result_q` for `00000001` and `FFFE0001` and correlate those
updates with `mul_out_valid`.
