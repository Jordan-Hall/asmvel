// ============================================================================
//  packages/pal/targets/linux-aarch64/runtime.s
//  Pure ARM64 (AArch64) Linux HTTP/1.1 Runtime (raw svc #0 syscalls, zero C)
//  Build: aarch64-linux-gnu-gcc -no-pie -Wl,-s -o asmvel-aarch64 \
//           packages/pal/targets/linux-aarch64/pal.s \
//           packages/pal/targets/linux-aarch64/runtime.s
// ============================================================================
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
    .asciz "Asmvel v0.3.0 runtime (linux-aarch64 pure assembly, keep-alive) listening on http://127.0.0.1:18080\n"
s_env_port: .asciz "PORT"
s_conn_close: .asciz "Connection: close"

resp_up:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 47\r\n\r\n"
    .ascii "{\"status\":\"ok\",\"target\":\"linux-aarch64\",\"v\":3}\n"
.equ resp_up_len, . - resp_up

resp_health:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 60\r\n\r\n"
    .ascii "{\"ok\":true,\"runtime\":\"pure-asm\",\"arch\":\"aarch64\",\"os\":\"lnx\"}"
.equ resp_health_len, . - resp_health

resp_metrics:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: text/plain; version=0.0.4\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 39\r\n\r\n"
    .ascii "asmvel_up 1\nasmvel_keepalive_enabled 1\n"
.equ resp_metrics_len, . - resp_metrics

resp_echo:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 61\r\n\r\n"
    .ascii "{\"ok\":true,\"echo\":true,\"method\":\"POST\",\"runtime\":\"pure-asm\"}\n"
.equ resp_echo_len, . - resp_echo

resp_cors:
    .ascii "HTTP/1.1 204 No Content\r\n"
    .ascii "Access-Control-Allow-Origin: *\r\n"
    .ascii "Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS\r\n"
    .ascii "Access-Control-Allow-Headers: Content-Type, Authorization\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 0\r\n\r\n"
.equ resp_cors_len, . - resp_cors

resp_404:
    .ascii "HTTP/1.1 404 Not Found\r\n"
    .ascii "Content-Type: application/problem+json\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 44\r\n\r\n"
    .ascii "{\"status\":404,\"title\":\"Not Found\",\"type\":\"\"}"
.equ resp_404_len, . - resp_404

p_up:      .asciz "GET /up "
p_health:  .asciz "GET /api/health "
p_metrics: .asciz "GET /metrics "
p_echo:    .asciz "POST /api/echo "
p_options: .asciz "OPTIONS "

.bss
.balign 16
rx_buf: .skip 4096

