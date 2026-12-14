// ============================================================================
//  packages/pal/targets/linux-aarch64/pal.s
//  Linux ARM64 (AArch64) Platform Abstraction Layer (raw svc #0 + epoll)
//  Assemble with: aarch64-linux-gnu-as pal.s -o pal.o
// ============================================================================
.section .note.GNU-stack,"",@progbits

.equ SYS_read,          63
.equ SYS_write,         64
.equ SYS_close,         57
.equ SYS_openat,        56
.equ SYS_mkdirat,       34
.equ SYS_unlinkat,      35
.equ SYS_renameat,      38
.equ SYS_sendfile,      71
.equ SYS_clock_gettime, 113
.equ SYS_getrandom,     278
.equ SYS_socket,        198
.equ SYS_epoll_create1, 20
.equ SYS_epoll_ctl,     21
.equ SYS_epoll_pwait,   22
.equ AT_FDCWD,          -100

.section .rodata
pal_target_str: .asciz "linux-aarch64 (ELF64, AAPCS64, Linux ARM64 svc #0 + epoll)"

.text
.balign 4

.globl av_pal_target_name
av_pal_target_name:
    adrp x0, pal_target_str
    add  x0, x0, :lo12:pal_target_str
    ret

.globl av_pal_read
av_pal_read:
    mov x8, #SYS_read
    svc #0
    ret

.globl av_pal_write
av_pal_write:
    mov x8, #SYS_write
    svc #0
    ret

.globl av_pal_close
av_pal_close:
    mov x8, #SYS_close
    svc #0
    ret

.globl av_pal_open
av_pal_open:
    mov x3, x2
    mov x2, x1
    mov x1, x0
    mov x0, #AT_FDCWD
    mov x8, #SYS_openat
    svc #0
    ret

.globl av_pal_mkdir
av_pal_mkdir:
    mov x2, x1
    mov x1, x0
    mov x0, #AT_FDCWD
    mov x8, #SYS_mkdirat
    svc #0
    ret

.globl av_pal_unlink
av_pal_unlink:
    mov x2, #0
    mov x1, x0
    mov x0, #AT_FDCWD
    mov x8, #SYS_unlinkat
    svc #0
    ret

.globl av_pal_now
av_pal_now:
    sub sp, sp, #16
    mov x0, #0
    mov x1, sp
    mov x8, #SYS_clock_gettime
    svc #0
    ldr x0, [sp]
    add sp, sp, #16
    ret

.globl av_pal_random
av_pal_random:
    mov x2, #0
    mov x8, #SYS_getrandom
    svc #0
    ret

.globl av_pal_socket_tcp
av_pal_socket_tcp:
    mov x0, #2                        // AF_INET
    mov x1, #0x80000
    orr x1, x1, #1                    // SOCK_STREAM | SOCK_CLOEXEC
    mov x2, #0
    mov x8, #SYS_socket
    svc #0
    ret

.globl av_pal_poll_create
av_pal_poll_create:
    mov x0, #0x80000                  // EPOLL_CLOEXEC
    mov x8, #SYS_epoll_create1
    svc #0
    ret

.globl av_pal_poll_ctl
av_pal_poll_ctl:
    mov x8, #SYS_epoll_ctl
    svc #0
    ret

.globl av_pal_rename
av_pal_rename:
    mov x3, x1
    mov x2, #AT_FDCWD
    mov x1, x0
    mov x0, #AT_FDCWD
    mov x8, #SYS_renameat
    svc #0
    ret

.globl av_pal_sendfile
av_pal_sendfile:
    mov x8, #SYS_sendfile
    svc #0
    ret

.globl av_pal_clock_ns
av_pal_clock_ns:
    sub sp, sp, #16
    mov x0, #1                        // CLOCK_MONOTONIC
    mov x1, sp
    mov x8, #SYS_clock_gettime
    svc #0
    ldr x0, [sp]
    ldr x1, [sp, #8]
    movz x2, #0xca00
    movk x2, #0x3b9a, lsl #16         // 1_000_000_000
    madd x0, x0, x2, x1
    add sp, sp, #16
    ret

.globl av_pal_poll_wait
av_pal_poll_wait:
    mov x4, #0                        // sigmask = NULL
    mov x5, #8
    mov x8, #SYS_epoll_pwait
    svc #0
    ret
