# Makefile - VerCore bare-metal test programs
#
# Builds each sw/tests/*.c into build/<name>.elf (RV32I+ZMMUL, no libc).
# `make check-div` greps disassembly for div/rem (the core does not
# implement M's divide part; any div/rem in the image is a bug).
#
# Run from the sw/ directory.

CROSS   ?= riscv64-unknown-elf-
CC      := $(CROSS)gcc
OBJDUMP := $(CROSS)objdump

ARCH    ?= -march=rv32izmmul -mabi=ilp32
CFLAGS  := $(ARCH) -O2 -g -nostdlib -nostartfiles -ffreestanding \
           -fno-builtin -T vercore.ld -I.
LDFLAGS := -nostdlib

TESTS := $(basename $(notdir $(wildcard tests/*.c)))
BUILDS := $(addprefix build/,$(addsuffix .elf,$(TESTS)))

.PHONY: all check-div clean
all: $(BUILDS)

build/%.elf: tests/%.c crt0.S vercore.ld test_util.h
	@mkdir -p build
	$(CC) $(CFLAGS) $(LDFLAGS) crt0.S $< -o $@

check-div: all
	@for elf in $(BUILDS); do \
	  if $(OBJDUMP) -d $$elf | grep -E '\b(div|divu|rem|remu)\b' > /dev/null; then \
	    echo "ERROR: $$elf contains div/rem instructions"; exit 1; \
	  fi; \
	done
	@echo "check-div: OK (no div/rem emitted)"

clean:
	rm -rf build
