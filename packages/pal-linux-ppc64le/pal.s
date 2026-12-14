# ============================================================================
#  packages/pal/targets/linux-ppc64le/pal.s
#  Pure IBM POWER (ppc64le ELFv2) Linux PAL — raw sc syscalls, zero C
# ============================================================================
.abiversion 2
.section .note.GNU-stack,"",@progbits

.equ SYS_read,          3
.equ SYS_write,         4
.equ SYS_close,         6
.equ SYS_clock_gettime, 246
.equ SYS_getrandom,     359

.text
.balign 4

# av_pal_read(r3=fd, r4=buf, r5=len) -> r3
.globl av_pal_read
av_pal_read:
    li 0, SYS_read
    sc
    bnslr
    neg 3, 3
    blr

# av_pal_write(r3=fd, r4=buf, r5=len) -> r3
.globl av_pal_write
av_pal_write:
    li 0, SYS_write
    sc
    bnslr
    neg 3, 3
    blr

# av_pal_close(r3=fd) -> r3
.globl av_pal_close
av_pal_close:
    li 0, SYS_close
    sc
    bnslr
    neg 3, 3
    blr

# av_pal_random(r3=buf, r4=len) -> r3
.globl av_pal_random
av_pal_random:
    li 5, 0
    li 0, SYS_getrandom
    sc
    bnslr
    neg 3, 3
    blr

# av_pal_clock_ns() -> r3 = monotonic ns
.globl av_pal_clock_ns
av_pal_clock_ns:
    stdu 1, -64(1)
    li 3, 1                           # CLOCK_MONOTONIC
    addi 4, 1, 32
    li 0, SYS_clock_gettime
    sc
    ld 5, 32(1)                       # tv_sec
    ld 6, 40(1)                       # tv_nsec
    lis 7, 1000000000@h
    ori 7, 7, 1000000000@l
    mulld 3, 5, 7
    add 3, 3, 6
    addi 1, 1, 64
    blr