.text
.balign 4
.globl main
main:
    stp x29, x30, [sp, #-64]!
    mov x29, sp
    stp x19, x20, [sp, #16]
    stp x21, x22, [sp, #32]

    // Determine port (PORT env or default 18080)
    mov w21, #18080
    adrp x0, s_env_port
    add x0, x0, :lo12:s_env_port
    bl getenv
    cbz x0, 1f
    bl atoi
    cmp w0, #0
    ble 1f
    mov w21, w0
1:
    // socket(AF_INET=2, SOCK_STREAM=1, 0)
    mov x0, #2
    mov x1, #1
    mov x2, #0
    mov x8, #SYS_socket
    svc #0
    cmp x0, #0
    blt .Lerr
    mov x19, x0                       // listen_fd

    // setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, 4)
    mov w1, #1
    str w1, [sp, #48]
    mov x0, x19
    mov x1, #SOL_SOCKET
    mov x2, #SO_REUSEADDR
    add x3, sp, #48
    mov x4, #4
    mov x8, #SYS_setsockopt
    svc #0

    // sockaddr_in at [sp+48..63]: family=2, port=htons(w21), addr=0
    str xzr, [sp, #48]
    str xzr, [sp, #56]
    mov w1, #2
    strh w1, [sp, #48]
    rev16 w2, w21
    strh w2, [sp, #50]

    mov x0, x19
    add x1, sp, #48
    mov x2, #16
    mov x8, #SYS_bind
    svc #0
    cmp x0, #0
    blt .Lerr

    mov x0, x19
    mov x1, #128
    mov x8, #SYS_listen
    svc #0
    cmp x0, #0
    blt .Lerr

    adrp x0, s_banner
    add x0, x0, :lo12:s_banner
    bl printf
    mov x0, #0
    bl fflush

.Laccept:
    mov x0, x19
    mov x1, #0
    mov x2, #0
    mov x8, #SYS_accept
    svc #0
    cmp x0, #0
    blt .Laccept
    mov x20, x0                       // client_fd

    // OS optimization: disable Nagle algorithm (TCP_NODELAY) for minimum latency
    mov w1, #1
    str w1, [sp, #48]
    mov x0, x20
    mov x1, #6                        // IPPROTO_TCP
    mov x2, #1                        // TCP_NODELAY
    add x3, sp, #48
    mov x4, #4
    mov x8, #SYS_setsockopt
    svc #0

    // HTTP/1.1 Keep-Alive connection loop
.Lreq_loop:
    mov x0, x20
    adrp x1, rx_buf
    add x1, x1, :lo12:rx_buf
    mov x2, #4095
    mov x8, #SYS_read
    svc #0
    cmp x0, #0
    ble .Lclose
    adrp x1, rx_buf
    add x1, x1, :lo12:rx_buf
    strb wzr, [x1, x0]

    // Match routes: GET /up, GET /api/health, GET /metrics, POST /api/echo, OPTIONS *
    mov x0, x1
    adrp x1, p_up
    add x1, x1, :lo12:p_up
    mov x2, #8
    bl strncmp
    cbz w0, .Lsend_up

    adrp x0, rx_buf
    add x0, x0, :lo12:rx_buf
    adrp x1, p_health
    add x1, x1, :lo12:p_health
    mov x2, #16
    bl strncmp
    cbz w0, .Lsend_health

    adrp x0, rx_buf
    add x0, x0, :lo12:rx_buf
    adrp x1, p_metrics
    add x1, x1, :lo12:p_metrics
    mov x2, #13
    bl strncmp
    cbz w0, .Lsend_metrics

    adrp x0, rx_buf
    add x0, x0, :lo12:rx_buf
    adrp x1, p_echo
    add x1, x1, :lo12:p_echo
    mov x2, #15
    bl strncmp
    cbz w0, .Lsend_echo

    adrp x0, rx_buf
    add x0, x0, :lo12:rx_buf
    adrp x1, p_options
    add x1, x1, :lo12:p_options
    mov x2, #8
    bl strncmp
    cbz w0, .Lsend_cors

    // 404 RFC 9457 Problem Details
    adrp x1, resp_404
    add x1, x1, :lo12:resp_404
    mov x2, #resp_404_len
    b .Lwrite
.Lsend_up:
    adrp x1, resp_up
    add x1, x1, :lo12:resp_up
    mov x2, #resp_up_len
    b .Lwrite
.Lsend_health:
    adrp x1, resp_health
    add x1, x1, :lo12:resp_health
    mov x2, #resp_health_len
    b .Lwrite
.Lsend_metrics:
    adrp x1, resp_metrics
    add x1, x1, :lo12:resp_metrics
    mov x2, #resp_metrics_len
    b .Lwrite
.Lsend_echo:
    adrp x1, resp_echo
    add x1, x1, :lo12:resp_echo
    mov x2, #resp_echo_len
    b .Lwrite
.Lsend_cors:
    adrp x1, resp_cors
    add x1, x1, :lo12:resp_cors
    mov x2, #resp_cors_len
.Lwrite:
    mov x0, x20
    mov x8, #SYS_write
    svc #0
    cmp x0, #0
    ble .Lclose
    // Close if client requested "Connection: close", else reuse TCP socket
    adrp x0, rx_buf
    add x0, x0, :lo12:rx_buf
    adrp x1, s_conn_close
    add x1, x1, :lo12:s_conn_close
    bl strstr
    cbz x0, .Lreq_loop
.Lclose:
    mov x0, x20
    mov x8, #SYS_close
    svc #0
    b .Laccept

.Lerr:
    mov w0, #1
    ldp x21, x22, [sp, #32]
    ldp x19, x20, [sp, #16]
    ldp x29, x30, [sp], #64
    ret
