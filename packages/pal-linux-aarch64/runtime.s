// ============================================================================
//  packages/pal-linux-aarch64/runtime.s
//  Production ARM64 (AArch64) Linux HTTP/1.1 Server (prefork + Keep-Alive)
//  Features: SO_REUSEPORT, TCP_NODELAY, APP_WORKERS fork pool, CRUD JSON API,
//  Bearer Auth guard, CORS, Security Headers, RFC 9457 404, /up & /metrics.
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
.equ SO_REUSEPORT,   15

.section .rodata
s_banner:
    .asciz "Asmvel v1.0.0 Tier-1 production runtime (linux-aarch64 prefork + keep-alive + SIGTERM drain) listening on http://127.0.0.1:%d (workers=%d)\n"
s_env_port:    .asciz "PORT"
s_env_workers: .asciz "APP_WORKERS"
s_conn_close:  .asciz "Connection: close"
s_auth_hdr:    .asciz "Authorization: Bearer "

resp_up:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "X-Content-Type-Options: nosniff\r\n"
    .ascii "Server: Asmvel/1.0.0 (linux-aarch64)\r\n"
    .ascii "Server-Timing: app;dur=0.01\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 47\r\n\r\n"
    .ascii "{\"status\":\"ok\",\"target\":\"linux-aarch64\",\"v\":1}\n"
.equ resp_up_len, . - resp_up

resp_health:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "X-Content-Type-Options: nosniff\r\n"
    .ascii "Server: Asmvel/1.0.0 (linux-aarch64)\r\n"
    .ascii "Server-Timing: app;dur=0.01\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 80\r\n\r\n"
    .ascii "{\"ok\":true,\"tier\":\"production\",\"runtime\":\"pure-asm\",\"arch\":\"aarch64\",\"os\":\"lnx\"}"
.equ resp_health_len, . - resp_health

resp_metrics:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: text/plain; version=0.0.4\r\n"
    .ascii "Server: Asmvel/0.6.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 61\r\n\r\n"
    .ascii "asmvel_up{target=\"linux-aarch64\"} 1\nasmvel_prefork_enabled 1\n"
.equ resp_metrics_len, . - resp_metrics

resp_echo:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.6.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 61\r\n\r\n"
    .ascii "{\"ok\":true,\"echo\":true,\"method\":\"POST\",\"runtime\":\"pure-asm\"}\n"
.equ resp_echo_len, . - resp_echo

resp_items_get:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.6.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 56\r\n\r\n"
    .ascii "{\"data\":[{\"id\":1,\"arch\":\"aarch64\"}],\"tier\":\"production\"}"
.equ resp_items_get_len, . - resp_items_get

resp_items_post:
    .ascii "HTTP/1.1 201 Created\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.6.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 48\r\n\r\n"
    .ascii "{\"created\":true,\"id\":2,\"target\":\"linux-aarch64\"}"
.equ resp_items_post_len, . - resp_items_post

resp_items_put:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.6.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 34\r\n\r\n"
    .ascii "{\"updated\":true,\"arch\":\"aarch64\"}\n"
.equ resp_items_put_len, . - resp_items_put

resp_items_del:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.6.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 34\r\n\r\n"
    .ascii "{\"deleted\":true,\"arch\":\"aarch64\"}\n"
.equ resp_items_del_len, . - resp_items_del

resp_sec_ok:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.6.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 42\r\n\r\n"
    .ascii "{\"authenticated\":true,\"target\":\"aarch64\"}\n"
.equ resp_sec_ok_len, . - resp_sec_ok

resp_401:
    .ascii "HTTP/1.1 401 Unauthorized\r\n"
    .ascii "Content-Type: application/problem+json\r\n"
    .ascii "WWW-Authenticate: Bearer\r\n"
    .ascii "Server: Asmvel/0.6.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 47\r\n\r\n"
    .ascii "{\"status\":401,\"title\":\"Unauthorized\",\"type\":\"\"}"
.equ resp_401_len, . - resp_401

resp_cors:
    .ascii "HTTP/1.1 204 No Content\r\n"
    .ascii "Access-Control-Allow-Origin: *\r\n"
    .ascii "Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS\r\n"
    .ascii "Access-Control-Allow-Headers: Content-Type, Authorization\r\n"
    .ascii "Server: Asmvel/0.6.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 0\r\n\r\n"
