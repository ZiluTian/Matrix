#!/usr/bin/env python3
"""Render per-metal-layer images of a finished design from its DEF.

DEF routing shapes are zero-thickness centerlines: `ROUTED/NEW Mx (x1 y1)
(x2 *)` means a horizontal wire at y1 (or vertical when x2 is `*`). We
resolve `*` against the shape's own first point (OpenROAD convention),
draw segments as lines with a visible width, and draw true rectangles
(PDN straps, inline cut rects) as filled patches.

Placed vias appear as `NEW M1 ( x y ) VIA12` (signal nets) or
`NEW M5 0 + SHAPE STRIPE ( x y ) via5_6_...` (PDN). The via span is
parsed from the via name (first two digit groups); each via is drawn on
*both* metal layers it spans. Full-die view shows them as faint dots
(via density is too high for individually-visible markers without
masking wires); each per-layer image carries an 8 x 8 um zoom inset
where individual via squares are readable. Counts are in the title.

Output: one PNG per metal layer + combined overview.

Usage: def_layer_images.py <file.def> <outdir> [--title DESIGN]
"""
import argparse
import re, os
from collections import defaultdict

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle
from matplotlib.collections import LineCollection

METALS = ['M1', 'M2', 'M3', 'M4', 'M5', 'M6', 'M7', 'M8', 'M9']
COLORS = {
    'M1': '#4fc3f7', 'M2': '#81c784', 'M3': '#ffb74d', 'M4': '#e57373',
    'M5': '#ba68c8', 'M6': '#f06292', 'M7': '#4db6ac', 'M8': '#fff176',
    'M9': '#90a4ae',
}

def parse_def(path):
    die = (0, 0, 0, 0)
    scale = 0.001
    segs = defaultdict(list)     # layer -> [(x1,y1,x2,y2) in um]  (centerlines)
    rects = defaultdict(list)    # layer -> [(x1,y1,x2,y2) in um]  (filled)
    vias = defaultdict(list)     # layer -> [(x,y) in um]  (placed via cuts)
    in_special = False
    in_routing = False           # only parse shapes inside SPECIALNETS/NETS

    with open(path, 'rb') as f:
        for raw in f:
            line = raw.decode('ascii', 'replace').strip()
            if line.startswith('UNITS DISTANCE MICRONS'):
                try: scale = 1.0 / float(line.split()[-1])
                except ValueError: scale = 0.001
            elif line.startswith('DIEAREA'):
                n = [float(x) for x in re.findall(r'-?\d+', line)]
                die = tuple(v * scale for v in n)
            elif line.startswith('SPECIALNETS'):
                in_special = True
                in_routing = True
            elif line.startswith('END SPECIALNETS'):
                in_special = False
            elif line.startswith('NETS'):
                in_special = False
                in_routing = True
            elif line.startswith('END NETS'):
                break
            elif not line or line.startswith('#'):
                continue
            if not in_routing:
                continue   # MACRO via definitions etc. — not real shapes

            m = re.search(r'\b(M[1-9]|V[0-9]|PAD)\b', line)
            if not m or ('ROUTED' not in line and 'NEW' not in line):
                continue
            layer = m.group(1)
            # true rectangles: RELATIVE form RECT ( dx1 dy1 dx2 dy2 ).
            # Origin = the point on this line if present (via-cut boxes),
            # else the previous shape's first point.
            rel = re.search(r'RECT\s*\(\s*([*\-]?[\d.]+)\s+([*\-]?[\d.]+)\s+'
                            r'([*\-]?[\d.]+)\s+([*\-]?[\d.]+)\s*\)', line)
            if rel:
                vals = [0.0 if v == '*' else float(v) for v in rel.groups()]
                pre = re.findall(r'\(\s*([*\-]?[\d.]+)\s+([*\-]?[\d.]+)\s*\)',
                                 line[:rel.start()])
                if pre:
                    ox = 0.0 if pre[-1][0] == '*' else float(pre[-1][0])
                    oy = 0.0 if pre[-1][1] == '*' else float(pre[-1][1])
                else:
                    ox, oy = 0.0, 0.0
                r = ((ox + vals[0]) * scale, (oy + vals[1]) * scale,
                     (ox + vals[2]) * scale, (oy + vals[3]) * scale)
                (rects if not in_special else pdn_rects)[layer].append(r)
                continue
            # placed via: last token after the coordinate pair is the via
            # name (signal: VIA12..VIA67; PDN: via5_6_... master name)
            vm = re.search(r'\(\s*([*\-]?[\d.]+)\s+([*\-]?[\d.]+)\s*\)\s*'
                           r'((?:VIA|via)[A-Za-z0-9_]*)\s*;?\s*$', line)
            if vm:
                # via span from the name: VIA12 -> M1-M2, via5_6_... -> M5-M6
                lm = re.match(r'(?:VIA|via)(\d)[-_]?(\d)', vm.group(3))
                if lm:
                    l1, l2 = int(lm.group(1)), int(lm.group(2))
                    if 1 <= l1 <= 9 and 1 <= l2 <= 9:
                        x = (0.0 if vm.group(1) == '*' else float(vm.group(1))) * scale
                        y = (0.0 if vm.group(2) == '*' else float(vm.group(2))) * scale
                        for lay in (f'M{l1}', f'M{l2}'):
                            vias[lay].append((x, y))
                        continue
            # centerline: two points, '*' resolves to the other coord of p1
            pts = re.findall(r'\(\s*([*0-9\-]+)\s+([*0-9\-]+)\s*\)', line)
            if len(pts) < 2:
                continue
            (a, b), (c, d) = pts[0], pts[1]
            a = 0.0 if a == '*' else float(a)
            b = 0.0 if b == '*' else float(b)
            c = a if c == '*' else float(c)
            d = b if d == '*' else float(d)
            seg = (a * scale, b * scale, c * scale, d * scale)
            (segs if not in_special else pdn_segs)[layer].append(seg)
    return die, segs, rects, vias

