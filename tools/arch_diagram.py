#!/usr/bin/env python3
"""arch_diagram.py - VerCore block diagram: pipeline stages + memory.

Style follows the Chipyard/BOOM pipeline figure (colored section
containers, pink storage boxes, gold execution units, thick lavender
data arrows, dashed red hazard arrows). All facts come from the RTL:

  - 5 in-order stages with pipeline registers IF/ID .. MEM/WB
  - async-read flop regfile (regfile.v), write-first bypass
  - forwarding network EX > MEM > WB into the ID operand mux (vercore.v)
  - load-use stall (id_stage.v:218), global mul stall (vercore.v:159),
    branch resolved in ID (redirect + discard of the fetched insn)
  - memory subsystem is cache_model.v, TB-side: 64 KiB byte-addressed
    RAM with combinational reads on both ic_* and dc_* ports -> the
    core is measured "ex-cache"

Usage (WSL, from repo root):
    python3 tools/arch_diagram.py rtl/images/vercore_pipeline.png
"""
import sys
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch

# palette sampled from the BOOM figure
C_CORE  = '#faf3d3'   # section bg (FrontEnd-like)
C_MEM   = '#a8e6f7'   # section bg (L2-like)
C_TB    = '#d8d8dc'   # verification strip
C_TAN   = '#d9d2a5'   # control boxes
C_PINK  = '#f2d7e5'   # storage (regfile / RAM)
C_GOLD  = '#e0a90f'   # execution units
C_ARROW = '#8c9df0'   # data arrows
C_HAZ   = '#c94f4f'   # hazard arrows (dashed)

BG = '#101418'

def box(ax, x, y, w, h, label, fc, fs=9, ec='k', lw=1.2, bold=False,
        zorder=3):
    ax.add_patch(FancyBboxPatch((x, y), w, h,
                 boxstyle='round,pad=0.15,rounding_size=0.3',
                 fc=fc, ec=ec, lw=lw, zorder=zorder))
    ax.text(x + w / 2, y + h / 2, label, ha='center', va='center',
            fontsize=fs, zorder=4, fontweight='bold' if bold else 'normal')

def arrow(ax, p1, p2, label='', fs=8, color=C_ARROW, lw=3.0, ls='-',
          conn=None, lab_dx=0, lab_dy=0.8, mut=18):
    kw = {}
    if conn:
        kw['connectionstyle'] = conn
    ax.add_patch(FancyArrowPatch(p1, p2, arrowstyle='-|>', color=color,
                 lw=lw, mutation_scale=mut, zorder=2, linestyle=ls, **kw))
    if label:
        mx, my = (p1[0] + p2[0]) / 2, (p1[1] + p2[1]) / 2
        ax.text(mx + lab_dx, my + lab_dy, label, ha='center', va='center',
                fontsize=fs, color='#222', zorder=5,
                bbox=dict(fc='white', alpha=0.75, ec='none', pad=0.5))