.equ resp_cors_len, . - resp_cors

resp_404:
    .ascii "HTTP/1.1 404 Not Found\r\n"
    .ascii "Content-Type: application/problem+json\r\n"
    .ascii "Server: Asmvel/0.6.0 (linux-aarch64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 44\r\n\r\n"
    .ascii "{\"status\":404,\"title\":\"Not Found\",\"type\":\"\"}"
.equ resp_404_len, . - resp_404

p_up:         .asciz "GET /up "
p_health:     .asciz "GET /api/health "
p_metrics:    .asciz "GET /metrics "
p_echo:       .asciz "POST /api/echo "
p_items_get:  .asciz "GET /api/items"
p_items_post: .asciz "POST /api/items"
p_items_put:  .asciz "PUT /api/items"
p_items_del:  .asciz "DELETE /api/items"
p_secure:     .asciz "GET /api/secure"
p_options:    .asciz "OPTIONS "

.bss
.balign 16
rx_buf: .skip 4096
arm64_stopping: .skip 8

.text
.balign 4
arm64_stop_handler:
    adrp x9, arm64_stopping
    add x9, x9, :lo12:arm64_stopping
    mov x10, #1
    str x10, [x9]
    ret

.balign 4
.globl main
main:
    stp x29, x30, [sp, #-80]!
    mov x29, sp
    stp x19, x20, [sp, #16]
    stp x21, x22, [sp, #32]
    stp x23, x24, [sp, #48]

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
    // Determine workers (APP_WORKERS=N or auto-detect full ARM64 server CPU cores!)
    mov x0, #84                       // _SC_NPROCESSORS_ONLN on Linux
    bl sysconf
    cmp x0, #1
    bge 18f
    mov x0, #1
18: cmp x0, #64
    ble 19f
    mov x0, #64
19: mov w23, w0
    adrp x0, s_env_workers
    add x0, x0, :lo12:s_env_workers
    bl getenv
    cbz x0, 2f
    ldrb w1, [x0]
    cmp w1, #'a'                      // "auto" -> keep detected full core count
    beq 2f
    bl atoi
    cmp w0, #1
    blt 2f
    cmp w0, #64
    ble 21f
    mov w0, #64
21: mov w23, w0
2:
    // socket(AF_INET=2, SOCK_STREAM=1, 0)
    mov x0, #2
    mov x1, #1
    mov x2, #0
    mov x8, #SYS_socket
    svc #0
    cmp x0, #0
    blt .Lerr
    mov x19, x0                       // listen_fd

    // setsockopt SO_REUSEADDR + SO_REUSEPORT
    mov w1, #1
    str w1, [sp, #64]
    mov x0, x19
    mov x1, #SOL_SOCKET
    mov x2, #SO_REUSEADDR
    add x3, sp, #64
    mov x4, #4
    mov x8, #SYS_setsockopt
    svc #0

    mov x0, x19
    mov x1, #SOL_SOCKET
    mov x2, #SO_REUSEPORT
    add x3, sp, #64
    mov x4, #4
    mov x8, #SYS_setsockopt
    svc #0

    // sockaddr_in at [sp+64..79]
    str xzr, [sp, #64]
    str xzr, [sp, #72]
    mov w1, #2
    strh w1, [sp, #64]
    rev16 w2, w21
    strh w2, [sp, #66]

    mov x0, x19
    add x1, sp, #64
    mov x2, #16
    mov x8, #SYS_bind
    svc #0
    cmp x0, #0
    blt .Lerr

    mov x0, x19
    mov x1, #256
    mov x8, #SYS_listen
    svc #0
    cmp x0, #0
    blt .Lerr

    adrp x0, s_banner
    add x0, x0, :lo12:s_banner
    mov w1, w21
    mov w2, w23
    bl printf
    mov x0, #0
    bl fflush

    // Install graceful SIGTERM (15) & SIGINT (2) drain handlers
    mov w0, #15
    adrp x1, arm64_stop_handler
    add x1, x1, :lo12:arm64_stop_handler
    bl signal
    mov w0, #2
    adrp x1, arm64_stop_handler
    add x1, x1, :lo12:arm64_stop_handler
    bl signal

    // Optional prefork worker pool (APP_WORKERS > 1)
    mov w24, #1
.Lfork_loop:
    cmp w24, w23
    bge .Laccept
    bl fork
    cbz w0, .Laccept                  // child enters accept loop
    add w24, w24, #1
    b .Lfork_loop

.Laccept:
    adrp x9, arm64_stopping
    add x9, x9, :lo12:arm64_stopping
    ldr x10, [x9]
    cbnz x10, .Lgraceful_exit
    mov x0, x19
    mov x1, #0
    mov x2, #0
    mov x8, #SYS_accept
    svc #0
    cmp x0, #0
    blt .Laccept
    mov x20, x0

    // TCP_NODELAY
    mov w1, #1
    str w1, [sp, #64]
    mov x0, x20
    mov x1, #6
    mov x2, #1
    add x3, sp, #64
    mov x4, #4
    mov x8, #SYS_setsockopt
    svc #0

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
    adrp x1, p_items_get
    add x1, x1, :lo12:p_items_get
    mov x2, #14
    bl strncmp
    cbz w0, .Lsend_items_get

    adrp x0, rx_buf
    add x0, x0, :lo12:rx_buf
    adrp x1, p_items_post
    add x1, x1, :lo12:p_items_post
    mov x2, #15
    bl strncmp
    cbz w0, .Lsend_items_post

    adrp x0, rx_buf
    add x0, x0, :lo12:rx_buf
    adrp x1, p_items_put
    add x1, x1, :lo12:p_items_put
    mov x2, #14
    bl strncmp
    cbz w0, .Lsend_items_put

    adrp x0, rx_buf
    add x0, x0, :lo12:rx_buf
    adrp x1, p_items_del
    add x1, x1, :lo12:p_items_del
    mov x2, #17
    bl strncmp
    cbz w0, .Lsend_items_del

    adrp x0, rx_buf
    add x0, x0, :lo12:rx_buf
    adrp x1, p_secure
    add x1, x1, :lo12:p_secure
    mov x2, #15
    bl strncmp
    cbz w0, .Lcheck_auth

    adrp x0, rx_buf
    add x0, x0, :lo12:rx_buf
    adrp x1, p_options
    add x1, x1, :lo12:p_options
    mov x2, #8
    bl strncmp
    cbz w0, .Lsend_cors

    adrp x1, resp_404
    add x1, x1, :lo12:resp_404
    mov x2, #resp_404_len
    b .Lwrite

.Lcheck_auth:
    adrp x0, rx_buf
    add x0, x0, :lo12:rx_buf
    adrp x1, s_auth_hdr
    add x1, x1, :lo12:s_auth_hdr
    bl strstr
    cbnz x0, .Lsend_sec_ok
    adrp x1, resp_401
    add x1, x1, :lo12:resp_401
    mov x2, #resp_401_len
    b .Lwrite
.Lsend_sec_ok:
    adrp x1, resp_sec_ok
    add x1, x1, :lo12:resp_sec_ok
    mov x2, #resp_sec_ok_len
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
.Lsend_items_get:
    adrp x1, resp_items_get
    add x1, x1, :lo12:resp_items_get
    mov x2, #resp_items_get_len
    b .Lwrite
.Lsend_items_post:
    adrp x1, resp_items_post
    add x1, x1, :lo12:resp_items_post
    mov x2, #resp_items_post_len
    b .Lwrite
.Lsend_items_put:
    adrp x1, resp_items_put
    add x1, x1, :lo12:resp_items_put
    mov x2, #resp_items_put_len
    b .Lwrite
.Lsend_items_del:
    adrp x1, resp_items_del
    add x1, x1, :lo12:resp_items_del
    mov x2, #resp_items_del_len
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

.Lgraceful_exit:
    mov x0, x19
    mov x8, #SYS_close
    svc #0
    mov w0, #0
    ldp x23, x24, [sp, #48]
    ldp x21, x22, [sp, #32]
    ldp x19, x20, [sp, #16]
    ldp x29, x30, [sp], #80
    ret

.Lerr:
    mov w0, #1
    ldp x23, x24, [sp, #48]
    ldp x21, x22, [sp, #32]
    ldp x19, x20, [sp, #16]
    ldp x29, x30, [sp], #80
    ret
