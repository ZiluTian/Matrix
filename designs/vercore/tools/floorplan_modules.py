#!/usr/bin/env python3
"""Module-level ("soft core") floorplan of VerCore from a HIERARCHICAL synth
netlist (tools/synth_hier.sh — same ASAP7 libs/abc script as the ORFS flow,
but without flatten, so every cell stays inside its RTL module).

Each RTL module's cells are counted, each cell type's area is looked up in
the ASAP7 cell LEFs (MACRO/SIZE), and the modules are drawn as rectangles
sized by real area in a pipeline layout:

    IF -> ID -> EX (ALU + multiplier) -> MEM -> WB,  with the 32x32
    register file below and the top-level (vercore.v: PC, ID/EX / EX/MEM /
    MEM-WB pipeline registers, hazard & forwarding control) as the
    enclosing frame.

Usage: floorplan_modules.py <vercore_hier.v> <asap7_lef_dir> <out.png>
"""
import re, sys, os, glob
from collections import defaultdict, Counter

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch

# ---------------------------------------------------------------- LEF areas
def parse_lef_areas(lef_dir):
    areas = {}
    for path in glob.glob(os.path.join(lef_dir, '*.lef')):
        cur = None
        with open(path, 'rb') as f:
            for raw in f:
                line = raw.decode('ascii', 'replace').strip()
                if line.startswith('MACRO '):
                    cur = line.split()[1]
                elif line.startswith('SIZE ') and cur:
                    m = re.match(r'SIZE\s+([\d.]+)\s+BY\s+([\d.]+)', line)
                    if m:
                        areas[cur] = float(m.group(1)) * float(m.group(2))
                    cur = None
                elif line.startswith('END '):
                    cur = None
    return areas

# ------------------------------------------------------- hier netlist parse
CELL_RE = re.compile(r'^\s{2}(\S+_ASAP7\S*)\s+(\\\S+|\S+)\s*\($')
MOD_RE = re.compile(r'^module\s+(\w+)\s*[;(]')

def parse_hier_netlist(path):
    """module name -> [(cell_type, instance_name), ...]"""
    mods = defaultdict(list)
    cur = None
    with open(path, 'rb') as f:
        for raw in f:
            line = raw.decode('ascii', 'replace').rstrip()
            m = MOD_RE.match(line)
            if m:
                cur = m.group(1)
                continue
            if line.startswith('endmodule'):
                cur = None
                continue
            if cur is None:
                continue
            cm = CELL_RE.match(line)
            if cm:
                mods[cur].append((cm.group(1), cm.group(2).lstrip('\\')))
    return mods

MOD2BLOCK = {
    'if_stage': 'IF', 'id_stage': 'ID', 'ex_stage': 'EX-ALU', 'rv32_alu': 'EX-ALU',
    'riscv_zmmul_mul': 'EX-MUL', 'mem_stage': 'MEM', 'wb_stage': 'WB',
    'regfile': 'REGFILE', 'vercore': 'TOP',
}

# ------------------------------------------------------------------- figure
MODULES = [
    ('IF',      '#4fc3f7'),
    ('ID',      '#81c784'),
    ('EX-ALU',  '#e57373'),
    ('EX-MUL',  '#ef5350'),
    ('MEM',     '#f06292'),
    ('WB',      '#4db6ac'),
    ('REGFILE', '#26a69a'),
    ('TOP',     '#90a4ae'),
]

