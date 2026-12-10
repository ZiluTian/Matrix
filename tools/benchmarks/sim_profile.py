#!/usr/bin/env python3
"""Profile a warp-tile simulation from its VCD waveform.

The three GPU testbenches can dump a compact waveform: warp4 and warp2x4
with `+simt_vcd=<path>`, bankedwarp with `+memory_vcd=<path>`. The trace
carries one sample per simulation signal — program counter, the instruction
in the core's instruction register, the active-lane mask, per-lane register
writes (warp4), fetch stalls and execution grants (warp2x4), and memory
grants, bank masks, and pending lanes (bankedwarp).

This tool samples that waveform on every rising clock edge and reports, per
warp:

* cycles per executed instruction and per fetched PC, disassembled with
  tools/benchmarks/warp_asm.py,
* lane utilization (how many of the four lanes were active, and which
  lanes committed register writes),
* warp2x4: fetch-stall cycles, execution-grant arbitration, and the
  branch-split state timeline (NO_SPLIT / TAKEN_PATH / FALLTHROUGH_PATH),
* bankedwarp: compute/load/store grant counts, bank-mask and row usage,
  and pending-lane stall cycles.

With `--log` it also reads the testbench log: the `$finish` timestamp gives
an independent cycle count to cross-check the waveform, `rom` rows are
disassembled per scenario, and the PASS line is echoed.

Usage:
  sim_profile.py TRACE.vcd [--log LOG] [--json] [--top N]

Only the Python standard library is used; instruction disassembly comes
from tools/benchmarks/warp_asm.py, which is verified against the testbench encodings.
"""
import argparse
import json
import re
import sys
from collections import Counter

try:
    import warp_asm
except ImportError:  # allow running from outside tools/
    sys.path.insert(0, __import__("os").path.dirname(__import__("os").path
                                               .abspath(__file__)))
    import warp_asm

CLOCK_PERIOD_PS = 10000  # every warp testbench toggles its clock every 5 ns

TILES = {
    "warp4_tb": "warp4",
    "dual_warp_tb": "warp2x4",
    "banked_warp_tb": "bankedwarp",
}
# Branch/join exist only where the core was built with ENABLE_DIVERGENCE=1.
ASM_TARGET = {"warp4": "warp4", "warp2x4": "all", "bankedwarp": "all"}
SPLIT_NAMES = {0: "NO_SPLIT", 1: "TAKEN_PATH", 2: "FALLTHROUGH_PATH"}

VAR_LINE = re.compile(r"^\$var\s+\w+\s+(\d+)\s+(\S+)\s+(\S+)")
TIMESTAMP = re.compile(r"^#(\d+)")
VALUE_VEC = re.compile(r"^([bB][01xXzZ]+)\s+(\S+)$")   # b1010 !
VALUE_SCALAR = re.compile(r"^([01xXzZ])(\S+)$")        # 1#  (no space)


def parse_vcd(path):
    """Return (tile, snapshots, end_time_ps).

    A snapshot is the settled signal state right after a rising clock
    edge: one per simulated cycle, keyed by signal name with integer
    values (None for x/z/b).
    """
    ids = {}          # VCD id -> signal name
    state = {}        # signal name -> int or None
    snapshots = []
    tile = None
    clock_before = None
    time_ps = 0
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            m = TIMESTAMP.match(line)
            if m:
                time_ps = int(m.group(1))
                clock_before = state.get("clock")
                continue
            if line.startswith("$scope"):
                parts = line.split()
                if len(parts) > 2 and parts[2] in TILES:
                    tile = TILES[parts[2]]
                continue
            m = VAR_LINE.match(line)
            if m:
                ids[m.group(2)] = m.group(3)
                continue
            if line.startswith("$"):
                continue
            m = VALUE_VEC.match(line) or VALUE_SCALAR.match(line)
            if not m:
                continue
            raw, vid = m.group(1), m.group(2)
            name = ids.get(vid)
            if name is None:
                continue
            digits = raw[1:] if raw[0] in "bB" else raw
            state[name] = None if any(c in "xXzZ" for c in digits) \
                else int(digits, 2)
            if name == "clock" and clock_before != 1 and state["clock"] == 1:
                snapshots.append((time_ps, dict(state)))
    return tile, snapshots, time_ps


def popcount(v):
    return bin(v).count("1")


