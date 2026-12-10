# Worked example: run a branch, rejoin, and store four results

Both warps run a short program from the
[testbench ROM](../tb/dual_warp_tb.v#L123-L143). A lane writes `10` if
its byte offset is zero and `20` otherwise. The warp then stores all
four lane results. The test also holds back one of warp 0's instruction
fetches so you can watch warp 1 finish independently.

## 1. Find the inputs and program

There is no input array to initialize. The first instruction supplies
lane IDs `0`, `1`, `2`, and `3`. The next instruction shifts these IDs
left by two, giving byte offsets `[0, 4, 8, 12]` in each lane's `x1`.
The branch compares each lane's `x1` with `x0`, which always reads zero.

This is **warp 0's** program in ROM address order. Warp 1 starts at
`0x100`, so add `0x100` to each PC for warp 1. The branch and join
offsets stay the same. The one different instruction is the store:
warp 1 uses `sw x4,64(x1)` (`0x0440a023`) at PC `0x11c`.

| Warp 0 PC | Instruction word | Instruction and effect |
| --- | --- | --- |
| `0x00` | `0x0000008b` | `lane_id x1`: each lane gets its own ID. |
| `0x04` | `0x00209093` | `slli x1,x1,2`: convert each ID to a byte offset. |
| `0x08` | `0x00008663` | `beq x1,x0,+12`: if equal, go to `0x14`; otherwise, go to `0x0c`. |
| `0x0c` | `0x01400213` | `addi x4,x0,20`: the fall-through path assigns decimal `20`. |
| `0x10` | `0x00c0300b` | `join +12`: name `0x1c` as the common continuation. |
| `0x14` | `0x00a00213` | `addi x4,x0,10`: the taken path assigns decimal `10`. |
| `0x18` | `0x0040300b` | `join +4`: also name `0x1c` as the common continuation. |
| `0x1c` | `0x0240a023` | `sw x4,32(x1)`: store each lane's `x4` at a different byte address. |
| `0x20` | `0x0000200b` | `halt`: mark this warp complete. |

`BEQ` and `ADDI` use standard RISC-V encodings. `lane_id`, `join`, and
`halt` are [local SIMT instructions](../rtl/README.md).

## 2. Follow the lane mask in execution order

A four-bit mask says which lanes execute; the rightmost bit is lane 0.
The instructions above are listed by address, but the hardware runs
the **taken** path first:

| Step | Active mask | What happens to the lane registers |
| --- | --- | --- |
| Compare `x1` with zero at `0x08` | `1111` | Only lane 0 matches. The core saves the other lanes' mask and their next PC (`0x0c`). |
| Run the taken path at `0x14` | `0001` | Lane 0 writes `10` to its `x4`. At `0x18`, the first `join` saves the common continuation address and switches to the deferred path. |
| Run the deferred path at `0x0c` | `1110` | Lanes 1–3 write `20` to their own copies of `x4`. At `0x10`, the second `join` checks the matching continuation address and restores the original mask. |
| Continue together at `0x1c` | `1111` | All four lanes execute `SW` and store `[10, 20, 20, 20]`. |

This is **reconvergence**: the lanes share a PC again, and their
registers keep the different results. The state machine that saves the
path and restores the mask is in [`warp_core.v`](../../warp4/rtl/warp_core.v).

## Follow the kernel from CUDA to PTX

The RTL's explicit save-and-restore has a CUDA counterpart: a
divergent `if` in a kernel. The
[GPGPU-Sim tutorial](../../../tools/benchmarks/gpgpu_sim/TUTORIAL.md)
translates this exact ROM into PTX (via
[`translate.py`](../../../tools/benchmarks/gpgpu_sim/translate.py)) and runs it on
a GPU simulator. The generated branch body for warp 0 — one label per
PC, `beq_0_r<N>` is register `x<N>`:

```text
beq_0_pc_8:
    setp.ne.u32 cond, 0, 0;            // false by default; inactive lanes never branch
    @active setp.eq.u32 cond, r1, r0;  // compare x1 with zero
    @cond bra beq_0_pc_14;             // lane 0 takes the branch
beq_0_pc_c:
    @active add.u32 r4, r0, 20;        // fall-through path: x4 = 20
beq_0_pc_10:
    bra beq_0_pc_1c;                   // join +12 -> the common PC
beq_0_pc_14:
    @active add.u32 r4, r0, 10;        // taken path: x4 = 10
beq_0_pc_18:
    bra beq_0_pc_1c;                   // join +4  -> the same PC
beq_0_pc_1c:
    ...                                // all lanes store x4 together
```

The three ideas line up one-to-one:

- **Divergence** is the `@cond bra`: only lane 0's predicate is true,
  so only lane 0 branches — the PTX equivalent of executing the taken
  path with mask `0001`.
- **The RTL's saved mask and PC** have no PTX instruction: hardware
  reconvergence (or the compiler) owns that bookkeeping instead. The
  translator makes this explicit by turning *both* `join` instructions
  into plain jumps to the same label, `beq_0_pc_1c`.
- **Reconvergence** is the shared target: both arms branch to the same
  address, exactly where the RTL restores the full mask and all four
  lanes store `[10, 20, 20, 20]`.

Matching output words across the two systems does not require them to
execute the two arms in the same order — the RTL saves the deferred
path explicitly, while GPGPU-Sim's hardware scheduler chooses.

## 3. Watch the other warp keep running

The testbench [holds warp 0's fetch response](../tb/dual_warp_tb.v#L138-L151)
at PC `0x14`, before lane 0 can run its `addi`. In the
[annotated waveform](../images/README.md#simt-waveform-branch-split-join-and-a-waiting-warp),
watch these three events:

1. At **95 ns**, warp 0 takes the branch and waits for the instruction
   at `0x14`. `fetch_wait=01` means warp 0 is waiting.
2. By **255 ns**, warp 1 has run both paths, stored its results, and
   halted. `completed=10` while `fetch_wait=01` is the direct evidence
   that warp 1 finished while warp 0 waited.
3. The testbench releases the fetch. At **335 ns**, warp 0's second
   `join` restores `warp0_mask=1111` at PC `0x1c`.

The execute grant selects **which warp** may advance on an edge. The
active mask selects **which lanes** inside that warp take part.

## 4. Reproduce and read the outputs

From the repository root in WSL, with Icarus Verilog installed:

```bash
mkdir -p build
bash tools/run_sim.sh warp2x4 build/warp2x4-example.vvp \
  +reference_rom +simt_vcd=build/warp2x4-example.vcd > build/warp2x4-example.log
grep -E '^rom beq |^branch case=beq |^warp 1 finished|^warp2x4: PASS' build/warp2x4-example.log
```

The `rom beq` lines show the instruction words. The `branch case=beq`
lines show actual values read back through the host port:

| Lane | `x1` byte offset | Warp 0 destination | Warp 1 destination | Printed word |
| --- | --- | --- | --- | --- |
| 0 | `0` | `0x20` | `0x40` | `0000000a` (decimal `10`) |
| 1 | `4` | `0x24` | `0x44` | `00000014` (decimal `20`) |
| 2 | `8` | `0x28` | `0x48` | `00000014` |
| 3 | `12` | `0x2c` | `0x4c` | `00000014` |

Expect `warp 1 finished with warp 0 stalled at PC=00000014 (10 bypass grants)`
and `warp2x4: PASS (divergence, join, independent issue, fault isolation)`.
The `PASS` line also covers the uniform branch, `BNE`, and bad-join
cases described in the [testbench guide](../tb/README.md). To inspect
your own trace, open `build/warp2x4-example.vcd` in GTKWave.

## Disassemble and profile the trace

The [warp assembler and profiler](../../../tools/README.md#assemble-and-profile-warp-programs)
read the same run as disassembly and cycle accounting. One command
simulates with a waveform trace and profiles it:

```bash
bash tools/benchmarks/run_profile.sh warp2x4
```

The profiler disassembles the ROM rows the testbench printed and
samples the waveform on every clock edge. The parts that matter for
this example:

```text
  scenario beq, warp 0:
    00000000  0000008b  lane_id x1
    00000004  00209093  slli x1, x1, 2
    00000008  00008663  beq x1, x0, 12
    0000000c  01400213  addi x4, x0, 20
    00000010  00c0300b  join 12
    00000014  00a00213  addi x4, x0, 10
    00000018  0040300b  join 4
    0000001c  0240a023  sw x4, 32(x1)
    00000020  0000200b  halt

Warp 0:
  fetch-stall cycles: 17
  split-state cycles: NO_SPLIT=73, TAKEN_PATH=28, FALLTHROUGH_PATH=14

Execution-grant arbitration (issue bus):
  0b00 (idle): 62 cycles
  0b01 (warp 0): 41 cycles
  0b10 (warp 1): 12 cycles
Cycles with a fault asserted: 2
```

Every number maps to a step of this example: the disassembly is the
program from [step 1](#1-find-the-inputs-and-program); warp 0's 17
fetch-stall cycles are the deliberate wait from
[step 3](#3-watch-the-other-warp-keep-running) — the testbench withholds
warp 0's first taken-path instruction so warp 1's grants (the `0b10`
rows) can be observed; and the split-state timeline is the
reconvergence protocol of [step 2](#2-follow-the-lane-mask-in-execution-order)
counted in cycles: 28 cycles running the taken path (`TAKEN_PATH`),
14 running the deferred fallthrough (`FALLTHROUGH_PATH`), the rest
with no split open. The two fault cycles are the bad-join test from
the [testbench guide](../tb/README.md). The
[microarchitecture page](../MICROARCH.md) explains where each signal
comes from.

## Where this example lands in silicon

The archived [initial ASAP7 run](../pnr/runs/initial/README.md) takes this
exact RTL through the full ORFS chain and meets the target: **0 setup
and 0 hold violations** against the 2,000 ps
[constraint.sdc](../constraint.sdc), with the worst path finishing
**+160.19 ps** early (the `wns max` line reads 0.00 because no endpoint
violates) and an estimated Fmax of 543.54 MHz (min period 1,839.81 ps).
`bash tools/run_synth.sh --design warp2x4` reproduces it: both
datapaths, the round-robin arbiter, and the shared scratchpad are
synthesized from [`rtl.f`](../rtl.f) as one hierarchy, with every lane
register and the branch state becoming flip-flops. When a run finishes,
read `wns max` and `setup violation count` in `6_finish.rpt` against the
target; the [report walkthrough](../../vercore/pnr/REPORTS.md) explains
what those numbers mean.
