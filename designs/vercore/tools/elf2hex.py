#!/usr/bin/env python3
"""elf2hex.py - convert a 32-bit RISC-V ELF into a $readmemh byte-hex image.

Usage: elf2hex.py <input.elf> <output.hex> [--base <hex>]

Emits one byte per line (two hex digits), in address order, starting at the
lowest loaded section address. $readmemh loads sequentially into the array, so
the image must start at address 0; sections not at 0 are padded with 0x00.
"""
import sys
import struct


def parse_elf(path):
    with open(path, "rb") as f:
        data = f.read()
    assert data[:4] == b"\x7fELF", "not an ELF file"
    assert data[4] == 1, "only ELF32 supported"
    (e_type, e_machine, _, _, e_phoff, _, _, _, e_phentsize, e_phnum,
     _, _, _) = struct.unpack_from("<HHIIIIIHHHHHH", data, 16)
    assert e_type == 2, "not an executable (ET_EXEC)"
    assert e_machine == 243, "not RISC-V (e_machine=%d)" % e_machine

    segments = []
    for i in range(e_phnum):
        off = e_phoff + i * e_phentsize
        (p_type, p_offset, p_vaddr, _p_paddr, p_filesz, p_memsz,
         _p_flags, _p_align) = struct.unpack_from("<IIIIIIII", data, off)
        if p_type == 1:  # PT_LOAD
            segments.append((p_vaddr, data[p_offset:p_offset + p_filesz],
                             p_memsz))
    return segments


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(1)
    in_path, out_path = sys.argv[1], sys.argv[2]
    segments = parse_elf(in_path)

    if not segments:
        print("no PT_LOAD segments found", file=sys.stderr)
        sys.exit(1)

    lo = min(vaddr for vaddr, _, _ in segments)
    hi = max(vaddr + memsz for vaddr, _, memsz in segments)
    # The image is loaded by $readmemh sequentially starting at address 0,
    # so pad the front with zeros up to the lowest section address (programs
    # link with .text at 0x2000).
    image = bytearray(hi)

    for vaddr, filedata, memsz in segments:
        image[vaddr:vaddr + len(filedata)] = filedata
        # remaining (bss) bytes stay zero

    with open(out_path, "w") as f:
        for b in image:
            f.write("%02x\n" % b)
    print("wrote %s: %d bytes (image base 0x%08x)" % (out_path, len(image), lo))


if __name__ == "__main__":
    main()