pdn_segs = defaultdict(list)
pdn_rects = defaultdict(list)

def render_layer(ax, lay, die, title, inset=False, dot=(0.8, 0.25)):
    seg_list = segs[lay] + pdn_segs[lay]
    rect_list = rects[lay] + pdn_rects[lay]
    via_list = vias[lay]
    color = COLORS.get(lay, '#cccccc')
    # One LineCollection: each segment drawn independently (no scribble
    # between unrelated segments)
    if seg_list:
        lc = LineCollection([[(x1, y1), (x2, y2)] for (x1, y1, x2, y2)
                             in seg_list],
                            colors=color, linewidths=0.5, alpha=0.9)
        ax.add_collection(lc)
    for (x1, y1, x2, y2) in rect_list:
        ax.add_patch(Rectangle((x1, y1), abs(x2 - x1), abs(y2 - y1),
                               facecolor=color, edgecolor='none',
                               alpha=0.85))
    if via_list:
        # full-die view: faint dots (via density is ~37/um^2 on M2; any
        # individually-visible marker would mask the wires). dot=(size,
        # alpha): the overview grid uses a stronger setting so the via
        # density field is actually visible at panel scale.
        ax.scatter([p[0] for p in via_list], [p[1] for p in via_list],
                   s=dot[0], marker='s', c='#eceff1', alpha=dot[1],
                   linewidths=0, zorder=4)
    ax.autoscale_view()
    ax.set_xlim(die[0], die[2])
    ax.set_ylim(die[1], die[3])
    ax.set_aspect('equal')
    ax.set_facecolor('#101418')
    ax.set_title(title, color='w', fontsize=10)
    ax.tick_params(colors='#888', labelsize=7)
    for s in ax.spines.values():
        s.set_color('#444')
    if inset:
        # 8 x 8 um zoom at die center: individual vias become readable
        x0 = (die[0] + die[2]) / 2 - 4.0
        y0 = (die[1] + die[3]) / 2 - 4.0
        x1, y1 = x0 + 8.0, y0 + 8.0
        def inside(x, y):
            return x0 <= x <= x1 and y0 <= y <= y1
        seg_w = [s for s in seg_list if inside(s[0], s[1]) or inside(s[2], s[3])]
        rect_w = [r for r in rect_list if inside(r[0], r[1])]
        via_w = [v for v in via_list if inside(v[0], v[1])]
        axins = ax.inset_axes([0.52, 0.52, 0.45, 0.45])
        if seg_w:
            axins.add_collection(LineCollection(
                [[(a, b), (c, d)] for (a, b, c, d) in seg_w],
                colors=color, linewidths=1.5, alpha=0.95))
        for (a, b, c, d) in rect_w:
            axins.add_patch(Rectangle((a, b), abs(c - a), abs(d - b),
                                      facecolor=color, edgecolor='none',
                                      alpha=0.9))
        if via_w:
            axins.scatter([p[0] for p in via_w], [p[1] for p in via_w],
                          s=14, marker='s', c='#ffffff', edgecolors='#333',
                          linewidths=0.3, alpha=0.95, zorder=5)
        axins.set_xlim(x0, x1)
        axins.set_ylim(y0, y1)
        axins.set_aspect('equal')
        axins.set_facecolor('#101418')
        axins.tick_params(colors='#888', labelsize=6)
        for s in axins.spines.values():
            s.set_color('#aaa')
        axins.set_title(f'8 x 8 um zoom ({len(via_w)} vias)',
                        color='#ccc', fontsize=7)
        try:
            ax.indicate_inset_zoom(axins, edgecolor='#888', linewidth=0.8)
        except Exception:
            pass