def disasm_text(word, target):
    if word == 0:
        return "(no instruction yet — reset or idle)"
    try:
        name, ops = warp_asm.disasm_word(word, target)
    except ValueError as e:
        return f"<illegal: {e}>"
    return f"{name} {ops}".strip()


def hist_report(counter, target, top, indent="  ", words=False):
    """Render a Counter of instruction words (words=True) or PC addresses."""
    lines = []
    total = sum(counter.values())
    for key, count in counter.most_common(top):
        if words:
            lines.append(f"{indent}{key:08x}  {count:6d} cycles  "
                         f"{disasm_text(key, target)}")
        else:
            lines.append(f"{indent}{key:08x}  {count:6d} cycles")
    if len(counter) > top:
        lines.append(f"{indent}... {len(counter) - top} more entries "
                     f"({total} samples total)")
    return lines


def profile_warp4(snaps, target):
    out = {}
    instr = Counter()
    pcs = Counter()
    mask_cycles = 0
    mask_sum = 0
    lane_active = Counter()
    lane_writes = Counter()
    add_exec = 0
    for _, s in snaps:
        if s.get("instruction") is not None:
            instr[s["instruction"]] += 1
        if s.get("pc") is not None:
            pcs[s["pc"]] += 1
        mask = s.get("active_mask")
        if mask is not None and mask != 0:
            mask_cycles += 1
            mask_sum += popcount(mask)
            for lane in range(4):
                if mask >> lane & 1:
                    lane_active[lane] += 1
        wr = s.get("lane_write")
        if wr:
            for lane in range(4):
                if wr >> lane & 1:
                    lane_writes[lane] += 1
        if s.get("add_execute") == 1:
            add_exec += 1
    out["instructions"] = instr
    out["pcs"] = pcs
    out["mask_active_cycles"] = mask_cycles
    out["mask_sum"] = mask_sum
    out["lane_active"] = lane_active
    out["lane_writes"] = lane_writes
    out["add_execute_cycles"] = add_exec
    return out


def profile_warp2x4(snaps):
    out = {"warps": [{}, {}]}
    grants = Counter()
    faults = 0
    for _, s in snaps:
        g = s.get("execute_grant")
        if g is not None:
            grants[g] += 1
        f = s.get("faults")
        if f:
            faults += 1
        wait = s.get("fetch_wait") or 0
        for w in (0, 1):
            rec = out["warps"][w]
            pc = s.get(f"warp{w}_pc")
            ins = s.get(f"warp{w}_instruction")
            if pc is not None:
                rec.setdefault("pcs", Counter())[pc] += 1
            if ins is not None:
                rec.setdefault("instructions", Counter())[ins] += 1
            mask = s.get(f"warp{w}_mask")
            if mask is not None and mask != 0:
                rec["mask_active_cycles"] = rec.get("mask_active_cycles", 0) + 1
                rec["mask_sum"] = rec.get("mask_sum", 0) + popcount(mask)
                for lane in range(4):
                    if mask >> lane & 1:
                        rec.setdefault("lane_active", Counter())[lane] += 1
            split = s.get(f"warp{w}_split")
            if split is not None:
                rec.setdefault("split", Counter())[split] += 1
            if wait >> w & 1:
                rec["stall_cycles"] = rec.get("stall_cycles", 0) + 1
    out["grants"] = grants
    out["faults_cycles"] = faults
    return out


def profile_bankedwarp(snaps):
    out = {"warps": [{}, {}]}
    grants = {"compute": Counter(), "load": Counter(), "store": Counter()}
    bank_masks = {"load": Counter(), "store": Counter()}
    rows = {"read": Counter(), "write": Counter()}
    faults = 0
    for _, s in snaps:
        for kind in grants:
            g = s.get(f"{kind}_grant")
            if g is not None:
                grants[kind][g] += 1
        for kind in bank_masks:
            m = s.get(f"{kind}_bank_mask")
            if m:
                bank_masks[kind][m] += 1
        rr = s.get("read_row")
        if rr is not None:
            rows["read"][rr] += 1
        wr = s.get("write_row")
        if wr is not None:
            rows["write"][wr] += 1
        f = s.get("faults")
        if f:
            faults += 1
        for w in (0, 1):
            rec = out["warps"][w]
            pc = s.get(f"warp{w}_pc")
            if pc is not None:
                rec.setdefault("pcs", Counter())[pc] += 1
            pend = s.get(f"warp{w}_pending")
            if pend:
                rec["pending_cycles"] = rec.get("pending_cycles", 0) + 1
                for lane in range(4):
                    if pend >> lane & 1:
                        rec.setdefault("lane_pending", Counter())[lane] += 1
    out["grants"] = grants
    out["bank_masks"] = bank_masks
    out["rows"] = rows
    out["faults_cycles"] = faults
    return out


