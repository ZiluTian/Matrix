#!/usr/bin/env python3
"""Render a stage-colored floorplan from the DEF COMPONENTS section.

Classifies placed instances by RTL naming (pipeline-register suffixes and
module prefixes) and draws each category in its own color, with a legend
and centroid labels, so the image shows "which components are IF/ID/EX/
MEM/WB". Unattributable Yosys-named combinational cells are shown grey.

Usage: floorplan_stages.py <file.def> <out.png>
"""
import re, sys
from collections import defaultdict

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

SCALE = 0.001  # DEF units -> um (UNITS DISTANCE MICRONS 1000)

CATEGORIES = [
    # (label, color, matcher)
    ("IF  (pc_q, fetch)",        "#4fc3f7", lambda n: n.startswith("pc_q")),
    ("ID  (*_id_r)",             "#81c784", lambda n: "_id_r" in n),
    ("ID/EX pipe (*_idex)",      "#ffd54f", lambda n: n.endswith("_idex") or "_idex[" in n),
    ("EX  multiplier (u_mul)",   "#e57373", lambda n: n.startswith("u_mul.")),
    ("EX/MEM pipe (*_exmem)",    "#ba68c8", lambda n: "_exmem" in n),
    ("MEM/WB pipe (*_memwb)",    "#f06292", lambda n: "_memwb" in n),
    ("regfile (u_regfile)",      "#4db6ac", lambda n: n.startswith("u_regfile.")),
    ("clock tree (clkbuf)",      "#90a4ae", lambda n: n.startswith("clkbuf") or n.startswith("clkinv")),
    ("comb logic (unattrib.)",   "#555f66", lambda n: True),
]

def classify(name):
    for label, color, m in CATEGORIES:
        if m(name):
            return label
    return "comb logic (unattrib.)"

def parse_components(path):
    pts = defaultdict(list)   # label -> [(x, y)]
    die = (0, 0, 0, 0)
    with open(path, 'rb') as f:
        in_comp = False
        for raw in f:
            line = raw.decode('ascii', 'replace').strip()
            if line.startswith('DIEAREA'):
                n = [float(x) for x in re.findall(r'-?\d+', line)]
                die = tuple(v * SCALE for v in n)
            elif line.startswith('COMPONENTS'):
                in_comp = True
            elif line.startswith('END COMPONENTS'):
                break
            elif in_comp and line.startswith('- '):
                p = line.split()
                if len(p) >= 2 and 'PLACED' in line:
                    name = p[1]
                    if name.startswith(('FILLER', 'DECAP', 'TAP', 'TIE',
                                        'FOSSIL', 'BOUND')):
                        continue
                    try:
                        i = p.index('PLACED')
                        x = float(p[i + 2]) * SCALE   # PLACED ( x y ) orient
                        y = float(p[i + 3]) * SCALE
                    except (ValueError, IndexError):
                        continue
                    pts[classify(name)].append((x, y))
    return die, pts

def main():
    path, out = sys.argv[1], sys.argv[2]
    die, pts = parse_components(path)
    total = sum(len(v) for v in pts.values())
    print(f"total placed (non-filler): {total}")

    fig, ax = plt.subplots(figsize=(11, 11), dpi=110)
    fig.patch.set_facecolor('#101418')
    ax.set_facecolor('#101418')
    handles = []
    for label, color, _ in CATEGORIES:
        if label not in pts:
            continue
        xs = [x for x, _ in pts[label]]
        ys = [y for _, y in pts[label]]
        ax.scatter(xs, ys, s=1.2, c=color, alpha=0.8, label=f"{label}  ({len(xs)})")
        handles.append((label, color))
        # centroid label
        cx, cy = sum(xs) / len(xs), sum(ys) / len(ys)
        ax.annotate(label.split('(')[0].strip(), (cx, cy), color=color,
                    fontsize=9, fontweight='bold', ha='center',
                    bbox=dict(boxstyle='round,pad=0.2', fc='#101418',
                              ec=color, alpha=0.85))
    ax.add_patch(plt.Rectangle((die[0], die[1]), die[2] - die[0],
                               die[3] - die[1], fill=False, ec='#888',
                               lw=1.2))
    ax.set_xlim(die[0], die[2])
    ax.set_ylim(die[1], die[3])
    ax.set_aspect('equal')
    ax.set_title("vercore v2 floorplan — instances colored by pipeline stage "
                 "(68.2 x 68.2 um die)", color='w', fontsize=11)
    ax.tick_params(colors='#888', labelsize=7)
    leg = ax.legend(loc='upper left', bbox_to_anchor=(1.01, 1.0),
                    facecolor='#101418', labelcolor='#ddd', fontsize=8,
                    framealpha=0.9)
    for s in ax.spines.values():
        s.set_color('#444')
    fig.tight_layout()
    fig.savefig(out, facecolor='#101418', bbox_inches='tight')
    plt.close(fig)
    print(f"wrote {out}")

if __name__ == '__main__':
    main()
