#!/usr/bin/env python3
"""Assemble and disassemble the warp-tile instruction set.

The three GPU profiles (warp4, warp2x4, bankedwarp) share one decoder,
`designs/warp4/rtl/warp_decode.v`: a RISC-V RV32I subset plus four custom
opcode-0x0b instructions (lane_id, set_mask, halt, join). Warp2x4 and
bankedwarp additionally enable the divergence instructions (BEQ/BNE and
join) in `designs/warp4/rtl/warp_core.v`; on warp4 those encodings fault.

This tool is the software half of that contract. It turns assembly text
into the exact 32-bit ROM words the testbenches use, and turns words back
into assembly. Every encoding is checked by `--self-test` against the
golden words in the three testbenches.

Usage:
  warp_asm.py PROGRAM.s                 assemble a file (listing by default)
  warp_asm.py --disasm 0x0000008b ...   disassemble words given on the command
                                        line, in a file (--words-file), or on
                                        stdin
  warp_asm.py --self-test               verify the golden words from the TBs

Options:
  --target {all,warp4,warp2x4,bankedwarp}
        Reject instructions the target faults on. warp4 has no branches or
        join (ENABLE_DIVERGENCE=0), so --target warp4 rejects beq/bne/join.
  --format {listing,words,readmemh,verilog}
        listing:    PC, word, label, mnemonic (the default)
        words:      one hex word per line, no comments
        readmemh:   words plus $readmemh-compatible comments
        verilog:    localparam declarations, one per labeled instruction
  --origin N   start PC in bytes (default 0; warp 1 of a dual-warp tile
               enters at 0x100)
  -o FILE      write to FILE instead of stdout

Assembly syntax: one instruction per line, an optional `label:` on its own
line or before the instruction, `#` or `//` comments. Registers are x0-x31
or the RISC-V ABI names (zero, ra, sp, ..., a5, s2-s11, t3-t5). Branch and
join targets are byte offsets from the branch's own PC — matching the
hardware, which adds the offset to the fetched instruction's PC — or a
label in the same file.
"""
import argparse
import re
import sys

OP_LOAD = 0x03
OP_CUSTOM = 0x0B
OP_R = 0x33
OP_IMM = 0x13
OP_LUI = 0x37
OP_STORE = 0x23
OP_BRANCH = 0x63

# Mnemonic -> (funct3, funct7) for the RV32 register ALU (opcode 0x33).
ALU_R = {
    "add": (0x0, 0x00), "sub": (0x0, 0x20), "sll": (0x1, 0x00),
    "slt": (0x2, 0x00), "sltu": (0x3, 0x00), "xor": (0x4, 0x00),
    "srl": (0x5, 0x00), "sra": (0x5, 0x20), "or": (0x6, 0x00),
    "and": (0x7, 0x00),
}
# Mnemonic -> funct3 for the RV32 immediate ALU (opcode 0x13).
ALU_I = {
    "addi": 0x0, "slli": 0x1, "slti": 0x2, "sltiu": 0x3, "xori": 0x4,
    "srli": 0x5, "srai": 0x5, "ori": 0x6, "andi": 0x7,
}
SHIFTS_I = {"slli", "srli", "srai"}

ABI = {
    "zero": 0, "ra": 1, "sp": 2, "gp": 3, "tp": 4, "t0": 5, "t1": 6, "t2": 7,
    "s0": 8, "fp": 8, "s1": 9, "a0": 10, "a1": 11, "a2": 12, "a3": 13,
    "a4": 14, "a5": 15, "a6": 16, "a7": 17, "s2": 18, "s3": 19, "s4": 20,
    "s5": 21, "s6": 22, "s7": 23, "s8": 24, "s9": 25, "s10": 26, "s11": 27,
    "t3": 28, "t4": 29, "t5": 30,
}