def parse_log(path, tile):
    """Pull scenario programs, the PASS line, and the $finish timestamp."""
    rom = {}   # (scenario, warp) -> list of (pc, word)
    finish_ps = None
    pass_line = None
    results = Counter()
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.rstrip("\n")
            m = re.match(r"^rom (\S+) ([01]) ([0-9a-f]{8}) ([0-9a-f]{8})$", line)
            if m:
                rom.setdefault((m.group(1), int(m.group(2))), []).append(
                    (int(m.group(3), 16), int(m.group(4), 16)))
                continue
            m = re.search(r"\$finish called at (\d+)", line)
            if m:
                finish_ps = int(m.group(1))
                continue
            if f"{tile}: PASS" in line:
                pass_line = line.strip()
            if line.startswith("vector mask="):
                results["vector lane outputs"] += 1
            elif line.startswith("branch case="):
                results["branch lane outputs"] += 1
    return rom, finish_ps, pass_line, results


def render_report(tile, snaps, end_ps, profile, rom, finish_ps, pass_line,
                  results, top):
    target = ASM_TARGET[tile]
    lines = [f"sim_profile: {tile} trace", f"  trace ends at {end_ps} ps, "
             f"{len(snaps)} clock cycles sampled"]
    if finish_ps is not None:
        expected = finish_ps // CLOCK_PERIOD_PS
        note = "" if expected == len(snaps) else \
            f"  (log implies {expected} cycles — MISMATCH)"
        lines.append(f"  log $finish at {finish_ps} ps{note}")
    if pass_line:
        lines.append(f"  {pass_line}")
    lines.append("")

    if rom:
        lines.append("Programs (from the log's rom rows):")
        for (scenario, warp), rows in sorted(rom.items()):
            lines.append(f"  scenario {scenario}, warp {warp}:")
            for pc, word in sorted(rows):
                lines.append(f"    {pc:08x}  {word:08x}  "
                             f"{disasm_text(word, target)}")
        lines.append("")

    if tile == "warp4":
        lines.append(f"Cycles per executed instruction "
                     f"({len(profile['instructions'])} unique words):")
        lines += hist_report(profile["instructions"], target, top, words=True)
        lines.append("")
        lines.append("Cycles per fetched PC:")
        lines += hist_report(profile["pcs"], target, top)
        lines.append("")
        if profile["mask_active_cycles"]:
            avg = profile["mask_sum"] / profile["mask_active_cycles"]
            lines.append(f"Lane utilization: mask_q nonzero in "
                         f"{profile['mask_active_cycles']} of {len(snaps)} "
                         f"cycles, average {avg:.2f} of 4 lanes active "
                         "(the mask holds between instructions)")
            for lane in range(4):
                lines.append(f"  lane {lane}: active in "
                             f"{profile['lane_active'].get(lane, 0)} cycles, "
                             f"wrote x4 in {profile['lane_writes'].get(lane, 0)}")
        else:
            lines.append("Lane utilization: no cycle had a nonzero mask")
        lines.append(f"add_execute marker cycles: "
                     f"{profile['add_execute_cycles']}")
    elif tile == "warp2x4":
        for w, rec in enumerate(profile["warps"]):
            lines.append(f"Warp {w}:")
            if rec.get("instructions"):
                lines.append("  cycles per executed instruction:")
                lines += hist_report(rec["instructions"], target, top, "    ",
                                     words=True)
            if rec.get("pcs"):
                lines.append("  cycles per fetched PC:")
                lines += hist_report(rec["pcs"], target, top, "    ")
            if rec.get("mask_active_cycles"):
                avg = rec["mask_sum"] / rec["mask_active_cycles"]
                lines.append(f"  lane utilization: nonzero mask in "
                             f"{rec['mask_active_cycles']} of {len(snaps)} "
                             f"cycles, average {avg:.2f} of 4 lanes")
            lines.append(f"  fetch-stall cycles: {rec.get('stall_cycles', 0)}")
            if rec.get("split"):
                states = ", ".join(
                    f"{SPLIT_NAMES.get(k, k)}={v}"
                    for k, v in sorted(rec["split"].items()))
                lines.append(f"  split-state cycles: {states}")
            lines.append("")
        lines.append("Execution-grant arbitration (issue bus):")
        for g, count in sorted(profile["grants"].items()):
            who = {0: "idle", 1: "warp 0", 2: "warp 1",
                   3: "BOTH (illegal)"}.get(g, str(g))
            lines.append(f"  0b{g:02b} ({who}): {count} cycles")
        lines.append(f"Cycles with a fault asserted: {profile['faults_cycles']}")
    else:  # bankedwarp
        for w, rec in enumerate(profile["warps"]):
            lines.append(f"Warp {w}:")
            if rec.get("pcs"):
                lines.append("  cycles per fetched PC:")
                lines += hist_report(rec["pcs"], target, top, "    ")
            lines.append(f"  pending (memory-stall) cycles: "
                         f"{rec.get('pending_cycles', 0)}")
            if rec.get("lane_pending"):
                per_lane = ", ".join(
                    f"lane {l}: {c}" for l, c in sorted(rec["lane_pending"].items()))
                lines.append(f"  per-lane pending cycles: {per_lane}")
            lines.append("")
        for kind in ("compute", "load", "store"):
            lines.append(f"{kind.capitalize()} grants:")
            for g, count in sorted(profile["grants"][kind].items()):
                who = {0: "idle", 1: "warp 0", 2: "warp 1",
                       3: "BOTH (illegal)"}.get(g, str(g))
                lines.append(f"  0b{g:02b} ({who}): {count} cycles")
        for kind in ("load", "store"):
            lines.append(f"{kind.capitalize()} bank masks (nonzero):")
            for m, count in sorted(profile["bank_masks"][kind].items()):
                lanes = ",".join(str(l) for l in range(4) if m >> l & 1)
                lines.append(f"  0b{m:04b} (banks {lanes}): {count} cycles")
        lines.append("Row access:")
        for kind in ("read", "write"):
            hist = profile["rows"][kind]
            if hist:
                used = ", ".join(f"row {r}: {c}" for r, c in sorted(hist.items()))
                lines.append(f"  {kind}: {used}")
        lines.append(f"Cycles with a fault asserted: {profile['faults_cycles']}")
    if results:
        lines.append("")
        lines.append("Log results:")
        for what, count in sorted(results.items()):
            lines.append(f"  {count} {what}")
    return "\n".join(lines)


