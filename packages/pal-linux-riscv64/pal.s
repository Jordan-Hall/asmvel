# ============================================================================
#  packages/pal/targets/linux-riscv64/pal.s
#  Linux RISC-V 64 (RV64GC) Platform Abstraction Layer (raw ecall + epoll)
#  Assemble with: riscv64-linux-gnu-as pal.s -o pal.o
# ============================================================================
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
pal_target_str: .asciz "linux-riscv64 (ELF64, LP64D, Linux RISC-V ecall + epoll)"

.text
.balign 4

.globl av_pal_target_name
av_pal_target_name:
    lla a0, pal_target_str
    ret

.globl av_pal_read
av_pal_read:
    li a7, SYS_read
    ecall
    ret

.globl av_pal_write
av_pal_write:
    li a7, SYS_write
    ecall
    ret

.globl av_pal_close
av_pal_close:
    li a7, SYS_close
    ecall
    ret

.globl av_pal_open
av_pal_open:
    mv a3, a2
    mv a2, a1
    mv a1, a0
    li a0, AT_FDCWD
    li a7, SYS_openat
    ecall
    ret

.globl av_pal_mkdir
av_pal_mkdir:
    mv a2, a1
    mv a1, a0
    li a0, AT_FDCWD
    li a7, SYS_mkdirat
    ecall
    ret

.globl av_pal_unlink
av_pal_unlink:
    li a2, 0
    mv a1, a0
    li a0, AT_FDCWD
    li a7, SYS_unlinkat
    ecall
    ret

.globl av_pal_now
av_pal_now:
    addi sp, sp, -16
    li a0, 0
    mv a1, sp
    li a7, SYS_clock_gettime
    ecall
    ld a0, 0(sp)
    addi sp, sp, 16
    ret

.globl av_pal_random
av_pal_random:
    li a2, 0
    li a7, SYS_getrandom
    ecall
    ret

.globl av_pal_socket_tcp
av_pal_socket_tcp:
    li a0, 2                          # AF_INET
    li a1, 0x80001                    # SOCK_STREAM | SOCK_CLOEXEC
    li a2, 0
    li a7, SYS_socket
    ecall
    ret

.globl av_pal_poll_create
av_pal_poll_create:
    li a0, 0x80000                    # EPOLL_CLOEXEC
    li a7, SYS_epoll_create1
    ecall
    ret

.globl av_pal_poll_ctl
av_pal_poll_ctl:
    li a7, SYS_epoll_ctl
    ecall
    ret

.globl av_pal_rename
av_pal_rename:
    mv a3, a1
    li a2, AT_FDCWD
    mv a1, a0
    li a0, AT_FDCWD
    li a7, SYS_renameat
    ecall
    ret

.globl av_pal_sendfile
av_pal_sendfile:
    li a7, SYS_sendfile
    ecall
    ret

.globl av_pal_clock_ns
av_pal_clock_ns:
    addi sp, sp, -16
    li a0, 1                          # CLOCK_MONOTONIC
    mv a1, sp
    li a7, SYS_clock_gettime
    ecall
    ld a0, 0(sp)
    ld a1, 8(sp)
    li a2, 1000000000
    mul a0, a0, a2
    add a0, a0, a1
    addi sp, sp, 16
    ret

.globl av_pal_poll_wait
av_pal_poll_wait:
    li a4, 0
    li a5, 8
    li a7, SYS_epoll_pwait
    ecall
    ret