# Golden words: every one of these appears verbatim in one of the three
# testbenches (warp4_tb.v, dual_warp_tb.v, banked_warp_tb.v).
GOLDEN = [
    ("0x0000008b", "lane_id x1"),
    ("0x0000008b", "lane_id ra"),
    ("0x00209093", "slli x1, x1, 2"),
    ("0x00219193", "slli x3, x3, 2"),
    ("0x0000a103", "lw x2, 0(x1)"),
    ("0x0000a103", "lw sp, 0(ra)"),
    ("0x0100a183", "lw x3, 16(x1)"),
    ("0x00700213", "addi x4, x0, 7"),
    ("0x01400213", "addi x4, x0, 20"),
    ("0x00a00213", "addi x4, x0, 10"),
    ("0x00310233", "add x4, x2, x3"),
    ("0x00f0100b", "set_mask 0xf"),
    ("0x00b0100b", "set_mask 0xb"),
    ("0x0000200b", "halt"),
    ("0x0240a023", "sw x4, 32(x1)"),
    ("0x0240a823", "sw x4, 48(x1)"),
    ("0x04102023", "sw x1, 64(x0)"),
    ("0x00008663", "beq x1, x0, 12"),
    ("0x00000663", "beq x0, x0, 12"),
    ("0x00009663", "bne x1, x0, 12"),
    ("0x0040300b", "join 4"),
    ("0x00c0300b", "join 12"),
]

# Words the hardware faults on and the disassembler must reject.
ILLEGAL = [
    # warp4_tb.v:202 uses this as the unsupported-MUL fault test.
    ("0x02000033", "MUL encoding (funct7=1 is not add/sub/srl/sra)"),
]

COMMENT = re.compile(r"(#.*)|(//.*)")


class AsmError(Exception):
    pass


def parse_reg(token):
    t = token.strip().lower()
    if re.fullmatch(r"x([0-9]|[12][0-9]|3[01])", t):
        return int(t[1:])
    if t in ABI:
        return ABI[t]
    raise AsmError(f"unknown register '{token}' (use x0-x31 or an ABI name)")


def parse_int(token, lo, hi, what):
    try:
        v = int(token.strip(), 0)
    except ValueError:
        raise AsmError(f"'{token}' is not a number") from None
    if not lo <= v <= hi:
        raise AsmError(f"{what} {v} is out of range [{lo}, {hi}]")
    return v


def enc_r(funct7, rs2, rs1, funct3, rd, opcode):
    return ((funct7 << 25) | (rs2 << 20) | (rs1 << 15) | (funct3 << 12) |
            (rd << 7) | opcode)


def enc_i(imm, rs1, funct3, rd, opcode):
    return (((imm & 0xFFF) << 20) | (rs1 << 15) | (funct3 << 12) |
            (rd << 7) | opcode)


def enc_s(imm, rs2, rs1, funct3, opcode):
    # S-type splits the immediate: imm[11:5] -> instr[31:25],
    # imm[4:0] -> instr[11:7]; rs2 occupies instr[24:20].
    return (((imm >> 5) & 0x7F) << 25) | (rs2 << 20) | (rs1 << 15) | \
        (funct3 << 12) | ((imm & 0x1F) << 7) | opcode


def split_ops(text):
    return [p.strip() for p in text.split(",")] if text.strip() else []


def parse_line(line):
    """Split one assembly line into (label, mnemonic, operands).

    A line may carry a label with or without an instruction; mnemonic is
    None for label-only and blank lines.
    """
    line = COMMENT.sub("", line).strip()
    if not line:
        return None, None, None
    label = None
    if ":" in line:
        label, _, line = line.partition(":")
        label = label.strip()
        if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", label):
            raise AsmError(f"invalid label '{label}'")
    parts = line.split(None, 1)
    if not parts:
        return label, None, None
    return label, parts[0].lower(), parts[1].strip() if len(parts) > 1 else ""


def resolve_target(operand, pc, labels, kind):
    """Byte offset from this instruction's PC to a label or numeric target."""
    operand = operand.strip()
    if operand in labels:
        off = labels[operand] - pc
    else:
        try:
            off = int(operand, 0)
        except ValueError:
            raise AsmError(f"unknown label '{operand}' in {kind} target") from None
    if off % 4 != 0:
        raise AsmError(f"{kind} target offset {off} is not 4-byte aligned; "
                       "the hardware faults on unaligned targets")
    if not -4096 <= off <= 4094:
        raise AsmError(f"{kind} target offset {off} does not fit the signed "
                       "13-bit branch/join immediate")
    return off


