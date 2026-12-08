#!/usr/bin/env python3
"""Render per-metal-layer images of a finished design from its DEF.

Parses the DEF's SPECIALNETS + NETS sections, resolves '*' coordinate
inheritance (DEF spec: '*' = same coordinate slot as the previous shape of
the net), classifies shapes by layer, and renders one PNG per metal layer
plus a combined overview. Output: results/images/layers/

Usage: def_layer_images.py <file.def> <outdir>
"""
import re, sys, os
from collections import defaultdict

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle

def parse_def(path):
    die = (0, 0, 0, 0)
    scale = 1.0
    # layers[layer] = list of (x1, y1, x2, y2) in microns
    layers = defaultdict(list)
    pdn = defaultdict(list)   # special nets (VDD/VSS...)
    cur_net = None
    prev = None               # previous resolved shape (4-tuple) for '*'
    in_special = False

    tok_re = re.compile(r'\(\s*([*\d\-]+)\s+([*\d\-]+)\s*\)|(\S+)|;')

    with open(path, 'rb') as f:
        for raw in f:
            line = raw.decode('ascii', 'replace').strip()
            if line.startswith('UNITS DISTANCE MICRONS'):
                try:
                    scale = 1.0 / float(line.split()[-1])
                except ValueError:
                    scale = 0.001
            elif line.startswith('DIEAREA'):
                nums = [float(n) for n in re.findall(r'-?\d+', line)]
                die = (nums[0] * scale, nums[1] * scale,
                       nums[2] * scale, nums[3] * scale)
            elif line.startswith('SPECIALNETS'):
                in_special = True
            elif line.startswith('END SPECIALNETS'):
                in_special = False
            elif line.startswith('NETS'):
                in_special = False
            elif line.startswith('END NETS'):
                break
            elif not line or line.startswith('#'):
                continue

            # net declaration: "- name (pins) ..." resets prev
            if line.startswith('- ') and not line.startswith('- +'):
                body = line[2:]
                if '(' in body and ('USE' in body or 'NET' in body or 'TIE' in body
                                    or 'CAP' in body):
                    cur_net = body.split()[0]
                    prev = None
                    continue

            if 'ROUTED' not in line and 'NEW' not in line:
                continue
            # shape lines: "+ ROUTED M2 ( x y ) ( x y )" / "NEW M3 ... RECT (...)"
            m = re.search(r'\b(M[1-9]|V[0-9]|PAD)\b', line)
            if not m:
                continue
            layer = m.group(1)
            pts = re.findall(r'\(\s*([*\-]?\d+)\s+([*\-]?\d+)\s*\)', line)
            if len(pts) < 2:
                # RECT ( dx1 dy1 dx2 dy2 ) relative form (via boxes)
                rel = re.search(r'RECT\s*\(\s*([*\-]?\d+)\s+([*\-]?\d+)\s+([*\-]?\d+)\s+([*\-]?\d+)\s*\)', line)
                if rel:
                    vals = [0 if v == '*' else float(v) for v in rel.groups()]
                    # relative to last point of previous shape if any
                    ox, oy = (prev[0], prev[1]) if prev else (0, 0)
                    shape = (ox + vals[0], oy + vals[1], ox + vals[2], oy + vals[3])
                else:
                    continue
            else:
                vals = []
                ok = True
                for a, b in pts[:2]:
                    for v in (a, b):
                        if v == '*':
                            if prev is None:
                                ok = False
                                break
                            # '*' = same slot as previous shape: approximate by
                            # reusing previous shape's same-index value
                            vals.append(None)
                        else:
                            vals.append(float(v))
                if not ok:
                    continue
                if any(v is None for v in vals):
                    # fill Nones from prev shape slot-wise
                    vals = [vals[i] if vals[i] is not None else
                            (prev[i] if prev else 0.0) for i in range(4)]
                shape = tuple(vals)

            x1, y1, x2, y2 = shape
            if x1 > x2: x1, x2 = x2, x1
            if y1 > y2: y1, y2 = y2, y1
            shape = (x1 * scale, y1 * scale, x2 * scale, y2 * scale)
            prev = shape
            if in_special:
                pdn[layer].append(shape)
            else:
                layers[layer].append(shape)
    return die, layers, pdn, scale

METALS = ['M1', 'M2', 'M3', 'M4', 'M5', 'M6', 'M7', 'M8', 'M9']
COLORS = {
    'M1': '#4fc3f7', 'M2': '#81c784', 'M3': '#ffb74d', 'M4': '#e57373',
    'M5': '#ba68c8', 'M6': '#f06292', 'M7': '#4db6ac', 'M8': '#fff176',
    'M9': '#90a4ae',
}

def render_layer(ax, shapes, color, die, title, lw=0.6):
    for (x1, y1, x2, y2) in shapes:
        w, h = max(x2 - x1, 1e-4), max(y2 - y1, 1e-4)
        ax.add_patch(Rectangle((x1, y1), w, h, facecolor=color,
                               edgecolor='none', alpha=0.9))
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
    die, layers, pdn, scale = parse_def(path)
    print(f"die: {die[2]-die[0]:.1f} x {die[3]-die[1]:.1f} um; scale={scale}")

    # per-layer images
    for lay in METALS:
        shp = layers.get(lay, []) + pdn.get(lay, [])
        if not shp:
            print(f"{lay}: no shapes, skipping")
            continue
        fig, ax = plt.subplots(figsize=(6, 6), dpi=110)
        render_layer(ax, shp, COLORS[lay], die,
                     f"vercore — metal {lay} ({len(shp)} shapes)")
        fig.tight_layout()
        out = os.path.join(outdir, f"metal_{lay}.png")
        fig.savefig(out, facecolor='#101418')
        plt.close(fig)
        print(f"{lay}: {len(shp)} shapes -> {out}")

    # combined overview: all metals, distinct colors
    fig, ax = plt.subplots(figsize=(9, 9), dpi=110)
    for lay in METALS:
        shp = layers.get(lay, []) + pdn.get(lay, [])
        render_layer(ax, shp, COLORS[lay], die, '', lw=0.3)
    ax.set_title("vercore — all metal layers (M1 light-blue ... M9 gray)",
                 color='w', fontsize=11)
    fig.tight_layout()
    out = os.path.join(outdir, "metal_all.png")
    fig.savefig(out, facecolor='#101418')
    plt.close(fig)
    print(f"all -> {out}")

if __name__ == '__main__':
    main()
