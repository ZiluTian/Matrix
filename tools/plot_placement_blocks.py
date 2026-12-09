#!/usr/bin/env python3
"""Plot real placed cell boxes, grouped by retained RTL names and cell type.

Grouping rules come from ``designs/<profile>/placement_groups.json`` when it
exists, so a new design can describe its own logic groups without editing
this shared script. The built-in rules below are the fallback for profiles
that predate the JSON file.
"""
import argparse
import csv
from collections import defaultdict
import json
from pathlib import Path
import re

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.collections import PatchCollection
from matplotlib.patches import Rectangle


COLORS = ("#3b82f6", "#16a34a", "#f97316", "#a855f7", "#e11d48",
          "#0891b2", "#a16207", "#4f46e5", "#be123c", "#15803d")
PROFILES = {
    "counter": [("Counter state", r".*", r"DFF"),
                ("Increment, enable, and reset", r".*", r".*")],
    "rng": [("Generator state", r".*", r"DFF"),
            ("XOR / XNOR cells", r".*", r"XOR|XNOR"),
            ("Selection and other logic", r".*", r".*")],
    "vercore": [("Instruction fetch / PC", r"^pc_q", r".*"),
                ("Decode / IF→ID registers", r"_id_r", r".*"),
                ("ID→EX registers", r"_idex", r".*"),
                ("Execute multiplier", r"^u_mul[./]", r".*"),
                ("EX→MEM and MEM→WB registers", r"_exmem|_memwb", r".*"),
                ("Register file", r"^u_regfile[./]", r".*")],
    "warp4": [("Lane 0", r"lanes\[0\]", r".*"),
              ("Lane 1", r"lanes\[1\]", r".*"),
              ("Lane 2", r"lanes\[2\]", r".*"),
              ("Lane 3", r"lanes\[3\]", r".*"),
              ("Warp control", r"^u_warp[./]", r".*"),
              ("Scratchpad", r"^scratchpad", r".*")],
    "warp2x4": [("Warp 0", r"^warps\[0\]", r".*"),
                ("Warp 1", r"^warps\[1\]", r".*"),
                ("Scratchpad", r"^scratchpad", r".*"),
                ("Issue arbiter state", r"^prefer_warp1", r".*")],
    "bankedwarp": [("Warp 0 · core", r"^warps\[0\][./]u_warp", r".*"),
                   ("Warp 1 · core", r"^warps\[1\][./]u_warp", r".*"),
                   ("Coalescers", r"u_coalesce", r".*"),
                   ("Shared-memory banks", r"^banks\[", r".*"),
                   ("Issue arbiters", r"^arbitration\[", r".*")],
    "tpu": [(f"Named MAC cells · row {row}", rf"^rows\[{row}\]", r".*") for row in range(4)] +
           [("Input skew registers", r"^skew\[", r".*"),
            ("Controller state", r"^(beats_left|drain_count|busy_o|done_o|error_o)", r".*")],
}
EXCLUDED = {"CORE_SPACER", "CORE_WELLTAP"}
CLOCK = "Clock tree cells"
UNATTRIBUTED = "Other / unattributed logic"


def load_rules(profile):
    """Return (label, name regex, master regex) tuples for one profile."""
    repo = Path(__file__).resolve().parent.parent
    config = repo / "designs" / profile / "placement_groups.json"
    if config.is_file():
        data = json.loads(config.read_text(encoding="utf-8"))
        groups = data.get("groups")
        if not groups:
            raise ValueError(f"{config} has no 'groups' list")
        return [(group["label"], group["name"], group["master"])
                for group in groups]
    if profile in PROFILES:
        return PROFILES[profile]
    return []


def read_geometry(path, rules):
    boxes = defaultdict(list)
    areas = defaultdict(float)
    with path.open(encoding="utf-8") as rows:
        _, design = next(rows).rstrip("\n").split("\t")
        _, scale = next(rows).rstrip("\n").split("\t")
        dbu = int(scale)
        die = tuple(int(v) / dbu for v in next(rows).split()[1:])
        core = tuple(int(v) / dbu for v in next(rows).split()[1:])
        for row in rows:
            name, master, master_type, *coords = row.rstrip("\n").split("\t")
            name = name.replace("\\", "")  # OpenDB escapes array brackets.
            if master_type in EXCLUDED or master_type.startswith("ENDCAP"):
                continue
            if name.startswith(("clkbuf", "clkinv")):
                label = CLOCK
            else:
                label = next((label for label, match_name, match_master in rules
                              if match_name.search(name) and match_master.search(master)),
                             UNATTRIBUTED)
            x1, y1, x2, y2 = (int(v) / dbu for v in coords)
            width, height = x2 - x1, y2 - y1
            boxes[label].append(Rectangle((x1, y1), width, height))
            areas[label] += width * height
    if not boxes:
        raise ValueError(f"no placed logic cells in {path}")
    return design, die, core, boxes, areas