def assemble_one(mnemonic, ops, pc, labels, target):
    """Encode one instruction. Returns the 32-bit word."""
    if mnemonic in ALU_R:
        if len(ops) != 3:
            raise AsmError(f"{mnemonic} needs 3 operands: rd, rs1, rs2")
        rd, rs1, rs2 = (parse_reg(o) for o in ops)
        funct3, funct7 = ALU_R[mnemonic]
        return enc_r(funct7, rs2, rs1, funct3, rd, OP_R)
    if mnemonic in ALU_I:
        if len(ops) != 3:
            raise AsmError(f"{mnemonic} needs 3 operands: rd, rs1, imm")
        rd, rs1 = parse_reg(ops[0]), parse_reg(ops[1])
        imm = parse_int(ops[2], -2048, 2047, "immediate")
        if mnemonic in SHIFTS_I and not 0 <= imm <= 31:
            raise AsmError(f"shift amount {imm} must be 0-31")
        funct3 = ALU_I[mnemonic]
        if mnemonic == "srai":
            # srai is funct3=5 with funct7=0x20; the shamt sits in the
            # [24:20] field, so build the word directly.
            return ((0x20 << 25) | (imm << 20) | (rs1 << 15) |
                    (funct3 << 12) | (rd << 7) | OP_IMM)
        return enc_i(imm, rs1, funct3, rd, OP_IMM)
    if mnemonic == "lui":
        if len(ops) != 2:
            raise AsmError("lui needs 2 operands: rd, upper-immediate")
        rd = parse_reg(ops[0])
        imm = parse_int(ops[1], -524288, 524287, "upper immediate")
        return ((imm & 0xFFFFF) << 12) | (rd << 7) | OP_LUI
    if mnemonic == "lw":
        if len(ops) != 2:
            raise AsmError("lw needs 2 operands: rd, offset(rs1)")
        rd = parse_reg(ops[0])
        m = re.fullmatch(r"(-?\d+)\((x?[A-Za-z0-9_]+)\)", ops[1])
        if not m:
            raise AsmError("lw expects offset(rs1), e.g. lw x2, 16(x1)")
        imm = parse_int(m.group(1), -2048, 2047, "offset")
        return enc_i(imm, parse_reg(m.group(2)), 0x2, rd, OP_LOAD)
    if mnemonic == "sw":
        if len(ops) != 2:
            raise AsmError("sw needs 2 operands: rs2, offset(rs1)")
        rs2 = parse_reg(ops[0])
        m = re.fullmatch(r"(-?\d+)\((x?[A-Za-z0-9_]+)\)", ops[1])
        if not m:
            raise AsmError("sw expects offset(rs1), e.g. sw x4, 32(x1)")
        imm = parse_int(m.group(1), -2048, 2047, "offset")
        return enc_s(imm, rs2, parse_reg(m.group(2)), 0x2, OP_STORE)
    if mnemonic in ("beq", "bne"):
        if len(ops) != 3:
            raise AsmError(f"{mnemonic} needs 3 operands: rs1, rs2, target")
        if target == "warp4":
            raise AsmError("warp4 does not implement branches or join "
                           "(ENABLE_DIVERGENCE=0); the 0x63 encoding faults "
                           "on this target")
        rs1, rs2 = parse_reg(ops[0]), parse_reg(ops[1])
        off = resolve_target(ops[2], pc, labels, "branch")
        funct3 = 0 if mnemonic == "beq" else 1
        # B-type: imm[12|10:5] -> instr[31:25], imm[4:1|11] -> instr[11:7].
        return ((off & 0x1000) << 19) | (((off >> 5) & 0x3F) << 25) | \
            (rs2 << 20) | (rs1 << 15) | (funct3 << 12) | \
            (((off >> 1) & 0xF) << 8) | ((off >> 11) & 1) << 7 | OP_BRANCH
    if mnemonic == "join":
        if len(ops) != 1:
            raise AsmError("join needs 1 operand: target")
        if target == "warp4":
            raise AsmError("warp4 does not implement branches or join "
                           "(ENABLE_DIVERGENCE=0); the 0x0b/funct3=3 encoding "
                           "faults on this target")
        off = resolve_target(ops[0], pc, labels, "join")
        return enc_i(off, 0, 0x3, 0, OP_CUSTOM)
    if mnemonic == "lane_id":
        if len(ops) != 1:
            raise AsmError("lane_id needs 1 operand: rd")
        rd = parse_reg(ops[0])
        return enc_i(0, 0, 0x0, rd, OP_CUSTOM)
    if mnemonic == "set_mask":
        if len(ops) != 1:
            raise AsmError("set_mask needs 1 operand: mask (0-15)")
        mask = parse_int(ops[0], 0, 15, "mask")
        return (mask << 20) | (0x1 << 12) | OP_CUSTOM
    if mnemonic == "halt":
        if len(ops) != 0:
            raise AsmError("halt takes no operands")
        return enc_i(0, 0, 0x2, 0, OP_CUSTOM)
    raise AsmError(f"unknown mnemonic '{mnemonic}'")


