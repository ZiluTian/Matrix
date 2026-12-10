# Worked example: from seed to output word

Follow the first checks in the
[testbench](../tb/rng_tb.v#L4-L37). The design starts with
`reset=1`, `seed_load=1`, and `enable=1`; [the
RTL](../rtl/xorshift32_rng.v) gives reset priority, so the first rising
edge loads `0x00000001` even though `seed` is held at `0x12345678`. The
test then drops reset and seed load so `enable` can advance the sequence.

## 1. Compute the first word by hand

The [logical datapath](../images/README.md#logical-datapath) shows the
three stages between the state register's output and input. `^` is
bitwise XOR: for each bit, the result is 1 if the two input bits differ.

| Operation with initial state `0x00000001` | Shifted value | Word after XOR |
| --- | --- | --- |
| XOR the state with itself shifted left 13 | `0x00002000` | `0x00002001` |
| XOR that result with itself shifted right 17 | `0x00000000` | `0x00002001` |
| XOR that result with itself shifted left 5 | `0x00040020` | `0x00042021` |

These three stages are combinational: they calculate a candidate
word between edges. On the enabled edge at **15 ns**, the register
captures `0x00042021`. That value becomes the starting point for the
next advance.

## 2. Follow the clock and reseed

The testbench clock rises every 10 ns, starting at 5 ns. It changes
the controls between rising edges and checks `random_word` just after
the edge.

| Rising edge | Action | `random_word` after the edge (hex) |
| --- | --- | --- |
| 5 ns | Reset, even though seed load and enable are asserted | `00000001` |
| 15 ns | First advance | `00042021` |
| 25 ns | Second advance | `04080601` |
| 35 ns | Hold with `enable=0` | `04080601` |
| 45 ns | Resume | `9dcca8c5` |
| 55 ns | Load seed `12345678` | `12345678` |
| 65 ns and 75 ns | Advance twice from that seed | `87985aa5`, then `155b24a3` |
| 85 ns | Reload `12345678` with `enable=0` | `12345678` |
| 95 ns and 105 ns | Advance twice from the reloaded seed | `87985aa5`, then `155b24a3` again |
| 115 ns and 125 ns | Load zero, then advance | `00000001`, then `00042021` |

## 3. Run the example

From the repository root in WSL with Icarus Verilog:

```bash
mkdir -p build
bash tools/run_sim.sh rng build/rng.vvp > build/rng.run.log
grep -E '^(default step 1|seeded step|replay step|rng: PASS)' build/rng.run.log
```

The first line contains `00042021`. Each `seeded step` should match
its corresponding `replay step`, and the last line should start with
`rng: PASS`. The [full recorded log](../results/simulation.log.txt)
includes the hold, reset-priority, and zero-seed checks.