def main():
    parser = argparse.ArgumentParser(description="Render ASAP7 routing from a DEF")
    parser.add_argument("path", help="routed DEF")
    parser.add_argument("outdir", help="directory for the PNGs")
    parser.add_argument("--title", help="design label for another ASAP7 layout")
    args = parser.parse_args()
    path, outdir = args.path, args.outdir
    os.makedirs(outdir, exist_ok=True)
    global die, segs, rects, vias
    die, segs, rects, vias = parse_def(path)
    print(f"die: {die[2]-die[0]:.1f} x {die[3]-die[1]:.1f} um")

    for lay in METALS:
        n_seg = len(segs[lay]) + len(pdn_segs[lay])
        n_rect = len(rects[lay]) + len(pdn_rects[lay])
        n_via = len(vias[lay])
        if n_seg == 0 and n_rect == 0 and n_via == 0:
            print(f"{lay}: no shapes, skipping")
            continue
        fig, ax = plt.subplots(figsize=(6, 6), dpi=110)
        render_layer(ax, lay, die,
                     f"{args.title or 'ASAP7 design'} — metal {lay} ({n_seg} wires, {n_rect} rects, "
                     f"{n_via} vias)", inset=True, dot=(1.2, 0.3))
        fig.tight_layout()
        out = os.path.join(outdir, f"metal_{lay}.png")
        fig.savefig(out, facecolor='#101418')
        plt.close(fig)
        print(f"{lay}: {n_seg} segs, {n_rect} rects, {n_via} vias -> {out}")

    # combined overview: per-panel counts in the title, stronger via
    # dots so the placed-via density field is visible at panel scale
    fig, axes = plt.subplots(3, 3, figsize=(15, 15), dpi=100)
    n_inst = sum(len(vias[l]) for l in METALS) // 2   # each via on 2 layers
    for ax, lay in zip(axes.flat, METALS):
        ax.set_facecolor('#101418')
        n_seg = len(segs[lay]) + len(pdn_segs[lay])
        n_rect = len(rects[lay]) + len(pdn_rects[lay])
        n_via = len(vias[lay])
        render_layer(ax, lay, die,
                     f"{lay} — {n_seg} wires, {n_rect} rects, {n_via} vias",
                     dot=(2.2, 0.45))
    fig.suptitle(f"{args.title or 'ASAP7 design'} — per-metal-layer routing M1..M9; "
                 f"placed vias ({n_inst:,} instances) as faint dots",
                 color='w', fontsize=13)
    fig.tight_layout(rect=(0, 0, 1, 0.97))
    out = os.path.join(outdir, "metal_all.png")
    fig.savefig(out, facecolor='#101418')
    plt.close(fig)
    print(f"grid -> {out}")

if __name__ == '__main__':
    main()