def main(out):
    fig, ax = plt.subplots(figsize=(16, 9.5), dpi=110)
    ax.set_xlim(0, 100)
    ax.set_ylim(0, 60)
    ax.axis('off')
    fig.patch.set_facecolor(BG)

    ax.text(50, 58.3, 'VerCore (RV32I+ZMMUL) — 5-stage in-order pipeline '
                      'and memory subsystem',
            ha='center', fontsize=15, color='w', fontweight='bold')

    # ---- section containers (below everything) ----
    box(ax, 1, 7, 78, 44, '', C_CORE, zorder=0)              # core
    box(ax, 82, 7, 17, 44, '', C_MEM, zorder=0)              # memory
    box(ax, 1, 0.8, 78, 5, '', C_TB, zorder=0)               # verification
    ax.text(2.5, 49.4, 'vercore — synthesizable core (rtl/)',
            fontsize=11, fontweight='bold', color='#333', zorder=5)
    ax.text(90.5, 49.4, 'memory (TB side)', fontsize=11,
            fontweight='bold', color='#333', ha='center', zorder=5)
    ax.text(2.5, 4.7, 'verification (tb/)', fontsize=9, fontweight='bold',
            color='#333', zorder=5)

    # ---- stages ----
    stages = [
        (4,  11, 'IF',  ['pc_q  (PC reg)', 'PC+4 adder'], C_TAN),
        (17, 12, 'ID',  ['decoder', 'rs1/rs2 read', 'imm gen',
                         'branch cmp', 'load-use detect'], C_TAN),
        (31, 11, 'EX',  ['ALU', 'u_mul  (ZMMUL)', 'fwd mux'], C_GOLD),
        (45, 10, 'MEM', ['addr / data', 'load capture'], C_TAN),
        (57, 11, 'WB',  ['wb mux', '(wb_sel)'], C_TAN),
    ]
    for x, w, name, units, ucolor in stages:
        box(ax, x, 14, w, 28, '', 'none', ec='#999', lw=1.0, zorder=1)
        ax.text(x + w / 2, 40.4, name, ha='center', fontsize=12,
                fontweight='bold', color='#333', zorder=5)
        for i, u in enumerate(units):
            yy = 37.5 - (i + 1) * 4.0
            box(ax, x + 0.8, yy, w - 1.6, 3.4, u, ucolor, fs=8)

    # ---- pipeline registers ----
    for x, lab in [(15.2, 'IF/ID'), (29.2, 'ID/EX'), (42.4, 'EX/MEM'),
                   (55.2, 'MEM/WB')]:
        box(ax, x, 26, 1.6, 6, '', '#555')
        ax.text(x + 0.8, 25.2, lab, ha='center', va='top', fontsize=7,
                color='#666', zorder=5)

    # ---- regfile (storage, pink) ----
    box(ax, 17, 9.0, 12, 4.2, 'regfile  32×32 flops, async read', C_PINK,
        fs=8)

    # ---- memory ----
    box(ax, 84, 22, 13, 18, '64 KiB RAM\nbyte-addressed\nasync reads\n'
        'byte writes', C_PINK, fs=9)
    ax.text(90.5, 19.8, 'cache_model.v\n(outside core → "ex-cache")',
            ha='center', fontsize=8, color='#222', zorder=5)

    # ---- verification boxes ----
    box(ax, 4, 1.5, 30, 3.6, 'Spike commit-log comparator\n(every rd write, '
        'cycle-exact)', '#ffffff', fs=8, ec='#666')
    box(ax, 40, 1.5, 26, 3.6, '$readmemh program image\n(byte hex → RAM)',
        '#ffffff', fs=8, ec='#666')

    # ---- data arrows (lavender) ----
    # fetch bypass: RAM top -> over the core -> down into IF
    ax.plot([84, 84, 10.5], [44, 48.5, 48.5], color=C_ARROW, lw=3.0,
            zorder=2, solid_capstyle='round')
    arrow(ax, (10.5, 48.5), (10.5, 42.4), '', conn='')
    ax.text(50, 49.0, 'fetch: ic_va → ic_din (async read)', ha='center',
            fontsize=8.5, color='#222', zorder=5,
            bbox=dict(fc='white', alpha=0.75, ec='none', pad=0.5))
    arrow(ax, (55.3, 27), (84, 27), 'load/store: dc_va / dc_d_in / '
          'dc_d_out / byte_en', conn='', lab_dx=-4, lab_dy=-1.5)
    arrow(ax, (23, 13.4), (23, 14.0), conn='', mut=10)       # regfile->ID
    ax.text(30.8, 11.6, 'rs1/rs2 async', fontsize=7.5, color='#222',
            ha='left', zorder=5)
    arrow(ax, (62.5, 14), (29.4, 11.1), 'rd write (sync, write-first)',
          conn='', lab_dx=13, lab_dy=-1.4)
    arrow(ax, (36.5, 16.5), (26.5, 16.5), 'forwarding EX > MEM > WB',
          conn='', lab_dx=4, lab_dy=-1.3)
    arrow(ax, (62.5, 14), (62.5, 5.4), 'wb_pc / wb_rd / wb_data / '
          'wb_reg_write', conn='', lab_dx=14.5, lab_dy=0.6, lw=2.2)
    arrow(ax, (66.2, 3.3), (90.5, 21.6), '$readmemh', conn='', lab_dx=-6.5,
          lab_dy=1.0, lw=2.2)

    # ---- hazard arrows (dashed red) ----
    arrow(ax, (23, 42.6), (12, 42.6), 'load_use_stall (hold PC, bubble)',
          color=C_HAZ, lw=1.6, ls='--', conn='', lab_dy=1.1, mut=12)
    arrow(ax, (36.5, 42.6), (36.5, 46.2), 'mul_stall (global, 2 cyc)',
          color=C_HAZ, lw=1.6, ls='--', conn='', lab_dx=9.8, lab_dy=0.4,
          mut=12)
    arrow(ax, (18.5, 45.6), (8.5, 47.4), 'branch redirect (ID)',
          color=C_HAZ, lw=1.6, ls='--', conn='', lab_dx=-6.0, lab_dy=-1.3,
          mut=12)

    ax.text(78.5, 7.8, '1 insn/cycle, in-order', fontsize=8.5, color='#555',
            ha='right', zorder=5)

    fig.tight_layout()
    fig.savefig(out, facecolor=BG)
    print(f'wrote {out}')

if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else 'rtl/images/vercore_pipeline.png')
