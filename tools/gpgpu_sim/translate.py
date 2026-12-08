"""Translate the testbenches' dumped RV32/SIMT ROMs into CUDA inline PTX."""
import argparse
import json
import re
from pathlib import Path

PROGRAMS = {"vector_f": 1, "vector_b": 1, "beq": 2, "uniform": 1, "bne": 1}
ROW = re.compile(r"rom (\w+) ([01]) ([a-f0-9]{8}) ([a-f0-9]{8})")


def signed(value, bits):
    return (value ^ (1 << (bits - 1))) - (1 << (bits - 1))


def translate(case, warp, rom):
    prefix = f"{case}_{warp}"

    def label(pc):
        if pc not in rom:
            raise ValueError(f"missing instruction at 0x{pc:x}")
        return f"{prefix}_pc_{pc:x}"

    ops = ("add.u32", "shl.b32", "slt", "sltu", "xor.b32", "shr.u32", "or.b32", "and.b32")
    lines = [".reg .b32 r<32>;", ".reg .b32 lane, bit, temp, addr;",
             ".reg .b64 ptr;", ".reg .pred active, cond, slot;",
             "mov.u32 lane, %1;", "shl.b32 bit, 1, lane;", "setp.eq.u32 active, 0, 0;"]
    lines.extend(f"mov.u32 r{reg}, 0;" for reg in range(32))
    for pc, word in sorted(rom.items()):
        opcode, rd, funct = word & 127, (word >> 7) & 31, (word >> 12) & 7
        rs1, rs2, funct7 = (word >> 15) & 31, (word >> 20) & 31, word >> 25
        dest, a, b = f"r{rd}", f"r{rs1}", f"r{rs2}"
        imm = signed(word >> 20, 12)
        lines.append(label(pc) + ":")
        if opcode in (0x33, 0x13):
            reg_op = opcode == 0x33
            alternate = funct7 == 0x20
            if (reg_op or funct in (1, 5)) and funct7 != 0 and not (
                alternate and (funct == 5 or (reg_op and funct == 0))
            ):
                raise ValueError(f"unsupported ALU encoding at 0x{pc:x}: {word:08x}")
            op = ops[funct]
            if funct == 0 and reg_op and alternate:
                op = "sub.u32"
            if funct == 5 and alternate:
                op = "shr.s32"
            if not reg_op:
                b = str(rs2 if funct in (1, 5) else imm)
            elif funct in (1, 5):
                lines.append(f"and.b32 temp, {b}, 31;")
                b = "temp"
            if rd and funct in (2, 3):
                compare_type = "s32" if funct == 2 else "u32"
                lines.extend((f"setp.lt.{compare_type} cond, {a}, {b};",
                              f"@active selp.u32 {dest}, 1, 0, cond;"))
            elif rd:
                lines.append(f"@active {op} {dest}, {a}, {b};")
        elif opcode == 0x37:  # LUI
            if rd:
                lines.append(f"@active mov.u32 {dest}, 0x{word & 0xfffff000:08x};")
        elif opcode in (0x03, 0x23) and funct == 2:
            if opcode == 0x23:
                imm = signed((funct7 << 5) | rd, 12)
            lines.extend((f"add.u32 addr, {a}, {imm};", "cvt.u64.u32 ptr, addr;",
                          "add.u64 ptr, %0, ptr;"))
            if opcode == 0x03 and rd:
                lines.append(f"@active ld.global.u32 {dest}, [ptr];")
            elif opcode == 0x23:
                for lane in range(4):
                    lines.extend(("setp.ne.u32 slot, 0, 0;",
                                  f"@active setp.eq.u32 slot, lane, {lane};",
                                  f"@slot st.global.u32 [ptr], {b};"))
        elif opcode == 0x63 and funct in (0, 1):
            offset = signed(((word >> 31) << 12) | (((word >> 7) & 1) << 11) |
                            (((word >> 25) & 63) << 5) | (((word >> 8) & 15) << 1), 13)
            comparison = "eq" if funct == 0 else "ne"
            lines.extend(("setp.ne.u32 cond, 0, 0;",
                          f"@active setp.{comparison}.u32 cond, {a}, {b};",
                          f"@cond bra {label(pc + offset)};"))
        elif opcode == 0x0b and funct == 0 and word >> 15 == 0:
            if rd:
                lines.append(f"@active mov.u32 {dest}, lane;")
        elif opcode == 0x0b and funct == 1 and word & 0xff0f8f80 == 0:
            lines.extend((f"and.b32 temp, bit, {rs2};", "setp.ne.u32 active, temp, 0;"))
        elif word == 0x0000200b:
            lines.append(f"bra {prefix}_done;")
        elif opcode == 0x0b and funct == 3 and rs1 == 0 and rd == 0:
            # The PTX branch targets share a postdominator; the simulator
            # supplies its own reconvergence instead of the RTL's split record.
            lines.append(f"bra {label(pc + imm)};")
        else:
            raise ValueError(f"unsupported word at 0x{pc:x}: {word:08x}")
    lines += [f"{prefix}_done:", "mov.u32 temp, 0;"]
    # GPGPU-Sim's assembler resolves branch labels at function scope. Use
    # distinct register names for each translated ROM rather than PTX blocks.
    text = "\n".join(lines) + "\n"
    return re.sub(r"\br(?=\d+\b|<)|\b(lane|bit|temp|addr|ptr|active|cond|slot)\b",
                  lambda match: f"{prefix}_{match[0]}", text)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", type=Path, nargs="+")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    roms = {(name, warp): {} for name, count in PROGRAMS.items() for warp in range(count)}
    try:
        for path in args.logs:
            for line in path.read_text(encoding="utf-8").splitlines():
                if not line.startswith("rom "):
                    continue
                match = ROW.fullmatch(line)
                if not match:
                    raise ValueError(f"malformed ROM row: {line}")
                name, warp, pc, word = match.groups()
                rom = roms.get((name, int(warp)))
                pc = int(pc, 16)
                if rom is None or pc in rom:
                    raise ValueError(f"unexpected or duplicate ROM row: {line}")
                rom[pc] = int(word, 16)
        kernels = []
        for name, count in PROGRAMS.items():
            kernel = [f"__global__ void {name}(uint32_t* scratch) {{",
                      "    const unsigned lane = threadIdx.x % 32;",
                      "    if (lane >= 4) return;",
                      "    const unsigned warp = threadIdx.x / 32;"]
            for warp in range(count):
                rom = roms[name, warp]
                if not rom or sorted(rom) != list(range(warp * 256, max(rom) + 1, 4)):
                    raise ValueError(f"missing or noncontiguous ROM for {name}, warp {warp}")
                kernel.append(f"    if (warp == {warp}) {{")
                kernel.append("        asm volatile(" + json.dumps(translate(name, warp, rom)) +
                              ' :: "l"(scratch), "r"(lane) : "memory");')
                kernel.append("    }")
            kernels.append("\n".join(kernel + ["}"]))
    except ValueError as error:
        parser.exit(1, f"{error}\n")
    args.output.write_text("\n\n".join(kernels) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
