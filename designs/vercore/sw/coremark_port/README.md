# VerCore CoreMark port

[`cm_main.c`](cm_main.c) runs the upstream kernels with the 2K performance
inputs, marks the timed region by writing to `0x14`, and reports CRCs and
pass/fail through RAM. [`core_portme.h`](core_portme.h) supplies the types
and build options expected by the upstream kernels.

## Run and verify

From the VerCore design directory in WSL, run `bash tools/run_coremark_test.sh 10`.
Expected for v2:

```text
[TB] timed region: cycles=3930554 insns=3145131 CPI=1.2497
```

Expect `RESULT: PASS` and CRCs `0000e714`, `00001fd7`, and `00008e3a` for
the list, matrix, and state kernels, respectively. The
[simulation artifacts](../../results/sim/coremark/README.md) explain
how to replay the committed memory image.
