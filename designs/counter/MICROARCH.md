# Counter microarchitecture

The whole design is [13 lines of Verilog](rtl/demo_counter.v); this
page collects its microarchitecture facts in one place so every design
in the repository has the same documentation set. The
[design overview](README.md) and the [worked example](example/README.md)
carry the narrative; here is the structure.

## Module hierarchy

```text
demo_counter                       rtl/demo_counter.v
└── count[7:0]                     one 8-bit register, the only state
```

One module, one `always @(posedge clk)` block, no submodules, no
memories, no interfaces beyond the four ports
(`clk`, `reset`, `enable`, `count`: 11 port bits in total, as the
[synthesis statistics](pnr/runs/smoke/synth_stat.txt) confirm).

## Control: a priority mux, not an FSM

The single register update encodes the whole "FSM":

| `reset` | `enable` | Next `count` | Meaning |
| --- | --- | --- | --- |
| 1 | x | `8'd0` | synchronous reset has priority |
| 0 | 1 | `count + 8'd1` | increment; wraps 255 → 0 because the register is 8 bits |
| 0 | 0 | `count` | hold |

Reset is **synchronous** (sampled on the rising edge, not an
asynchronous pin), which is why synthesis maps it to plain
`DFFHQx4` flops with the reset folded into the next-state logic rather
than to async-reset flops — contrast the
[warp tiles](../warp4/MICROARCH.md#resources), where every state flop
is an async-reset part.

## Datapath

The incrementer is an 8-bit add-with-carry-in-zero; its carry out of
bit 7 is dropped (no carry flag exists). The feedback path — old
`count` into the adder — is drawn in the
[datapath figure](images/README.md#logical-datapath) and is the only
loop in the design:

![Counter datapath: count feeds an incrementer and next-value selection logic, then is stored in an eight-bit register](images/counter_datapath.svg)

## Resources

From the archived ASAP7 smoke run
([`pnr/runs/smoke/synth_stat.txt`](pnr/runs/smoke/synth_stat.txt)):

| Quantity | Value |
| --- | --- |
| Cell area | 6.62 µm² (`Chip area for module '\demo_counter'`) |
| Flops (`DFFHQx4`) | 8 — exactly one per `count` bit |
| Routed timing | 1,000 ps constraint, 0 setup/hold violations, minimum period 201.41 ps |

The 8 flops plus the increment logic are the entire silicon
footprint; the [placed layout](pnr/runs/smoke/README.md) colors the
state cells, increment/control cells, and clock cells separately.

## Trace one edge

The [worked example](example/README.md#follow-the-first-clock-edges)
tables the first five edges with exact times. The shortest trace is
the wraparound: at the 256th enabled rising edge (2575 ns in the
testbench timeline), `count = 255 = 0xff` and `enable = 1`; the
adder produces `0x100`, bit 8 is dropped, and `count <= 8'd0`. The
testbench samples at the following falling edge (2580 ns) and checks
`count === step[7:0]` with `step = 256` → `0` — a passing run proves
all 258 checks, reset through wrap.

## Related pages

- [Design overview](README.md) — narrative and figures.
- [Worked example](example/README.md) — edge-by-edge table and the
  gate-level equivalence lab.
- [Physical-design archive](pnr/runs/smoke/README.md) — the routed
  run this page's numbers come from.