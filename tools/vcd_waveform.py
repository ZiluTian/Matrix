#!/usr/bin/env python3
"""Render digital-signal waveforms from a VCD (matplotlib, dark theme).

Usage: vcd_waveform.py <file.vcd> <out.png> [--trigger SIGNAL] [--from N]
       [--cycles N] [--title TEXT]

Selects a window around the first rising edge of --trigger (default: first
mul in the run), then draws one lane per signal. 1-bit signals are square
waves; multi-bit signals show their hex value on every transition.
Signal selection is hard-coded below for the VerCore mul demo (t_mul VCD);
edit SIGNALS to reuse on other dumps.
"""
import sys
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch

CYCLE_PS = 10000          # TB clock period: 10 ns = 10000 ps
# (full VCD path, display label)
SIGNALS = [
    ("vercore_tb.clk",                                  "clk (TB)"),
    ("vercore_tb.reset_n",                              "reset_n"),
    ("vercore_tb.u_dut.global_stall",                   "global_stall"),
    ("vercore_tb.u_dut.mul_stall",                      "mul_stall"),
    ("vercore_tb.u_dut.id_mul_en",                      "id_mul_en (ID)"),
    ("vercore_tb.u_dut.mulen_idex",                     "mulen_idex (ID/EX)"),
    ("vercore_tb.u_dut.mul_a",                          "mul_a = rs1 (32b)"),
    ("vercore_tb.u_dut.mul_b",                          "mul_b = rs2 (32b)"),
    ("vercore_tb.u_dut.mul_start",                      "mul_start (EX->mul)"),
    ("vercore_tb.u_dut.u_mul.v1_q",                     "u_mul.v1_q (stage1 done)"),
    ("vercore_tb.u_dut.u_mul.valid_q",                  "u_mul.valid_q (stage2 done)"),
    ("vercore_tb.u_dut.mul_out_valid",                  "mul_out_valid"),
    ("vercore_tb.u_dut.mul_out_ready",                  "mul_out_ready"),
    ("vercore_tb.u_dut.u_mul.result_q",                 "u_mul.result_q (32b)"),
    ("vercore_tb.u_dut.u_regfile.we3",                  "regfile.we3 (WB)"),
    ("vercore_tb.u_dut.u_regfile.wd3",                  "regfile.wd3 (32b)"),
]

def load_vcd(path, wanted):
    """Return {name: [(time_ps, value_str), ...]} for wanted full paths."""
    id2name = {}
    stack = []
    trans = {w: [] for w in wanted}
    with open(path, 'rb') as f:
        in_defs = True
        t = 0
        for raw in f:
            line = raw.decode('ascii', 'replace').strip()
            if in_defs:
                if line.startswith('$scope'):
                    stack.append(line.split()[2])
                elif line.startswith('$upscope'):
                    if stack: stack.pop()
                elif line.startswith('$var'):
                    p = line.split()
                    if len(p) >= 5 and p[-1] == '$end':
                        width = p[2]; vid = p[3]; name = p[4]
                        full = '.'.join(stack + [name])
                        if full in wanted:
                            id2name[vid] = (full, width)
                elif line.startswith('$enddefinitions'):
                    in_defs = False
                continue
            if line.startswith('#'):
                t = int(line[1:])
                continue
            if not line:
                continue
            # value change: single char value + id, or b<val> <id>
            if line[0] in '01xzXZ':
                vid = line[1:]
                if vid in id2name:
                    name, w = id2name[vid]
                    trans[name].append((t, line[0]))
            elif line[0] == 'b' or line[0] == 'B':
                val, vid = line[1:].split()
                if vid in id2name:
                    name, w = id2name[vid]
                    trans[name].append((t, val))
    return trans

