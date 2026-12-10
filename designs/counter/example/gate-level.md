# Lab: prove the synthesized counter still behaves like the RTL

The main [worked example](README.md) stops at RTL simulation. The next
question a student usually asks is: *after synthesis rewrites my logic,
how do I know it still counts?* This lab answers that with formal
equivalence, no PDK required.

## What the lab does

[`tools/verification/check_equiv.sh`](../../../tools/verification/check_equiv.sh) runs Yosys twice:

1. `synth -top demo_counter` maps the RTL to generic gates (`$and`,
   `$xor`, `$dff`, ...) and writes `build/counter-gates.v`.
2. `equiv_make` pairs the RTL and gate-level versions of `count[7:0]`,
   then `equiv_simple`/`equiv_induct` prove every pair equivalent. The
   run ends with `equiv_status -assert`, so an unproven bit fails the
   command.

```bash
bash tools/verification/check_equiv.sh counter
# or
make equiv DESIGN=counter
```

Expected output:

```text
[equiv] counter top=demo_counter yosys=...
[equiv] PASS: demo_counter RTL and generic gates are equivalent
[equiv] log: build/counter-equiv.log  gates: build/counter-gates.v
```

Re-running the command reproduces that output. The log
(`build/counter-equiv.log`) ends with one equivalence group per state
bit, `count[7:0]` plus `count[0:0]` through `count[7:7]`, each marked
`1/1`, followed by `Equivalence successfully proven!`.

## Follow one bit through the transformation

In [`demo_counter.v`](../rtl/demo_counter.v), bit 0 updates as
`count[0] <= count[0] ^ enable` after reset. Yosys keeps a `$dff` for
that bit, and `synth` folds the XOR-with-enable into an inverter inside
the reset/enable multiplexer: with `enable` high the next value is
`~count[0]` (because `x ^ 1 = ~x`), with `enable` low the register
holds. The XOR gates in `build/counter-gates.v` are the incrementer's
carry chain, not this fold. The log prints each `$equiv` group; all
eight `count` bits are proven, not sampled by a test vector.

That distinction matters:

| Check | Evidence it gives |
| --- | --- |
| `run_sim.sh counter` | The testbench's chosen edges and values behave correctly. |
| `check_equiv.sh counter` | The next-state functions match for every shared count value and every reset/enable combination. The simulation also verifies that reset establishes the starting state. |
| ASAP7 placement/route | The mapped, placed, routed design meets (or misses) timing and DRC. |

Equivalence does **not** prove timing, power, or that the ASAP7 library
was used correctly. It isolates one step: synthesis preserved the logic.
The [smoke run](../pnr/runs/smoke/README.md) covers the later steps.

## Try it on a deliberate bug

After generating the netlist, change only the synthesized copy's
`count[0]` update to keep the old value, then compare it against the
original RTL using the second Yosys command in the script. Regenerating
both designs from the same changed RTL would check synthesis again and
would not detect a mistake in the source specification.