def main(argv=None):
    ap = argparse.ArgumentParser(
        description="Profile a warp-tile simulation from its VCD waveform.")
    ap.add_argument("vcd", help="trace file from +simt_vcd / +memory_vcd")
    ap.add_argument("--log", help="testbench log for rom rows, PASS, $finish")
    ap.add_argument("--json", action="store_true", help="emit JSON instead")
    ap.add_argument("--top", type=int, default=12,
                    help="histogram rows to show (default 12)")
    args = ap.parse_args(argv)

    tile, snaps, end_ps = parse_vcd(args.vcd)
    if tile is None:
        print("sim_profile: no warp testbench scope found in the VCD "
              "(expected warp4_tb, dual_warp_tb, or banked_warp_tb)",
              file=sys.stderr)
        return 2
    if not snaps:
        print("sim_profile: no rising clock edges found in the VCD",
              file=sys.stderr)
        return 2

    rom, finish_ps, pass_line, results = ({}, None, None, Counter())
    if args.log:
        rom, finish_ps, pass_line, results = parse_log(args.log, tile)

    if tile == "warp4":
        profile = profile_warp4(snaps, ASM_TARGET[tile])
    elif tile == "warp2x4":
        profile = profile_warp2x4(snaps)
    else:
        profile = profile_bankedwarp(snaps)

    if args.json:
        def conv(o):
            if isinstance(o, Counter):
                return {str(k): v for k, v in o.items()}
            if isinstance(o, dict):
                return {k: conv(v) for k, v in o.items()}
            if isinstance(o, (list, tuple)):
                return [conv(v) for v in o]
            return o
        payload = {"tile": tile, "cycles": len(snaps), "end_ps": end_ps,
                   "finish_ps": finish_ps, "pass": pass_line,
                   "profile": conv(profile),
                   "rom": {f"{s}/w{w}": [[p, f"{wd:08x}"] for p, wd in rows]
                           for (s, w), rows in rom.items()}}
        print(json.dumps(payload, indent=2))
    else:
        print(render_report(tile, snaps, end_ps, profile, rom, finish_ps,
                            pass_line, results, args.top))
    return 0


if __name__ == "__main__":
    sys.exit(main())