def disasm_word(word, target="all"):
    """Decode one word. Returns (mnemonic, operand_text)."""
    word &= 0xFFFFFFFF
    opcode = word & 0x7F
    rd = (word >> 7) & 0x1F
    funct3 = (word >> 12) & 0x7
    rs1 = (word >> 15) & 0x1F
    rs2 = (word >> 20) & 0x1F
    funct7 = (word >> 25) & 0x7F
    imm12 = (word >> 20) & 0xFFF

    def s12(v):
        return v - 0x1000 if v & 0x800 else v

    def s20(v):
        v &= 0xFFFFF
        return v - 0x100000 if v & 0x80000 else v

    def xreg(n):
        return f"x{n}"

    if opcode == OP_R:
        if funct3 in (0, 5):
            if funct7 == 0x20:
                name = "sub" if funct3 == 0 else "sra"
            elif funct7 == 0:
                name = "add" if funct3 == 0 else "srl"
            else:
                raise ValueError("funct7 must be 0 or 0x20 for add/sub/srl/sra")
        else:
            if funct7 != 0:
                raise ValueError("funct7 must be 0 for this ALU op")
            name = {1: "sll", 2: "slt", 3: "sltu", 4: "xor", 6: "or",
                    7: "and"}[funct3]
        return name, f"{xreg(rd)}, {xreg(rs1)}, {xreg(rs2)}"
    if opcode == OP_IMM:
        if funct3 == 1:
            if funct7 != 0:
                raise ValueError("slli requires funct7 0")
            return "slli", f"{xreg(rd)}, {xreg(rs1)}, {imm12 & 0x1F}"
        if funct3 == 5:
            if funct7 == 0x20:
                return "srai", f"{xreg(rd)}, {xreg(rs1)}, {imm12 & 0x1F}"
            if funct7 != 0:
                raise ValueError("srli requires funct7 0")
            return "srli", f"{xreg(rd)}, {xreg(rs1)}, {imm12 & 0x1F}"
        if funct7 != 0:
            raise ValueError("funct7 must be 0 for this immediate ALU op")
        name = {0: "addi", 2: "slti", 3: "sltiu", 4: "xori", 6: "ori",
                7: "andi"}[funct3]
        return name, f"{xreg(rd)}, {xreg(rs1)}, {s12(imm12)}"
    if opcode == OP_LUI:
        return "lui", f"{xreg(rd)}, {s20(word >> 12)}"
    if opcode == OP_LOAD:
        if funct3 != 0x2:
            raise ValueError("only LW (funct3=2) is implemented")
        return "lw", f"{xreg(rd)}, {s12(imm12)}({xreg(rs1)})"
    if opcode == OP_STORE:
        if funct3 != 0x2:
            raise ValueError("only SW (funct3=2) is implemented")
        imm = ((funct7 << 5) | rd)  # imm[11:5]=instr[31:25], imm[4:0]=rd field
        return "sw", f"{xreg(rs2)}, {s12(imm)}({xreg(rs1)})"
    if opcode == OP_BRANCH:
        if target == "warp4":
            raise ValueError("warp4 faults on branch encodings "
                             "(ENABLE_DIVERGENCE=0)")
        if funct3 not in (0, 1):
            raise ValueError("only BEQ (funct3=0) and BNE (funct3=1) exist")
        off = ((word >> 31) & 1) << 12 | ((word >> 7) & 1) << 11 | \
            (((word >> 25) & 0x3F) << 5) | (((word >> 8) & 0xF) << 1)
        if off & 0x1000:
            off -= 0x2000
        return ("beq" if funct3 == 0 else "bne"), f"{xreg(rs1)}, {xreg(rs2)}, {off}"
    if opcode == OP_CUSTOM:
        if funct3 == 0:
            if (word >> 15) != 0:
                raise ValueError("reserved bits must be zero")
            return "lane_id", xreg(rd)
        if funct3 == 1:
            reserved = (word >> 24) | (((word >> 15) & 0x1F) << 8) | \
                (((word >> 7) & 0x1F) << 13)
            if reserved != 0:
                raise ValueError("reserved bits must be zero")
            return "set_mask", f"0x{(word >> 20) & 0xF:x}"
        if funct3 == 2:
            if ((word >> 15) & 0x1FFFF) != 0 or ((word >> 7) & 0x1F) != 0:
                raise ValueError("reserved bits must be zero")
            return "halt", ""
        if funct3 == 3:
            if target == "warp4":
                raise ValueError("warp4 faults on join encodings "
                                 "(ENABLE_DIVERGENCE=0)")
            if rs1 != 0 or rd != 0:
                raise ValueError("join requires rs1=rd=0")
            return "join", f"{s12(imm12)}"
        raise ValueError("unknown custom funct3")
    raise ValueError(f"unsupported opcode 0x{opcode:02x} (the hardware faults)")


