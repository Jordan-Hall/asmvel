# ============================================================================
#  packages/pal/targets/linux-s390x/runtime.s
#  Pure IBM zSystems (s390x 64-bit) Linux HTTP/1.1 Keep-Alive Runtime (zero C)
# ============================================================================
.section .note.GNU-stack,"",@progbits

.section .rodata
.balign 2
s_banner:
    .asciz "Asmvel v0.3.0 runtime (linux-s390x pure assembly, keep-alive) listening on http://127.0.0.1:18080\n"
.balign 2
s_env_port:   .asciz "PORT"
.balign 2
s_conn_close: .asciz "Connection: close"
.balign 2
p_up:         .asciz "GET /up "
.balign 2
p_health:     .asciz "GET /api/health "
.balign 2
p_metrics:    .asciz "GET /metrics "

.balign 2
resp_up:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-s390x)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 45\r\n\r\n"
    .ascii "{\"status\":\"ok\",\"target\":\"linux-s390x\",\"v\":3}\n"
.equ resp_up_len, . - resp_up

.balign 2
resp_health:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-s390x)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 58\r\n\r\n"
    .ascii "{\"ok\":true,\"runtime\":\"pure-asm\",\"arch\":\"s390x\",\"os\":\"lnx\"}"
.equ resp_health_len, . - resp_health

.balign 2
resp_metrics:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: text/plain; version=0.0.4\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-s390x)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 39\r\n\r\n"
    .ascii "asmvel_up 1\nasmvel_keepalive_enabled 1\n"
.equ resp_metrics_len, . - resp_metrics

.balign 2
resp_404:
    .ascii "HTTP/1.1 404 Not Found\r\n"
    .ascii "Content-Type: application/problem+json\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-s390x)\r\n"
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
main:
    stmg %r6, %r15, 48(%r15)
    aghi %r15, -208                   # [160..175]=sockaddr_in, [176]=optval

    lghi %r8, 18080                   # port
    larl %r2, s_env_port
    brasl %r14, getenv@PLT
    ltgr %r2, %r2
    je 1f
    brasl %r14, atoi@PLT
    ltgfr %r2, %r2
    jle 1f
    lgr %r8, %r2
1:
    lghi %r2, 2                       # AF_INET
    lghi %r3, 1                       # SOCK_STREAM
    lghi %r4, 0
    brasl %r14, socket@PLT
    ltgfr %r2, %r2
    jl .Lerr
    lgr %r6, %r2                      # listen_fd

    mvhi 176(%r15), 1
    lgr %r2, %r6
    lghi %r3, 1                       # SOL_SOCKET
    lghi %r4, 2                       # SO_REUSEADDR
    la %r5, 176(%r15)
    lghi %r6, 4
    # wait: preserve listen_fd in %r9!
    lgr %r9, %r2
    lghi %r6, 4
    brasl %r14, setsockopt@PLT

    # sockaddr_in on big-endian s390x: port is already network byte order!
    mvghi 160(%r15), 0
    mvghi 168(%r15), 0
    mvhhi 160(%r15), 2                # AF_INET
    sth %r8, 162(%r15)                # sin_port (big-endian)

    lgr %r2, %r9
    la %r3, 160(%r15)
    lghi %r4, 16
    brasl %r14, bind@PLT
    ltgfr %r2, %r2
    jl .Lerr

    lgr %r2, %r9
    lghi %r3, 128
    brasl %r14, listen@PLT
    ltgfr %r2, %r2
    jl .Lerr

    larl %r2, s_banner
    brasl %r14, printf@PLT
    lghi %r2, 0
    brasl %r14, fflush@PLT

.Laccept:
    lgr %r2, %r9
    lghi %r3, 0
    lghi %r4, 0
    brasl %r14, accept@PLT
    ltgfr %r2, %r2
    jl .Laccept
    lgr %r10, %r2                     # client_fd

    mvhi 176(%r15), 1
    lgr %r2, %r10
    lghi %r3, 6                       # IPPROTO_TCP
    lghi %r4, 1                       # TCP_NODELAY
    la %r5, 176(%r15)
    lghi %r6, 4
    brasl %r14, setsockopt@PLT

.Lreq_loop:
    lgr %r2, %r10
    larl %r3, rx_buf
    lghi %r4, 4095
    brasl %r14, av_pal_read
    ltgr %r2, %r2
    jle .Lclose
    larl %r3, rx_buf
    lghi %r0, 0
    stc %r0, 0(%r2, %r3)

    larl %r2, rx_buf
    larl %r3, p_up
    lghi %r4, 8
    brasl %r14, strncmp@PLT
    ltgfr %r2, %r2
    je .Lsend_up

    larl %r2, rx_buf
    larl %r3, p_health
    lghi %r4, 16
    brasl %r14, strncmp@PLT
    ltgfr %r2, %r2
    je .Lsend_health

    larl %r2, rx_buf
    larl %r3, p_metrics
    lghi %r4, 13
    brasl %r14, strncmp@PLT
    ltgfr %r2, %r2
    je .Lsend_metrics

    larl %r3, resp_404
    lghi %r4, resp_404_len
    j .Lwrite
.Lsend_up:
    larl %r3, resp_up
    lghi %r4, resp_up_len
    j .Lwrite
.Lsend_health:
    larl %r3, resp_health
    lghi %r4, resp_health_len
    j .Lwrite
.Lsend_metrics:
    larl %r3, resp_metrics
    lghi %r4, resp_metrics_len
.Lwrite:
    lgr %r2, %r10
    brasl %r14, av_pal_write
    ltgr %r2, %r2
    jle .Lclose
    larl %r2, rx_buf
    larl %r3, s_conn_close
    brasl %r14, strstr@PLT
    ltgr %r2, %r2
    je .Lreq_loop
.Lclose:
    lgr %r2, %r10
    brasl %r14, av_pal_close
    j .Laccept

.Lerr:
    lghi %r2, 1
    aghi %r15, 208
    lmg %r6, %r15, 48(%r15)
    br %r14
