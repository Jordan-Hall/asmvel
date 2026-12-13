# ============================================================================
#  tools/anvil/common.inc - Shared macros & constants for native x86-64 anvil
# ============================================================================
.intel_syntax noprefix
.pushsection .note.GNU-stack,"",@progbits
.popsection

.equ MAX_PKGS,     64
.equ PKG_NAME_MAX, 256
.equ MAX_LIBS,     32
.equ MAX_SRCS,     512
.equ PATH_MAX,     512

.set _art_frame, 8
.macro afn name, locals=0
    .text
    .globl \name
    \name:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    .set _art_frame, (((\locals) + 15) & -16) + 8
    sub rsp, _art_frame
.endm
.macro aret
    add rsp, _art_frame
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
.endm
.macro lit reg, text
    .pushsection .rodata
    .Ll\@: .asciz "\text"
    .popsection
    lea \reg, [rip + .Ll\@]
.endm
