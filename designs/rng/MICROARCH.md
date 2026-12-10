# RNG microarchitecture

The whole design is [25 lines of Verilog](rtl/xorshift32_rng.v). This
page collects its microarchitecture facts in one place: the module
hierarchy, the priority control that decides what the state register
captures on each edge, the three-stage xorshift datapath, and what the
archived ASAP7 run mapped it to. The [design overview](README.md) and
the [worked example](example/README.md) carry the narrative; the
[RTL guide](rtl/README.md) holds the interface contract; this is the
reference for *how the hardware is arranged*. All signal names below
are the actual names in [`rtl/xorshift32_rng.v`](rtl/xorshift32_rng.v).

![RNG microarchitecture: the 32-bit state register random_word feeds three shift-and-XOR stages (left 13, right 17, left 5); a priority selector picks the transformed word, the normalized seed, the reset value 1, or the current word, and the register captures the selected value on the rising clock edge](images/rng_datapath.svg)

Read the figure left to right as one enabled advance: the current word
enters the three shift-and-XOR blocks, the selector chooses among
reset, seed load, the transformed word, and hold, and the register
captures the result. The feedback line at the bottom returns
`random_word` to the shift logic, which is the only loop in the design.
The [worked example](example/README.md#1-compute-the-first-word-by-hand)
follows seed `1` through exactly these three stages.

## Module hierarchy

```text
xorshift32_rng                     rtl/xorshift32_rng.v  (top: the whole design)
└── random_word[31:0]              one 32-bit register, the only state
```

One module, one `always @(posedge clk)` block, no submodules, no
memories, and six ports (`clk`, `reset`, `enable`, `seed_load`,
`seed[31:0]`, `random_word[31:0]`). The only element that stores state
is `random_word`, and it is also the only output. With no hierarchy,
[`rtl.f`](rtl.f) lists exactly one file, and synthesis maps the entire
design flat.

## Control: a priority mux, not an FSM

The single register update encodes the whole "FSM". At each rising edge
of `clk`, the first true condition wins
([xorshift32_rng.v](rtl/xorshift32_rng.v#L17-L24)):

| Priority | Condition | New `random_word` | Meaning |
| --- | --- | --- | --- |
| 1 | `reset` is high | `0x00000001` | synchronous reset has priority over everything |
| 2 | `seed_load` high and `seed` nonzero | the exact `seed` word | load the seed |
| 2 | `seed_load` high and `seed` is zero | `0x00000001` | a zero seed is normalized to `1` |
| 3 | `enable` is high | the next xorshift word | advance the sequence |
| 4 | all controls low | `random_word` | hold the current word |

Reset is **synchronous** (sampled on the rising edge, not an
asynchronous pin), which is why synthesis maps the 32 state bits to
plain `DFFHQx4` flops with the reset folded into the next-state logic
rather than to async-reset flops — unlike the
[warp tiles](../warp4/MICROARCH.md#resources), whose 4,041
register-file bits map to async-reset `DFFASRHQNx1` flops.

The testbench proves priority 1 beats priority 2: it holds `reset`,
`seed_load`, and `enable` all high with `seed = 0x12345678`
([rng_tb.v](tb/rng_tb.v#L4-L8)), and the first rising edge still loads
`0x00000001` ([rng_tb.v](tb/rng_tb.v#L30)). This is the reset-priority
claim the [book](../../MATRIX_BOOK.md) makes, checked here against both
the RTL and the testbench.

## Datapath: xorshift32

The next-state logic is three combinational shift-and-XOR stages
([xorshift32_rng.v](rtl/xorshift32_rng.v#L13-L15)):

| Stage | RTL | Shift |
| --- | --- | --- |
| `first_shift` | `random_word ^ (random_word << 13)` | left 13 |
| `second_shift` | `first_shift ^ (first_shift >> 17)` | right 17 |
| `next_word` | `second_shift ^ (second_shift << 5)` | left 5 |

These are the amounts the book states (left 13, right 17, left 5), and
they match the RTL exactly; the
[datapath figure](images/README.md#logical-datapath) draws the same
three blocks. All shifts are unsigned and every intermediate is 32
bits: a left shift discards bits past bit 31, and `>>` fills the
vacated high bits with zeros. The stages are combinational, so they
compute a candidate word *between* edges; the register captures it only
on an enabled rising edge.

Zero is a fixed point of all three XORs (`0 ^ 0 = 0`), so the design
never lets the state reach zero: `DEFAULT_SEED = 32'h0000_0001`
([xorshift32_rng.v](rtl/xorshift32_rng.v#L11)) is what reset loads, and
a zero `seed` is replaced by it on the load edge
([xorshift32_rng.v](rtl/xorshift32_rng.v#L21)). That is why the
testbench's zero-seed case returns to `0x00000001` and then reproduces
the first generated word.

## The observable output

`random_word` is the only output and the only state, so the design has
exactly one observable. The testbench samples it 1 ns after each rising
edge, once the register update has settled
([rng_tb.v](tb/rng_tb.v#L17-L26)), and compares it against a
hand-listed hex constant — it never reuses the DUT's shift logic as its
checker. The [clock-by-clock table in the worked
example](example/README.md#2-follow-the-clock-and-reseed) lists every
checked edge from the 5 ns reset through the 125 ns zero-seed advance.

## Resources

From the archived ASAP7 synthesis report
([`pnr/runs/initial/synth_stat.txt`](pnr/runs/initial/synth_stat.txt)):

| Quantity | Value | Where it comes from |
| --- | --- | --- |
| Total cells | 261 | synthesis statistics |
| Cell area | 40.68 µm² | `Chip area for module '\xorshift32_rng'` |
| Sequential area | 11.664 µm² (28.67%) | `of which used for sequential elements` |
| Plain flops (`DFFHQx4`) | 32 | exactly one per `random_word` bit |
| XOR/XNOR cells | 81 (50 `XNOR2x2`, 26 `XNOR2x1`, 5 `XOR2x2`) | 13.37 µm² combined |

The 32 flops are the state register; the XOR/XNOR cells are the
shift-and-XOR feedback logic. There is no imported macro or hardened
memory — synthesis maps all of it to standard cells.

The routed run adds buffers and clock-tree cells on top of the synthesis
area. From [`pnr/runs/initial/6_report.json`](pnr/runs/initial/6_report.json):

| Quantity | Value |
| --- | --- |
| Post-route standard-cell area | 54.14 µm² (640 std cells) |
| Sequential cells | 32, 11.66 µm² |
| Die / core area | 40 × 40 µm die, 1,279.83 µm² core |
| Routed timing | 0 setup/hold violations @ 2,000 ps, min period 387.70 ps |

Synthesis maps the logic to 40.68 µm²; the routed standard-cell area is
54.14 µm². The difference is what the flow adds on top of the mapped
logic — `6_report.json` counts 69 timing-repair buffers (5.06 µm²), 8
clock-tree buffers (1.14 µm²), and 3 inverters (0.15 µm²), alongside
the resizing and net buffering that placement and routing apply. The 32
state flops (11.66 µm²) appear in both figures. The
[physical floorplan](images/README.md#physical-floorplan) colors the
placed state, XOR/XNOR, and remaining-logic groups by measured area.

## Trace one edge

The [worked example](example/README.md) is the shortest complete trace:
seed `1` passes through the three stages to `0x00042021`, which the
register captures on the enabled edge at 15 ns. The testbench's
[reset-priority check](tb/rng_tb.v#L30) and zero-seed normalization are
the two control corners; the
[recorded simulation log](results/simulation.log.txt) shows all thirteen
checks passing.

## Related pages

- [Design overview](README.md) — what the generator is for and the
  results at a glance.
- [RTL and interface guide](rtl/README.md) — the priority table and
  port contract.
- [Worked example](example/README.md) — seed to output word, edge by
  edge.
- [Physical-design archive](pnr/runs/initial/README.md) — the routed
  run these resources come from.
