# Boot VerCore from a text file

Open [`hello.hex`](../results/sim/hello/hello.hex) at line 8193. The
four lines `17`, `e1`, `00`, `00` are the first instruction VerCore
will fetch. Each line is one byte, starting at address zero, so line
8193 goes into address `0x2000`. RISC-V's little-endian byte order puts
the least significant byte first:

```text
RAM addresses       0x2000  0x2001  0x2002  0x2003
Bytes from the file     17      e1      00      00
Instruction word           0x0000e117           → auipc sp,0xe
```

That instruction sets the stack pointer to `0x2000 + 0xe000 =
0x10000`. Spike predicts the same write in the first line of
[`hello.trace`](../results/sim/hello/hello.trace): `00002000 02 00010000`
means “at PC `0x2000`, write `0x10000` to register `x2` (`sp`).”
The HEX file supplies the bytes; the trace lets us check what the CPU
does with them.

## Watch it happen

From the VerCore design directory in WSL, with Icarus Verilog installed, run
`git lfs pull` to download the archived program image. Then:

```bash
mkdir -p build
iverilog -g2012 -I rtl -s vercore_tb -o build/hello.vvp \
  rtl/*.v tb/vercore_tb.v
vvp build/hello.vvp \
  +hex=results/sim/hello/hello.hex \
  +trace=results/sim/hello/hello.trace \
  +max=5000000 \
  +vcd=build/hello.vcd
```

`iverilog` builds the simulated circuit (`build/hello.vvp`); `vvp`
supplies the program and the reference trace at runtime. You can run a
different program on the same simulated circuit by changing the HEX
and trace together. The `hello` run should report:

```text
[TB] opened trace file: results/sim/hello/hello.trace
[TB] RESULT: PASS
[TB] cycles=29 insns=24 writes=16 CPI=1.2083
[TB] mismatches=0
```

Open `build/hello.vcd` with `gtkwave`. Start with `ic_va` (the address
being fetched) and `ic_din` (the instruction word). After reset, look
for `0x2000` and `0x0000e117`. A few cycles later, look for the writeback
event with `wb_pc=0x2000`, `wb_rd=2`, and `wb_data=0x00010000`. A store or
branch can count as an instruction without producing a register write,
which is why the 24 instructions and 16 writes differ. CPI divides
the 29 counted clock cycles by the 24 instructions that entered EX.

## What the testbench does

1. **Put the program in memory before the first fetch.**
   [`vercore_tb.v`](vercore_tb.v) connects `u_dut` (the CPU) to `u_mem`
   (64 KiB of RAM). It zeroes RAM, then calls `$readmemh(hexfile, u_mem.ram)`.
   `$readmemh` is built into Verilog simulators; it needs no import or
   include. Icarus may warn that the file is shorter than RAM. That is
   expected for this image: the rest of RAM was already zeroed.
2. **Let the CPU start running.** `reset_n` goes high at 23 ns, and the
   CPU begins fetching from its reset PC, `0x2000`. The testbench's 10 ns
   clock drives simulation; the physical clock target is set separately
   in [`pnr/config/vercore.sdc`](../pnr/config/vercore.sdc).
3. **Match each write against Spike.** At a rising edge with
   `wb_reg_write` asserted, the testbench consumes the next hex
   `pc rd value` line and compares all three fields.
4. **Wait for the program to declare its result.** There is no operating
   system to handle `exit()`. Instead, [`test_util.h`](../sw/test_util.h)
   gives the C program a way to announce pass or fail: write an agreed
   value to RAM address `0x10`. CoreMark uses the same idea to
   mark when to start and stop counting its timed cycles.

| RAM address | Meaning |
| --- | --- |
| `0x10` | Completion word: `0x00000001` means PASS, `0x0000BAAD` means FAIL, and `0xDEADC0DE` produces `DONE (magic)`. Zero leaves the test running. See [`test_util.h`](../sw/test_util.h). |
| `0x14` | CoreMark stores `0x53544152` (`STAR`) and `0x53544F50` (`STOP`). The testbench snapshots the cycle and instruction counters at these stores. |
| `0x18`, `0x1C`, `0x20`, `0x24` | CoreMark list, matrix, state, and aggregate CRCs. See [the benchmark port](../sw/coremark_port/README.md) for expected results. |

## Change what you run

To regenerate the inputs from source, run `bash tools/run_test.sh hello`.
[`elf2hex.py`](../tools/elf2hex.py) creates the byte image from the
linked ELF; the wrapper also generates the Spike reference. See the
[file inventory](../rtl/README.md#generate-fresh-test-inputs-and-artifacts)
for exactly what the script writes.

| Runtime argument | Meaning | Default |
| --- | --- | --- |
| `+hex=<path>` | Program image: one hex byte per line. | `prog.hex` |
| `+trace=<path>` | Spike reference register writes. `+trace=none` disables comparison, as used for CoreMark. | `trace.txt` |
| `+max=<cycles>` | Timeout in simulated clock cycles after reset is released. | `50000000` |
| `+vcd=<path>` | Write a waveform; omit for a text-only run. | No waveform |

Relative paths are resolved from the directory where you run `vvp`.

## Interpret failures and coverage

| What you see | What to look at |
| --- | --- |
| `WARNING: cannot open trace file` | Check the path passed to `+trace`. The testbench continues with comparison disabled, so even `RESULT: PASS` with zero mismatches does not establish that the trace was checked. |
| `write #N mismatch`, `trace exhausted`, or `bad trace line` | Check the first reported mismatch. Confirm the HEX and trace came from the same executable. The message identifies the differing write or invalid trace input. |
| `RESULT: FAIL` or `TIMEOUT` | The program either reported failure or did not publish a recognized completion word before the cycle limit. Confirm the program image loaded and inspect the writeback and memory signals in the [waveform viewer](../results/waveforms/README.md). |

The directed tests check the writes that VerCore emits against the
reference stream. This harness does not compare every instruction or
store, require the reference file to be exhausted at completion, or
compare cycle timing against Spike. CoreMark uses its CRCs to check
the benchmark output and uses RTL cycle counts to measure performance.