def assemble(source, target="all", origin=0):
    """Two-pass assembly. Returns a list of (pc, word, label, text).

    A label on its own line attaches to the next instruction and does not
    consume a program slot; labels may also prefix an instruction.
    """
    entries = []  # [pc, label, mnemonic, ops]
    pc = origin
    pending_label = None
    for raw in source.splitlines():
        label, mnemonic, ops = parse_line(raw)
        if label:
            if pending_label is not None:
                raise AsmError(f"label '{pending_label}' has no instruction; "
                               f"'{label}' follows it")
            pending_label = label
        if mnemonic is None:
            continue
        entries.append([pc, pending_label or label, mnemonic, ops])
        pending_label = None
        pc += 4
    if pending_label is not None:
        raise AsmError(f"label '{pending_label}' is never followed by an "
                       "instruction")
    labels = {}
    for pc_i, label, _, _ in entries:
        if label:
            if label in labels:
                raise AsmError(f"duplicate label '{label}'")
            labels[label] = pc_i
    out = []
    for pc_i, label, mnemonic, ops in entries:
        op_list = split_ops(ops)
        word = assemble_one(mnemonic, op_list, pc_i, labels, target)
        text = f"{mnemonic} {', '.join(op_list)}" if op_list else mnemonic
        out.append((pc_i, word, label, text))
    return out


def self_test():
    failures = 0
    for word_hex, asm_text in GOLDEN:
        word = int(word_hex, 16)
        parts = COMMENT.sub("", asm_text).strip().split(None, 1)
        mnemonic = parts[0]
        ops = split_ops(parts[1]) if len(parts) > 1 else []
        try:
            got = assemble_one(mnemonic, ops, 0, {}, "all")
        except AsmError as e:
            print(f"FAIL: {asm_text}: {e}")
            failures += 1
            continue
        if got != word:
            print(f"FAIL: {asm_text} assembled to 0x{got:08x}, "
                  f"expected 0x{word:08x}")
            failures += 1
            continue
        try:
            name, opstext = disasm_word(word, "all")
        except ValueError as e:
            print(f"FAIL: cannot disassemble 0x{word:08x}: {e}")
            failures += 1
            continue
        try:
            got2 = assemble_one(name, split_ops(opstext), 0, {}, "all")
        except AsmError as e:
            print(f"FAIL: round trip of 0x{word:08x}: {e}")
            failures += 1
            continue
        if got2 != word:
            print(f"FAIL: round trip of {asm_text} gave 0x{got2:08x}, "
                  f"expected 0x{word:08x}")
            failures += 1
            continue
        print(f"ok: 0x{word:08x} == {asm_text}")
    for word_hex, why in ILLEGAL:
        word = int(word_hex, 16)
        try:
            name, _ = disasm_word(word, "all")
        except ValueError:
            print(f"ok: 0x{word:08x} rejected ({why})")
            continue
        print(f"FAIL: 0x{word:08x} disassembled as '{name}' but the "
              f"hardware faults on it ({why})")
        failures += 1
    if failures:
        print(f"warp_asm self-test: {failures} FAILURES")
        return 1
    print(f"warp_asm self-test: {len(GOLDEN)} golden words verified "
          f"(assemble + disassemble round trip), {len(ILLEGAL)} illegal "
          "words rejected")
    return 0


