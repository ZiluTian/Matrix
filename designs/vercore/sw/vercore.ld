/* vercore.ld - linker script for VerCore bare-metal programs
 *
 * Memory map (matches cache_model / testbench):
 *   0x0000_0010  result/magic word (written by program at completion)
 *   0x0000_2000  code entry point (PC reset value)
 *   0x0001_0000  top of 64 KB RAM (stack grows down from here)
 */
ENTRY(_start)

MEMORY
{
    RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 64K
}

SECTIONS
{
    .text 0x00002000 :
    {
        *(.text.init)
        *(.text .text.*)
        *(.gnu.linkonce.t.*)
    } > RAM

    .rodata :
    {
        . = ALIGN(4);
        *(.rodata .rodata.*)
        *(.srodata .srodata.*)
    } > RAM

    .data :
    {
        . = ALIGN(4);
        *(.data .data.*)
        *(.sdata .sdata.*)
    } > RAM

    .bss (NOLOAD) :
    {
        . = ALIGN(4);
        *(.bss .bss.*)
        *(.sbss .sbss.*)
        *(COMMON)
        . = ALIGN(4);
    } > RAM

    _end = .;
    PROVIDE(_stack_top = 0x00010000);
}