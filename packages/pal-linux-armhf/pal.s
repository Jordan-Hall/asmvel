@ ============================================================================
@  packages/pal/targets/linux-armhf/pal.s
@  Pure ARMv7-A 32-bit (armhf EABI) Linux PAL — raw svc #0 syscalls, zero C
@ ============================================================================
.syntax unified
.arm
.section .note.GNU-stack,"",%progbits

.equ SYS_read,          3
.equ SYS_write,         4
.equ SYS_close,         6
.equ SYS_clock_gettime, 263
.equ SYS_getrandom,     384

.text
.balign 4

@ av_pal_read(r0=fd, r1=buf, r2=len) -> r0
.globl av_pal_read
av_pal_read:
    push {r7, lr}
    mov r7, #SYS_read
    svc #0
    pop {r7, pc}

@ av_pal_write(r0=fd, r1=buf, r2=len) -> r0
.globl av_pal_write
av_pal_write:
    push {r7, lr}
    mov r7, #SYS_write
    svc #0
    pop {r7, pc}

@ av_pal_close(r0=fd) -> r0
.globl av_pal_close
av_pal_close:
    push {r7, lr}
    mov r7, #SYS_close
    svc #0
    pop {r7, pc}

@ av_pal_random(r0=buf, r1=len) -> r0
.globl av_pal_random
av_pal_random:
    push {r7, lr}
    mov r2, #0
    movw r7, #SYS_getrandom
    svc #0
    pop {r7, pc}

@ av_pal_clock_ns() -> r0:r1 (64-bit monotonic ns)
.globl av_pal_clock_ns
av_pal_clock_ns:
    push {r4, r5, r7, lr}
    sub sp, sp, #16
    mov r0, #1                        @ CLOCK_MONOTONIC
    mov r1, sp
    movw r7, #SYS_clock_gettime
    svc #0
    ldr r2, [sp, #0]                  @ tv_sec
    ldr r3, [sp, #4]                  @ tv_nsec
    ldr r4, =1000000000
    umull r0, r1, r2, r4
    adds r0, r0, r3
    adc r1, r1, #0
    add sp, sp, #16
    pop {r4, r5, r7, pc}