def render(instructions, fmt):
    lines = []
    if fmt == "listing":
        for pc, word, label, text in instructions:
            lab = f"{label}:".ljust(16) if label else " " * 16
            lines.append(f"{pc:08x}  {word:08x}  {lab}  {text}")
    elif fmt == "words":
        for _, word, _, _ in instructions:
            lines.append(f"{word:08x}")
    elif fmt == "readmemh":
        for _, word, label, text in instructions:
            note = f"  // {label}: {text}" if label else f"  // {text}"
            lines.append(f"{word:08x}{note}")
    elif fmt == "verilog":
        lines.append("// Generated by tools/benchmarks/warp_asm.py; localparams mirror the")
        lines.append("// ROM words a testbench fetches from this program.")
        for i, (_, word, label, text) in enumerate(instructions):
            name = label if label else f"prog_{i}"
            lines.append(f"localparam [31:0] {name} = 32'h{word:08x};  // {text}")
    return "\n".join(lines)


def main(argv=None):
    ap = argparse.ArgumentParser(
        description="Assemble/disassemble the warp-tile instruction set.")
    ap.add_argument("positional", nargs="*",
                    help="assembly file (.s), or hex words in --disasm mode")
    ap.add_argument("--disasm", action="store_true",
                    help="disassemble words instead of assembling")
    ap.add_argument("--words-file", help="file of hex words (for --disasm)")
    ap.add_argument("--self-test", action="store_true",
                    help="verify the golden words from the testbenches")
    ap.add_argument("--target", default="all",
                    choices=["all", "warp4", "warp2x4", "bankedwarp"])
    ap.add_argument("--format", default="listing",
                    choices=["listing", "words", "readmemh", "verilog"],
                    dest="fmt")
    ap.add_argument("--origin", type=lambda s: int(s, 0), default=0)
    ap.add_argument("-o", dest="out", help="output file")
    args = ap.parse_args(argv)

    if args.self_test:
        return self_test()

    if args.disasm:
        tokens = list(args.positional)
        if args.words_file:
            with open(args.words_file, encoding="utf-8") as f:
                tokens += f.read().split()
        elif not tokens and not sys.stdin.isatty():
            tokens = sys.stdin.read().split()
        words = []
        for tok in tokens:
            tok = COMMENT.sub("", tok).strip().rstrip(",")
            if not tok:
                continue
            words.append(parse_int(tok, 0, 0xFFFFFFFF, "word"))
        lines = []
        for pc, word in enumerate(words):
            try:
                name, ops = disasm_word(word, args.target)
                text = f"{name} {ops}".strip() if ops else name
            except ValueError as e:
                text = f"<illegal: {e}>"
            lines.append(f"{pc:08x}  {word:08x}  {text}")
        out = "\n".join(lines)
    else:
        if not args.positional:
            ap.error("need an assembly file, --disasm, or --self-test")
        with open(args.positional[0], encoding="utf-8") as f:
            source = f.read()
        try:
            instructions = assemble(source, args.target, args.origin)
        except AsmError as e:
            print(f"warp_asm: {e}", file=sys.stderr)
            return 2
        out = render(instructions, args.fmt)

    if args.out:
        with open(args.out, "w", encoding="utf-8", newline="\n") as f:
            f.write(out + "\n")
        print(f"warp_asm: wrote {args.out}")
    else:
        print(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())