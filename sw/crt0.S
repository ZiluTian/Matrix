// crt0.S - VerCore bare-metal startup
//
// Sets the stack pointer to the top of the 64 KB memory, calls main, and
// spins forever if main returns (tests should not return; they signal
// completion via the magic word at 0x10).
    .section .text.init, "ax"
    .globl _start
    .type _start, @function
_start:
    la      sp, _stack_top
    call    main
spin:
    j       spin
    .size _start, . - _start