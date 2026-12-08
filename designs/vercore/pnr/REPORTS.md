# How to read an OpenROAD finish report

Open the [v2 `6_finish.rpt`](runs/v2/6_finish.rpt) alongside this guide.
It is the report for the **routed** core. It answers a practical question:
when one register sends a value to another, does the value arrive in
time at the requested clock speed?

**v2's answer is no:** the worst path arrives **180.20 ps too late**
at the 676 ps target. The report records 152 setup violations and
zero hold violations. Those results refer to the timing models,
extracted interconnect, and [constraints](config/vercore.sdc) used in
this run.

## Start with half a dozen lines

From the VerCore design directory:

```bash
grep -E '^(tns max|wns max|core_clock period_min|setup violation count|hold violation count|max (slew|fanout|cap) violation count)' \
  pnr/runs/v2/6_finish.rpt
```

| Check | How to read it | v2 |
| --- | --- | --- |
| **WNS** (`wns max`) | Worst negative setup slack. A negative value is the worst missed deadline. `report_worst_slack` gives the actual worst slack, including positive margin when timing is met. | **−180.20 ps** |
| **TNS** (`tns max`) | Sum of negative setup slacks over violating endpoints. Use it with WNS and the count: one bad path and many marginal paths are different problems. TNS is not the delay of a single instruction. | **−17,117.59 ps** |
| **Setup / hold counts** | Setup checks that data arrives early enough before a capture edge. Hold checks that data does not change too soon after that edge. A clean hold count does not clear a setup violation. | **152 / 0** |
| **`core_clock period_min` / `fmax`** | The estimated minimum period and corresponding frequency for the actual core clock (`MHz = 10⁶ / period in ps`). Use `core_clock`; `vclk_core_clock` is a virtual clock for I/O constraints. | **856.20 ps / 1167.95 MHz** |
| **Electrical violation counts** | Count of pins violating applicable limits for transition time (slew), driven capacitance, or fanout. Read the count and check whether a finite limit was in force. | Slew **0**, capacitance **0**, fanout **0** |

The **676 ps target** comes from the SDC. The **856.20 ps estimate**
describes what this implementation could meet under the report's
analysis assumptions. You can compare runs using the same constraints
and timing models: [v1](runs/v1/6_finish.rpt) had WNS −521.63 ps,
159 setup violations, and an estimated 834.98 MHz; v2 improved on
all three, but still missed the target.

## Follow the path that missed setup

Jump to the [v2 multiplier path](runs/v2/6_finish.rpt#L254-L421) in
`report_checks -path_delay max`. The first printed path in that
section is a reset recovery check; it is not the worst setup path
of the core. Find `Path Group: core_clock` and `slack (VIOLATED)`.

1. **Between which registers?** `Startpoint` is
   `u_mul.lv3_q[2][28]`; `Endpoint` is `u_mul.result_q[31]`.
   The register names point back to the second half of the
   [pipelined multiplier](../rtl/riscv_zmmul_mul.v). The gate-level
   suffixes and cell names show how those registers were implemented.
2. **When did data arrive?** In the first half of the path table,
   follow the launch clock to the start register. In this example it
   reaches that register at 96.04 ps. Its clock-to-Q delay adds
   51.74 ps, so the data is at its output at 147.78 ps. Continue down
   through the gates and wires to **`data arrival time = 936.67 ps`**.
3. **When was it needed?** In the second half, the next capture clock
   starts at 676.00 ps. Follow the capture clock tree, the correction
   for clock paths that share wiring (clock reconvergence pessimism),
   and the library setup time to
   **`data required time = 756.47 ps`**.
4. **How late was it?** For setup, required minus arrival is
   `756.47 − 936.67 = −180.20 ps`. The printed
   `slack (VIOLATED)` is the result. Do not compare `936.67` directly
   with `676`: arrival includes launch-clock travel, and the receiving
   clock travels too.

`Delay` is the incremental delay of one step and `Time` is the running
timestamp. A large jump in `Time` points to a delay worth inspecting:
did it occur between a driver and a receiver on a net, or from a cell's
input to its output? `Fanout` is how many inputs the signal drives;
`Cap` is its electrical load; `Slew` is the transition time.
`^` and `v` mark rising and falling signal edges. Use
`report_checks -path_delay max reg to reg` to focus on internal
register paths, and the [worst-path image](images/README.md#trace-the-clock-and-worst-timing-path)
to see this path's physical location.

## Check that the numbers cover the right paths

- **Read the minimum-delay checks too.** In `report_checks -path_delay min`,
  data must arrive *after* the earliest allowed change. The
  [v2 example](runs/v2/6_finish.rpt#L86-L144) reports positive slack for
  the printed `core_clock` hold path. The full hold violation count is
  a better summary than the few printed examples. The `asynchronous`
  group checks reset release relative to a clock (recovery and removal).
- **Check clocks and constraints.** Before comparing slack across runs,
  confirm the clock period, I/O delays, library corner, and whether
  extracted parasitics were used. Placement estimates can differ
  materially from post-route values. `report_clock_skew` reports the
  relative arrival of a clock edge at two registers; the v2 setup skew
  shown is 17.60 ps. `No launch/capture paths found` for the virtual I/O
  clock is not evidence of a broken core clock tree.
- **Check for blind spots.** The `report_checks -unconstrained` option
  allows unconstrained paths in its output; the block can also repeat
  constrained paths. A nonempty block alone does not mean constraints
  are missing, and a few printed paths do not prove coverage. Check
  clocks, I/O constraints, and timing exceptions; investigate unexpected
  missing clocks, missing arrival or required times, and unconstrained
  endpoints. Similarly, the v2 fanout limit/slack near `1e30` is a
  placeholder for no effective finite limit, not an enormous margin.

## Read power, area, and rail integrity separately

- **Power is at the end of `6_finish.rpt`.** Start with the
  [`report_power` total](runs/v2/6_finish.rpt#L1029-L1041):
  `1.62e-02 W` is 16.2 mW. Columns separate power dissipated inside
  cells, power switching nets, and leakage. Rows show where it goes:
  combinational logic accounts for 51.3% in v2, the clock network 24.1%,
  and sequential logic 24.6%. This is a vectorless estimate; compare
  power across designs only under comparable activity, voltage, clock,
  and library assumptions.
- **Area and rail figures are in the flow log.** The
  [v2 finish log](runs/v2/vercore_flow_v2.log#L3171-L3211) reports
  `Design area 2505 um^2 61% utilization`. The larger cell-type `Total`
  (4,101.63 µm²) includes 1,596.39 µm² of filler cells; it is not the
  design cell area or the die outline area. For the power rails, check
  connectivity, then read **Worstcase IR drop** rather than the
  average: 3.96 mV on VDD (0.51%) and 4.55 mV on VSS (0.59%). The VSS
  value measures ground rise above nominal zero. Use the
  [heatmap](images/README.md#read-the-power-rail-heatmap) to locate it.
- **Route DRC, GDS DRC, and LVS answer different questions.** In
  [`vercore_flow_v2.log`](runs/v2/vercore_flow_v2.log), look at the last
  `DRT-0199` (router violations), `ANT-0001/0002` (antenna), and
  `PSM-0040` (rail connectivity). Earlier route iterations can report
  violations that the final iteration repairs. Neither a zero router
  count nor a clean GDS merge establishes final-GDS DRC or LVS. See the
  [GDS DRC status](README.md#post-route-gds-drc).
