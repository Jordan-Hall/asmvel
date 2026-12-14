# ============================================================================
#  packages/pal/targets/linux-ppc64le/runtime.s
#  Pure IBM POWER (ppc64le ELFv2) Linux HTTP/1.1 Keep-Alive Runtime (zero C)
# ============================================================================
.abiversion 2
.section .note.GNU-stack,"",@progbits

.section .rodata
s_banner:
    .asciz "Asmvel v0.3.0 runtime (linux-ppc64le pure assembly, keep-alive) listening on http://127.0.0.1:18080\n"
s_env_port:   .asciz "PORT"
s_conn_close: .asciz "Connection: close"
p_up:         .asciz "GET /up "
p_health:     .asciz "GET /api/health "
p_metrics:    .asciz "GET /metrics "

resp_up:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-ppc64le)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 47\r\n\r\n"
    .ascii "{\"status\":\"ok\",\"target\":\"linux-ppc64le\",\"v\":3}\n"
.equ resp_up_len, . - resp_up

resp_health:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-ppc64le)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 60\r\n\r\n"
    .ascii "{\"ok\":true,\"runtime\":\"pure-asm\",\"arch\":\"ppc64le\",\"os\":\"lnx\"}"
.equ resp_health_len, . - resp_health

resp_metrics:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: text/plain; version=0.0.4\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-ppc64le)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 39\r\n\r\n"
    .ascii "asmvel_up 1\nasmvel_keepalive_enabled 1\n"
.equ resp_metrics_len, . - resp_metrics

resp_404:
    .ascii "HTTP/1.1 404 Not Found\r\n"
    .ascii "Content-Type: application/problem+json\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-ppc64le)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 44\r\n\r\n"
    .ascii "{\"status\":404,\"title\":\"Not Found\",\"type\":\"\"}"
.equ resp_404_len, . - resp_404

.bss
.balign 16
rx_buf: .skip 4096

.text
.balign 4
.globl main
.type main, @function
main:
    addis 2, 12, .TOC.-main@ha
    addi  2, 2, .TOC.-main@l
    .localentry main, .-main
    mflr 0
    std 0, 16(1)
    stdu 1, -128(1)
    std 28, 96(1)
    std 29, 104(1)
    std 30, 112(1)
    std 31, 120(1)

    li 30, 18080                      # port
    addis 3, 2, s_env_port@toc@ha
    addi  3, 3, s_env_port@toc@l
    bl getenv
    nop
    cmpdi 3, 0
    beq 1f
    bl atoi
    nop
    cmpwi 3, 0
    ble 1f
    mr 30, 3
1:
    li 3, 2                           # AF_INET
    li 4, 1                           # SOCK_STREAM
    li 5, 0
    bl socket
    nop
    cmpwi 3, 0
    blt .Lerr
    mr 28, 3                          # listen_fd

    li 5, 1
    stw 5, 64(1)
    mr 3, 28
    li 4, 1                           # SOL_SOCKET
    li 5, 2                           # SO_REUSEADDR
    addi 6, 1, 64
    li 7, 4
    bl setsockopt
    nop

    li 5, 0
    std 5, 48(1)
    std 5, 56(1)
    li 5, 2
    sth 5, 48(1)                      # AF_INET
    # htons(r30) on little-endian
    rlwinm 6, 30, 8, 16, 23
    rlwinm 7, 30, 24, 24, 31
    or 6, 6, 7
    sth 6, 50(1)

    mr 3, 28
    addi 4, 1, 48
    li 5, 16
    bl bind
    nop
    cmpwi 3, 0
    blt .Lerr

    mr 3, 28
    li 4, 128
    bl listen
    nop
    cmpwi 3, 0
    blt .Lerr

    addis 3, 2, s_banner@toc@ha
    addi  3, 3, s_banner@toc@l
    bl printf
    nop
    li 3, 0
    bl fflush
    nop

.Laccept:
    mr 3, 28
    li 4, 0
    li 5, 0
    bl accept
    nop
    cmpwi 3, 0
    blt .Laccept
    mr 29, 3                          # client_fd

    li 5, 1
    stw 5, 64(1)
    mr 3, 29
    li 4, 6                           # IPPROTO_TCP
    li 5, 1                           # TCP_NODELAY
    addi 6, 1, 64
    li 7, 4
    bl setsockopt
    nop

.Lreq_loop:
    mr 3, 29
    addis 4, 2, rx_buf@toc@ha
    addi  4, 4, rx_buf@toc@l
    li 5, 4095
    bl av_pal_read
    nop
    cmpdi 3, 0
    ble .Lclose
    addis 4, 2, rx_buf@toc@ha
    addi  4, 4, rx_buf@toc@l
    li 5, 0
    stbx 5, 4, 3

    mr 3, 4
    addis 4, 2, p_up@toc@ha
    addi  4, 4, p_up@toc@l
    li 5, 8
    bl strncmp
    nop
    cmpwi 3, 0
    beq .Lsend_up

    addis 3, 2, rx_buf@toc@ha
    addi  3, 3, rx_buf@toc@l
    addis 4, 2, p_health@toc@ha
    addi  4, 4, p_health@toc@l
    li 5, 16
    bl strncmp
    nop
    cmpwi 3, 0
    beq .Lsend_health

    addis 3, 2, rx_buf@toc@ha
    addi  3, 3, rx_buf@toc@l
    addis 4, 2, p_metrics@toc@ha
    addi  4, 4, p_metrics@toc@l
    li 5, 13
    bl strncmp
    nop
    cmpwi 3, 0
    beq .Lsend_metrics

    addis 4, 2, resp_404@toc@ha
    addi  4, 4, resp_404@toc@l
    li 5, resp_404_len
    b .Lwrite
.Lsend_up:
    addis 4, 2, resp_up@toc@ha
    addi  4, 4, resp_up@toc@l
    li 5, resp_up_len
    b .Lwrite
.Lsend_health:
    addis 4, 2, resp_health@toc@ha
    addi  4, 4, resp_health@toc@l
    li 5, resp_health_len
    b .Lwrite
.Lsend_metrics:
    addis 4, 2, resp_metrics@toc@ha
    addi  4, 4, resp_metrics@toc@l
    li 5, resp_metrics_len
.Lwrite:
    mr 3, 29
    bl av_pal_write
    nop
    cmpdi 3, 0
    ble .Lclose
    addis 3, 2, rx_buf@toc@ha
    addi  3, 3, rx_buf@toc@l
    addis 4, 2, s_conn_close@toc@ha
    addi  4, 4, s_conn_close@toc@l
    bl strstr
    nop
    cmpdi 3, 0
    beq .Lreq_loop
.Lclose:
    mr 3, 29
    bl av_pal_close
    nop
    b .Laccept

.Lerr:
    li 3, 1
    ld 28, 96(1)
    ld 29, 104(1)
    ld 30, 112(1)
    ld 31, 120(1)
    addi 1, 1, 128
    ld 0, 16(1)
    mtlr 0
    blr
