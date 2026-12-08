#!/usr/bin/env python3
"""Render per-metal-layer images of a finished design from its DEF.

DEF routing shapes are zero-thickness centerlines: `ROUTED/NEW Mx (x1 y1)
(x2 *)` means a horizontal wire at y1 (or vertical when x2 is `*`). We
resolve `*` against the shape's own first point (OpenROAD convention),
draw segments as lines with a visible width, and draw true rectangles
(via boxes, PDN straps) as filled patches.

Output: one PNG per metal layer + combined overview.

Usage: def_layer_images.py <file.def> <outdir>
"""
import re, sys, os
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
                elif prev:
                    ox, oy = prev[0], prev[1]
                else:
                    ox, oy = 0.0, 0.0
                r = ((ox + vals[0]) * scale, (oy + vals[1]) * scale,
                     (ox + vals[2]) * scale, (oy + vals[3]) * scale)
                (rects if not in_special else pdn_rects)[layer].append(r)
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
    return die, segs, rects

pdn_segs = defaultdict(list)
pdn_rects = defaultdict(list)

def render_layer(ax, lay, die, title):
    seg_list = segs[lay] + pdn_segs[lay]
    rect_list = rects[lay] + pdn_rects[lay]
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
    ax.autoscale_view()
    ax.set_xlim(die[0], die[2])
    ax.set_ylim(die[1], die[3])
    ax.set_aspect('equal')
    ax.set_facecolor('#101418')
    ax.set_title(title, color='w', fontsize=10)
    ax.tick_params(colors='#888', labelsize=7)
    for s in ax.spines.values():
        s.set_color('#444')

def main():
    path, outdir = sys.argv[1], sys.argv[2]
    os.makedirs(outdir, exist_ok=True)
    global die, segs, rects
    die, segs, rects = parse_def(path)
    print(f"die: {die[2]-die[0]:.1f} x {die[3]-die[1]:.1f} um")

    for lay in METALS:
        n_seg = len(segs[lay]) + len(pdn_segs[lay])
        n_rect = len(rects[lay]) + len(pdn_rects[lay])
        if n_seg == 0 and n_rect == 0:
            print(f"{lay}: no shapes, skipping")
            continue
        fig, ax = plt.subplots(figsize=(6, 6), dpi=110)
        render_layer(ax, lay, die,
                     f"vercore — metal {lay} ({n_seg} wires, {n_rect} rects)")
        fig.tight_layout()
        out = os.path.join(outdir, f"metal_{lay}.png")
        fig.savefig(out, facecolor='#101418')
        plt.close(fig)
        print(f"{lay}: {n_seg} segs, {n_rect} rects -> {out}")

    # combined overview
    fig, axes = plt.subplots(3, 3, figsize=(15, 15), dpi=100)
    for ax, lay in zip(axes.flat, METALS):
        ax.set_facecolor('#101418')
        render_layer(ax, lay, die, f"{lay}")
    fig.suptitle("vercore v2 — per-metal-layer routing (M1..M9)",
                 color='w', fontsize=13)
    fig.tight_layout(rect=(0, 0, 1, 0.97))
    out = os.path.join(outdir, "metal_all.png")
    fig.savefig(out, facecolor='#101418')
    plt.close(fig)
    print(f"grid -> {out}")

if __name__ == '__main__':
    main()