def write_csv(path, boxes, areas):
    with path.open("w", newline="", encoding="utf-8") as rows:
        writer = csv.writer(rows)
        writer.writerow(["group", "cells", "area_um2"])
        for label in boxes:
            writer.writerow([label, len(boxes[label]), f"{areas[label]:.4f}"])
        writer.writerow(["total_shown", sum(len(v) for v in boxes.values()),
                         f"{sum(areas.values()):.4f}"])


def render(profile, stage, source, output, csv_path=None, platform="ASAP7"):
    rules = [(label, re.compile(name), re.compile(master))
             for label, name, master in load_rules(profile)]
    design, die, core, boxes, areas = read_geometry(source, rules)
    colors = {label: COLORS[index % len(COLORS)]
              for index, (label, _, _) in enumerate(rules)}
    colors.update({CLOCK: "#64748b", UNATTRIBUTED: "#b1bbc9"})

    fig, (ax, legend) = plt.subplots(
        ncols=2, figsize=(11, 6.5), dpi=130,
        gridspec_kw={"width_ratios": [1.2, 1]}, layout="constrained",
    )
    fig.patch.set_facecolor("#f8fafc")
    ax.set_facecolor("#ffffff")
    for label in [UNATTRIBUTED, CLOCK, *(rule[0] for rule in rules)]:
        if label in boxes:
            ax.add_collection(PatchCollection(boxes[label], facecolor=colors[label],
                                              edgecolor="none"))
    x1, y1, x2, y2 = die
    cx1, cy1, cx2, cy2 = core
    ax.add_patch(Rectangle((cx1, cy1), cx2 - cx1, cy2 - cy1,
                           fill=False, edgecolor="#334155", linestyle="--", linewidth=1))
    ax.set(xlim=(x1, x2), ylim=(y1, y2), aspect="equal", xlabel="x (µm)", ylabel="y (µm)")
    ax.set_title(f"{x2-x1:.2f} × {y2-y1:.2f} µm die · dashed core boundary", fontsize=11)

    legend.axis("off")
    legend.text(0.02, 0.9, "Placed cell area by group", fontsize=13, weight="bold")
    legend.text(0.98, 0.84, "Cells       µm²", ha="right", color="#475569")
    visible = [label for label in colors if label in boxes]
    step = min(0.067, 0.56 / len(visible))
    for index, label in enumerate(visible):
        y = 0.78 - step * index
        legend.add_patch(Rectangle((0.02, y - 0.012), 0.035, 0.029,
                                   transform=legend.transAxes, color=colors[label]))
        legend.text(0.075, y, label, va="center", fontsize=10)
        legend.text(0.98, y, f"{len(boxes[label]):,}    {areas[label]:,.2f}",
                    va="center", ha="right", fontsize=10, family="monospace")
        print(f"{label}: {len(boxes[label])} cells, {areas[label]:.4f} µm²")
    legend.text(0.02, 0.15, f"Total shown: {sum(areas.values()):,.2f} µm²", weight="bold")
    legend.text(0.02, 0.09, "Sum of placed cell boxes; excludes filler, tap,\nand endcap cells.",
                fontsize=9, color="#475569")
    fig.suptitle(f"{design} · {platform} {stage} physical floorplan", fontsize=17, weight="bold")
    output.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(output)
    plt.close(fig)
    if csv_path is not None:
        csv_path.parent.mkdir(parents=True, exist_ok=True)
        write_csv(csv_path, boxes, areas)
        print(f"wrote {csv_path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("profile", help="design profile name under designs/")
    parser.add_argument("stage", choices=("pre-route", "post-route"))
    parser.add_argument("geometry", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--csv", type=Path,
                        help="also write per-group cell counts and areas as CSV")
    parser.add_argument("--platform", default="ASAP7", help="technology name shown in the title")
    args = parser.parse_args()
    render(args.profile, args.stage, args.geometry, args.output, args.csv, args.platform)


if __name__ == "__main__":
    main()