def main():
    vcd, out = sys.argv[1], sys.argv[2]
    trigger = "vercore_tb.u_dut.mul_start"
    arg_from = None
    n_cycles = 22
    title = "VerCore t_mul — mul instruction waveforms across RTL stages"
    args = sys.argv[3:]
    i = 0
    while i < len(args):
        if args[i] == '--trigger': trigger = args[i+1]; i += 2
        elif args[i] == '--from': arg_from = int(args[i+1]); i += 2
        elif args[i] == '--cycles': n_cycles = int(args[i+1]); i += 2
        elif args[i] == '--title': title = args[i+1]; i += 2
        else: i += 1

    wanted = [s for s, _ in SIGNALS]
    trans = load_vcd(vcd, set(wanted))

    # window: around first rising edge of trigger
    if arg_from is not None:
        t0 = arg_from * CYCLE_PS
    else:
        rises = [t for t, v in trans.get(trigger, []) if v == '1']
        t0 = (rises[0] - 4 * CYCLE_PS) if rises else 0
    t1 = t0 + n_cycles * CYCLE_PS

    n = len(SIGNALS)
    fig, axes = plt.subplots(n, 1, figsize=(13, 1.6 * n), dpi=110,
                             sharex=True)
    fig.patch.set_facecolor('#101418')
    hi, lo = 1.0, 0.0

    for ax, (path, label) in zip(axes, SIGNALS):
        ax.set_facecolor('#101418')
        tr = [(t, v) for t, v in trans.get(path, []) if t0 <= t <= t1]
        width = dict(SIGNALS and []).get(path)
        is_bus = any(v not in '01xzXZ' for _, v in trans.get(path, [])) \
                 or path.endswith('mul_a') or 'wd3' in path or 'result_q' in path
        if is_bus:
            # bus: draw value boxes at transitions
            prev_t, prev_v = t0, None
            for t, v in tr:
                if prev_v is not None and prev_v != v:
                    ax.hlines(y=0.5, xmin=(prev_t-t0)/1e3, xmax=(t-t0)/1e3,
                              color='#4fc3f7', lw=1.2)
                try:
                    txt = f"{int(v, 16):08x}" if not v.startswith('b') else \
                          f"{int(v, 2):x}"
                except ValueError:
                    txt = v
                ax.text((t-t0)/1e3 + 0.15, 0.5, txt, color='#e0e0e0',
                        fontsize=7, va='center', family='monospace')
                prev_t, prev_v = t, v
            ax.hlines(y=0.5, xmin=0, xmax=n_cycles, color='#333', lw=0.5)
        else:
            prev_t, prev_v = t0, '0'
            for t, v in tr:
                y = hi if v == '1' else lo
                ax.hlines(y=y, xmin=(prev_t-t0)/1e3, xmax=(t-t0)/1e3,
                          color='#81c784' if v == '1' else '#666', lw=1.3)
                prev_t, prev_v = t, v
            ax.hlines(y=lo, xmin=0, xmax=n_cycles, color='#666', lw=1.3)
        ax.set_ylim(-0.2, 1.3)
        ax.set_yticks([lo, hi], ['0', '1'], fontsize=7)
        ax.set_ylabel(label, color='#ddd', fontsize=8, rotation=0,
                      ha='right', va='center', labelpad=8)
        ax.tick_params(colors='#888')
        for s in ax.spines.values():
            s.set_color('#333')

    axes[0].set_title(title, color='w', fontsize=11)
    axes[-1].set_xlabel(f"time (cycles from {t0//CYCLE_PS}); 1 cycle = 10 ns",
                        color='#aaa', fontsize=8)
    axes[-1].set_xlim(0, n_cycles)
    axes[-1].set_xticks(range(0, n_cycles + 1, 2))
    fig.tight_layout(rect=(0.16, 0, 1, 1))
    fig.savefig(out, facecolor='#101418')
    plt.close(fig)
    print(f"wrote {out} (window cycles {t0//CYCLE_PS}..{t1//CYCLE_PS})")

if __name__ == '__main__':
    main()
