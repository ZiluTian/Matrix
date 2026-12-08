# Multiplier waveforms

`t_mul.vcd` is the full simulation, and `w_gtkwave_t_mul_window.vcd` and
`w_gtkwave_t_mul_products.vcd` are slices around handshakes and products.
The corresponding `gtkwave_t_mul_*.png` files were rendered with GTKWave.

## Replay and verify

From the repository root in WSL, fetch the VCDs with `git lfs pull` and run:

```bash
gtkwave results/waveforms/w_gtkwave_t_mul_products.vcd
```

Inspect `result_q` for `00000001` and `FFFE0001` and correlate those
updates with `mul_out_valid`. To regenerate a full VCD:

```bash
bash tools/run_test.sh t_mul
vvp build/t_mul.vvp +hex=sw/build/t_mul.hex \
  +trace=sw/build/t_mul.trace +max=5000000 +vcd=build/t_mul.vcd
```

Expect 9295 cycles and `mismatches=0`. The
[waveform render instructions](../README.md#2-waveforms--real-gtkwave-renders-of-the-t_mul-run)
cover slicing and PNG export.
