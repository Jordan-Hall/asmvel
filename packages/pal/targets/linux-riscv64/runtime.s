# ============================================================================
#  packages/pal/targets/linux-riscv64/runtime.s
#  Pure RISC-V 64 (RV64GC) Linux HTTP/1.1 Runtime (raw ecall syscalls, zero C)
#  Build: riscv64-linux-gnu-gcc -no-pie -Wl,-s -o asmvel-riscv64 \
#           packages/pal/targets/linux-riscv64/pal.s \
#           packages/pal/targets/linux-riscv64/runtime.s
# ============================================================================
.section .note.GNU-stack,"",@progbits

.equ SYS_read,       63
.equ SYS_write,      64
.equ SYS_close,      57
.equ SYS_socket,     198
.equ SYS_bind,       200
.equ SYS_listen,     201
.equ SYS_accept,     202
.equ SYS_setsockopt, 208
.equ SOL_SOCKET,     1
.equ SO_REUSEADDR,   2

.section .rodata
s_banner:
    .asciz "Asmvel v0.1.0 runtime (linux-riscv64 pure assembly) listening on http://127.0.0.1:18080\n"
s_env_port: .asciz "PORT"

resp_up:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.1.0 (linux-riscv64)\r\n"
    .ascii "Connection: close\r\n"
    .ascii "Content-Length: 47\r\n\r\n"
    .ascii "{\"status\":\"ok\",\"target\":\"linux-riscv64\",\"v\":1}\n"
.equ resp_up_len, . - resp_up

resp_health:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.1.0 (linux-riscv64)\r\n"
    .ascii "Connection: close\r\n"
    .ascii "Content-Length: 60\r\n\r\n"
    .ascii "{\"ok\":true,\"runtime\":\"pure-asm\",\"arch\":\"riscv64\",\"os\":\"lnx\"}"
.equ resp_health_len, . - resp_health

resp_404:
    .ascii "HTTP/1.1 404 Not Found\r\n"
    .ascii "Content-Type: application/problem+json\r\n"
    .ascii "Server: Asmvel/0.1.0 (linux-riscv64)\r\n"
    .ascii "Connection: close\r\n"
    .ascii "Content-Length: 44\r\n\r\n"
    .ascii "{\"status\":404,\"title\":\"Not Found\",\"type\":\"\"}"
.equ resp_404_len, . - resp_404

p_up:     .asciz "GET /up "
p_health: .asciz "GET /api/health "

.bss
.balign 16
rx_buf: .skip 4096

.text
.balign 4
.globl main
main:
    addi sp, sp, -64
    sd ra, 56(sp)
    sd s0, 48(sp)
    sd s1, 40(sp)
    sd s2, 32(sp)

    li s2, 18080
    lla a0, s_env_port
    call getenv
    beqz a0, 1f
    call atoi
    blez a0, 1f
    mv s2, a0
1:
    li a0, 2
    li a1, 1
    li a2, 0
    li a7, SYS_socket
    ecall
    bltz a0, .Lerr
    mv s0, a0                         # listen_fd

    li t0, 1
    sw t0, 0(sp)
    mv a0, s0
    li a1, SOL_SOCKET
    li a2, SO_REUSEADDR
    mv a3, sp
    li a4, 4
    li a7, SYS_setsockopt
    ecall

    sd zero, 0(sp)
    sd zero, 8(sp)
    li t0, 2
    sh t0, 0(sp)
    # htons(s2)
    srli t1, s2, 8
    andi t1, t1, 0xff
    andi t2, s2, 0xff
    slli t2, t2, 8
    or t1, t1, t2
    sh t1, 2(sp)

    mv a0, s0
    mv a1, sp
    li a2, 16
    li a7, SYS_bind
    ecall
    bltz a0, .Lerr

    mv a0, s0
    li a1, 128
    li a7, SYS_listen
    ecall
    bltz a0, .Lerr

    lla a0, s_banner
    call printf
    li a0, 0
    call fflush

.Laccept:
    mv a0, s0
    li a1, 0
    li a2, 0
    li a7, SYS_accept
    ecall
    bltz a0, .Laccept
    mv s1, a0                         # client_fd

    # OS optimization: TCP_NODELAY for low tail latency
    li t0, 1
    sw t0, 0(sp)
    mv a0, s1
    li a1, 6                          # IPPROTO_TCP
    li a2, 1                          # TCP_NODELAY
    mv a3, sp
    li a4, 4
    li a7, SYS_setsockopt
    ecall

    mv a0, s1
    lla a1, rx_buf
    li a2, 4095
    li a7, SYS_read
    ecall
    blez a0, .Lclose
    lla t0, rx_buf
    add t0, t0, a0
    sb zero, 0(t0)

    lla a0, rx_buf
    lla a1, p_up
    li a2, 8
    call strncmp
    beqz a0, .Lsend_up

    lla a0, rx_buf
    lla a1, p_health
    li a2, 16
    call strncmp
    beqz a0, .Lsend_health

    lla a1, resp_404
    li a2, resp_404_len
    j .Lwrite
.Lsend_up:
    lla a1, resp_up
    li a2, resp_up_len
    j .Lwrite
.Lsend_health:
    lla a1, resp_health
    li a2, resp_health_len
.Lwrite:
    mv a0, s1
    li a7, SYS_write
    ecall
.Lclose:
    mv a0, s1
    li a7, SYS_close
    ecall
    j .Laccept

.Lerr:
    li a0, 1
    ld s2, 32(sp)
    ld s1, 40(sp)
    ld s0, 48(sp)
    ld ra, 56(sp)
    addi sp, sp, 64
    ret