def main():
    netlist, lef_dir, out = sys.argv[1], sys.argv[2], sys.argv[3]
    areas = parse_lef_areas(lef_dir)
    mods = parse_hier_netlist(netlist)
    print(f"modules: {', '.join(f'{m}({len(c)})' for m, c in mods.items())}")

    cnt = Counter()
    area = defaultdict(float)
    missing = Counter()
    for mod, cells in mods.items():
        block = MOD2BLOCK.get(mod, 'TOP')
        for ctype, inst in cells:
            cnt[block] += 1
            a = areas.get(ctype)
            if a is None:
                missing[ctype] += 1
                a = 0.044
            area[block] += a
    total_area = sum(area.values())
    total_cells = sum(cnt.values())
    print(f"total: {total_cells} cells, {total_area:.1f} um^2 "
          f"(missing types: {sum(missing.values())})")
    for key, _ in MODULES:
        if cnt[key]:
            print(f"  {key:8s} {cnt[key]:6d} cells  {area[key]:8.1f} um^2 "
                  f"({100*area[key]/total_area:4.1f}%)")

    # ---- layout: pipeline chain, widths ~ sqrt(area)
    order = ['IF', 'ID', 'EX-ALU', 'EX-MUL', 'MEM', 'WB']
    def w(key):
        a = area.get(key, 0.0)
        return max(0.6, 8.4 * (a / total_area) ** 0.5)
    fig, ax = plt.subplots(figsize=(15, 8.5), dpi=110)
    fig.patch.set_facecolor('#101418')
    ax.set_facecolor('#101418')
    span = sum(w(k) for k in order) + 0.3 * (len(order) - 1)
    ax.set_xlim(0, span + 2.0)
    ax.set_ylim(0, 10)
    ax.axis('off')

    x = 1.0
    centers = {}
    H = 3.0
    Y = 4.2
    color_of = {k: c for k, c in MODULES}
    for key in order:
        ww = w(key)
        ax.add_patch(FancyBboxPatch((x, Y), ww, H,
                     boxstyle='round,pad=0.06', fc=color_of[key],
                     ec='#101418', alpha=0.92))
        ax.text(x + ww / 2, Y + H / 2 + 0.62, key.replace('-', ' '),
                ha='center', va='center', color='#101418', fontsize=9.5,
                fontweight='bold')
        ax.text(x + ww / 2, Y + H / 2 - 0.55,
                f"{cnt[key]} cells\n{area[key]:.0f} um$^2$\n"
                f"({100*area[key]/total_area:.1f}%)",
                ha='center', va='center', color='#101418', fontsize=7.5)
        centers[key] = x + ww / 2
        x += ww + 0.3

    for i in range(len(order) - 1):
        a, b = order[i], order[i + 1]
        ax.add_patch(FancyArrowPatch(
            (centers[a] + w(a) / 2 + 0.02, Y + H / 2),
            (centers[b] - w(b) / 2 - 0.02, Y + H / 2),
            arrowstyle='-|>', mutation_scale=14, color='#cccccc', lw=1.4))

    # regfile block below ID..EX
    rf_x = centers['ID'] - w('ID') / 2 - 0.3
    rf_w = centers['EX-MUL'] + w('EX-MUL') / 2 - rf_x
    ax.add_patch(FancyBboxPatch((rf_x, 0.7), rf_w, 1.9,
                 boxstyle='round,pad=0.06', fc='#26a69a', ec='#101418',
                 alpha=0.92))
    ax.text(rf_x + rf_w / 2, 1.65,
            f"regfile 32x32  —  {cnt['REGFILE']} cells, "
            f"{area['REGFILE']:.0f} um$^2$ "
            f"({100*area['REGFILE']/total_area:.1f}%)",
            ha='center', va='center', color='#101418', fontsize=9,
            fontweight='bold')
    ax.add_patch(FancyArrowPatch((centers['ID'], Y - 0.05),
                                 (centers['ID'], 2.65),
                                 arrowstyle='-|>', mutation_scale=12,
                                 color='#26a69a', lw=1.3))
    ax.text(centers['ID'] + 0.15, 3.3, 'rs1/rs2 read',
            color='#26a69a', fontsize=7.5, ha='left')
    ax.add_patch(FancyArrowPatch((centers['WB'], Y - 0.05),
                                 (rf_x + rf_w - 0.5, 2.65),
                                 arrowstyle='-|>', mutation_scale=12,
                                 color='#26a69a', lw=1.3,
                                 connectionstyle='arc3,rad=0.25'))
    ax.text(centers['WB'] - 0.6, 3.1, 'wd3 write',
            color='#26a69a', fontsize=7.5, ha='right')

    # multiplier result feedback
    ax.add_patch(FancyArrowPatch((centers['EX-MUL'], Y + H + 0.05),
                                 (centers['WB'], Y + H + 0.05),
                                 arrowstyle='-|>', mutation_scale=12,
                                 color='#ef5350', lw=1.3,
                                 connectionstyle='arc3,rad=-0.18'))
    ax.text((centers['EX-MUL'] + centers['WB']) / 2, Y + H + 1.15,
            'mul result — 2-cycle handshake (mul_start -> valid_q -> '
            'mul_out_valid), pipeline stalls while pending',
            color='#ef5350', fontsize=7.5, ha='center')

    # top-level frame
    top_cells = cnt['TOP']
    top_area = area['TOP']
    fx0 = centers['IF'] - w('IF') / 2 - 0.35
    fx1 = centers['WB'] + w('WB') / 2 + 0.35
    ax.add_patch(plt.Rectangle((fx0, 0.35), fx1 - fx0, 9.0, fill=False,
                 ec='#90a4ae', lw=1.6, linestyle='--'))
    ax.text((fx0 + fx1) / 2, 9.05,
            f"top (vercore.v): {top_cells} cells, {top_area:.0f} um$^2$ "
            f"({100*top_area/total_area:.1f}%) — PC & pc+4 adder, ID/EX / "
            f"EX/MEM / MEM-WB pipeline registers, hazard/stall control, "
            f"operand forwarding muxes",
            ha='center', color='#90a4ae', fontsize=8.5)

    ax.set_title(
        'VerCore — module-level floorplan (soft-core view)\n'
        'areas = hierarchy-preserving synthesis (tools/synth_hier.sh, same '
        'ASAP7 libs as the flow) x ASAP7 LEF cell sizes',
        color='w', fontsize=11)
    fig.tight_layout()
    fig.savefig(out, facecolor='#101418')
    plt.close(fig)
    print(f"wrote {out}")

if __name__ == '__main__':
    main()
