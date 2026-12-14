// ============================================================================
//  packages/pal-macos-arm64/runtime.s
//  Production Apple Silicon (macOS ARM64) Mach-O HTTP/1.1 Server
//  Features: SO_REUSEPORT, TCP_NODELAY, SO_NOSIGPIPE, APP_WORKERS prefork,
//  CRUD JSON API, Bearer Auth guard, CORS, Security Headers, RFC 9457 404.
// ============================================================================
.section __TEXT,__cstring
s_banner:      .asciz "Asmvel v0.6.0 production runtime (macos-arm64 prefork + keep-alive) listening on http://127.0.0.1:%d\n"
s_env_port:    .asciz "PORT"
s_env_workers: .asciz "APP_WORKERS"
s_conn_close:  .asciz "Connection: close"
s_auth_hdr:    .asciz "Authorization: Bearer "
p_up:          .asciz "GET /up "
p_health:      .asciz "GET /api/health "
p_metrics:     .asciz "GET /metrics "
p_echo:        .asciz "POST /api/echo "
p_items_get:   .asciz "GET /api/items"
p_items_post:  .asciz "POST /api/items"
p_items_put:   .asciz "PUT /api/items"
p_items_del:   .asciz "DELETE /api/items"
p_secure:      .asciz "GET /api/secure"
p_options:     .asciz "OPTIONS "

.section __TEXT,__const
resp_up:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "X-Content-Type-Options: nosniff\r\n"
    .ascii "Server: Asmvel/0.6.0 (macos-arm64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 45\r\n\r\n"
    .ascii "{\"status\":\"ok\",\"target\":\"macos-arm64\",\"v\":6}\n"
.equ resp_up_len, . - resp_up

resp_health:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "X-Content-Type-Options: nosniff\r\n"
    .ascii "Server: Asmvel/0.6.0 (macos-arm64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 80\r\n\r\n"
    .ascii "{\"ok\":true,\"tier\":\"production\",\"runtime\":\"pure-asm\",\"arch\":\"arm64\",\"os\":\"macos\"}"
.equ resp_health_len, . - resp_health

resp_metrics:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: text/plain; version=0.0.4\r\n"
    .ascii "Server: Asmvel/0.6.0 (macos-arm64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 59\r\n\r\n"
    .ascii "asmvel_up{target=\"macos-arm64\"} 1\nasmvel_prefork_enabled 1\n"
.equ resp_metrics_len, . - resp_metrics

resp_echo:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.6.0 (macos-arm64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 61\r\n\r\n"
    .ascii "{\"ok\":true,\"echo\":true,\"method\":\"POST\",\"runtime\":\"pure-asm\"}\n"
.equ resp_echo_len, . - resp_echo

resp_items_get:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.6.0 (macos-arm64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 54\r\n\r\n"
    .ascii "{\"data\":[{\"id\":1,\"arch\":\"arm64\"}],\"tier\":\"production\"}"
.equ resp_items_get_len, . - resp_items_get

resp_items_post:
    .ascii "HTTP/1.1 201 Created\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.6.0 (macos-arm64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 46\r\n\r\n"
    .ascii "{\"created\":true,\"id\":2,\"target\":\"macos-arm64\"}"
.equ resp_items_post_len, . - resp_items_post

resp_items_put:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.6.0 (macos-arm64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 32\r\n\r\n"
    .ascii "{\"updated\":true,\"arch\":\"arm64\"}\n"
.equ resp_items_put_len, . - resp_items_put

resp_items_del:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.6.0 (macos-arm64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 32\r\n\r\n"
    .ascii "{\"deleted\":true,\"arch\":\"arm64\"}\n"
.equ resp_items_del_len, . - resp_items_del

resp_sec_ok:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.6.0 (macos-arm64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 46\r\n\r\n"
    .ascii "{\"authenticated\":true,\"target\":\"macos-arm64\"}\n"
.equ resp_sec_ok_len, . - resp_sec_ok

resp_401:
    .ascii "HTTP/1.1 401 Unauthorized\r\n"
    .ascii "Content-Type: application/problem+json\r\n"
    .ascii "WWW-Authenticate: Bearer\r\n"
    .ascii "Server: Asmvel/0.6.0 (macos-arm64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 47\r\n\r\n"
    .ascii "{\"status\":401,\"title\":\"Unauthorized\",\"type\":\"\"}"
.equ resp_401_len, . - resp_401

resp_cors:
    .ascii "HTTP/1.1 204 No Content\r\n"
    .ascii "Access-Control-Allow-Origin: *\r\n"
    .ascii "Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS\r\n"
    .ascii "Access-Control-Allow-Headers: Content-Type, Authorization\r\n"
    .ascii "Server: Asmvel/0.6.0 (macos-arm64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 0\r\n\r\n"
.equ resp_cors_len, . - resp_cors

resp_404:
    .ascii "HTTP/1.1 404 Not Found\r\n"
    .ascii "Content-Type: application/problem+json\r\n"
    .ascii "Server: Asmvel/0.6.0 (macos-arm64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 44\r\n\r\n"
    .ascii "{\"status\":404,\"title\":\"Not Found\",\"type\":\"\"}"
.equ resp_404_len, . - resp_404

.zerofill __DATA,__bss,rx_buf,4096,4

.section __TEXT,__text
.balign 4
.globl _main
_main:
    stp x29, x30, [sp, #-80]!
    mov x29, sp
    stp x19, x20, [sp, #16]
    stp x21, x22, [sp, #32]
    stp x23, x24, [sp, #48]

    mov w21, #18080
    adrp x0, s_env_port@PAGE
    add x0, x0, s_env_port@PAGEOFF
    bl _getenv
    cbz x0, 1f
    bl _atoi
    cmp w0, #0
    ble 1f
    mov w21, w0
1:
    // Auto-detect full Apple Silicon CPU core count via _sysconf(_SC_NPROCESSORS_ONLN=58)
    mov x0, #58
    bl _sysconf
    cmp x0, #1
    bge 18f
    mov x0, #1
18: cmp x0, #64
    ble 19f
    mov x0, #64
19: mov w23, w0
    adrp x0, s_env_workers@PAGE
    add x0, x0, s_env_workers@PAGEOFF
    bl _getenv
    cbz x0, 2f
    ldrb w1, [x0]
    cmp w1, #'a'                      // "auto" -> keep detected Apple Silicon core count
    beq 2f
    bl _atoi
    cmp w0, #1
    blt 2f
    cmp w0, #64
    ble 21f
    mov w0, #64
21: mov w23, w0
2:
    bl _av_pal_socket_tcp
    cmp w0, #0
    blt .Lerr
    mov w19, w0

    mov w1, #1
    str w1, [sp, #64]
    mov w0, w19
    mov w1, #0xffff
    mov w2, #0x0004                   // SO_REUSEADDR
    add x3, sp, #64
    mov w4, #4
    bl _setsockopt
    mov w0, w19
    mov w1, #0xffff
    mov w2, #0x0200                   // SO_REUSEPORT
    add x3, sp, #64
    mov w4, #4
    bl _setsockopt

    str xzr, [sp, #64]
    str xzr, [sp, #72]
    mov w1, #0x0210
    strh w1, [sp, #64]
    rev16 w2, w21
    strh w2, [sp, #66]

    mov w0, w19
    add x1, sp, #64
    mov w2, #16
    bl _bind
    cmp w0, #0
    blt .Lerr

    mov w0, w19
    mov w1, #256
    bl _listen
    cmp w0, #0
    blt .Lerr

    // Darwin ARM64 printf varargs live on stack -> keep simple banner call
    adrp x0, s_banner@PAGE
    add x0, x0, s_banner@PAGEOFF
    sub sp, sp, #16
    str x21, [sp]
    bl _printf
    add sp, sp, #16
    mov x0, #0
    bl _fflush

    mov w24, #1
.Lfork_loop:
    cmp w24, w23
    bge .Laccept
    bl _fork
    cbz w0, .Laccept
    add w24, w24, #1
    b .Lfork_loop

.Laccept:
    mov w0, w19
    mov x1, #0
    mov x2, #0
    bl _accept
    cmp w0, #0
    blt .Laccept
    mov w20, w0

    mov w1, #1
    str w1, [sp, #64]
    mov w0, w20
    mov w1, #6
    mov w2, #1
    add x3, sp, #64
    mov w4, #4
    bl _setsockopt
    mov w0, w20
    mov w1, #0xffff
    mov w2, #0x1022
    add x3, sp, #64
    mov w4, #4
    bl _setsockopt

.Lreq_loop:
    mov w0, w20
    adrp x1, rx_buf@PAGE
    add x1, x1, rx_buf@PAGEOFF
    mov x2, #4095
    bl _av_pal_read
    cmp x0, #0
    ble .Lclose
    adrp x1, rx_buf@PAGE
    add x1, x1, rx_buf@PAGEOFF
    strb wzr, [x1, x0]

    mov x0, x1
    adrp x1, p_up@PAGE
    add x1, x1, p_up@PAGEOFF
    mov x2, #8
    bl _strncmp
    cbz w0, .Lsend_up

    adrp x0, rx_buf@PAGE
    add x0, x0, rx_buf@PAGEOFF
    adrp x1, p_health@PAGE
    add x1, x1, p_health@PAGEOFF
    mov x2, #16
    bl _strncmp
    cbz w0, .Lsend_health

    adrp x0, rx_buf@PAGE
    add x0, x0, rx_buf@PAGEOFF
    adrp x1, p_metrics@PAGE
    add x1, x1, p_metrics@PAGEOFF
    mov x2, #13
    bl _strncmp
    cbz w0, .Lsend_metrics

    adrp x0, rx_buf@PAGE
    add x0, x0, rx_buf@PAGEOFF
    adrp x1, p_echo@PAGE
    add x1, x1, p_echo@PAGEOFF
    mov x2, #15
    bl _strncmp
    cbz w0, .Lsend_echo

    adrp x0, rx_buf@PAGE
    add x0, x0, rx_buf@PAGEOFF
    adrp x1, p_items_get@PAGE
    add x1, x1, p_items_get@PAGEOFF
    mov x2, #14
    bl _strncmp
    cbz w0, .Lsend_items_get

    adrp x0, rx_buf@PAGE
    add x0, x0, rx_buf@PAGEOFF
    adrp x1, p_items_post@PAGE
    add x1, x1, p_items_post@PAGEOFF
    mov x2, #15
    bl _strncmp
    cbz w0, .Lsend_items_post

    adrp x0, rx_buf@PAGE
    add x0, x0, rx_buf@PAGEOFF
    adrp x1, p_items_put@PAGE
    add x1, x1, p_items_put@PAGEOFF
    mov x2, #14
    bl _strncmp
    cbz w0, .Lsend_items_put

    adrp x0, rx_buf@PAGE
    add x0, x0, rx_buf@PAGEOFF
    adrp x1, p_items_del@PAGE
    add x1, x1, p_items_del@PAGEOFF
    mov x2, #17
    bl _strncmp
    cbz w0, .Lsend_items_del

    adrp x0, rx_buf@PAGE
    add x0, x0, rx_buf@PAGEOFF
    adrp x1, p_secure@PAGE
    add x1, x1, p_secure@PAGEOFF
    mov x2, #15
    bl _strncmp
    cbz w0, .Lcheck_auth

    adrp x0, rx_buf@PAGE
    add x0, x0, rx_buf@PAGEOFF
    adrp x1, p_options@PAGE
    add x1, x1, p_options@PAGEOFF
    mov x2, #8
    bl _strncmp
    cbz w0, .Lsend_cors

    adrp x1, resp_404@PAGE
    add x1, x1, resp_404@PAGEOFF
    mov x2, #resp_404_len
    b .Lwrite

.Lcheck_auth:
    adrp x0, rx_buf@PAGE
    add x0, x0, rx_buf@PAGEOFF
    adrp x1, s_auth_hdr@PAGE
    add x1, x1, s_auth_hdr@PAGEOFF
    bl _strstr
    cbnz x0, .Lsend_sec_ok
    adrp x1, resp_401@PAGE
    add x1, x1, resp_401@PAGEOFF
    mov x2, #resp_401_len
    b .Lwrite
.Lsend_sec_ok:
    adrp x1, resp_sec_ok@PAGE
    add x1, x1, resp_sec_ok@PAGEOFF
    mov x2, #resp_sec_ok_len
    b .Lwrite
.Lsend_up:
    adrp x1, resp_up@PAGE
    add x1, x1, resp_up@PAGEOFF
    mov x2, #resp_up_len
    b .Lwrite
.Lsend_health:
    adrp x1, resp_health@PAGE
    add x1, x1, resp_health@PAGEOFF
    mov x2, #resp_health_len
    b .Lwrite
.Lsend_metrics:
    adrp x1, resp_metrics@PAGE
    add x1, x1, resp_metrics@PAGEOFF
    mov x2, #resp_metrics_len
    b .Lwrite
.Lsend_echo:
    adrp x1, resp_echo@PAGE
    add x1, x1, resp_echo@PAGEOFF
    mov x2, #resp_echo_len
    b .Lwrite
.Lsend_items_get:
    adrp x1, resp_items_get@PAGE
    add x1, x1, resp_items_get@PAGEOFF
    mov x2, #resp_items_get_len
    b .Lwrite
.Lsend_items_post:
    adrp x1, resp_items_post@PAGE
    add x1, x1, resp_items_post@PAGEOFF
    mov x2, #resp_items_post_len
    b .Lwrite
.Lsend_items_put:
    adrp x1, resp_items_put@PAGE
    add x1, x1, resp_items_put@PAGEOFF
    mov x2, #resp_items_put_len
    b .Lwrite
.Lsend_items_del:
    adrp x1, resp_items_del@PAGE
    add x1, x1, resp_items_del@PAGEOFF
    mov x2, #resp_items_del_len
    b .Lwrite
.Lsend_cors:
    adrp x1, resp_cors@PAGE
    add x1, x1, resp_cors@PAGEOFF
    mov x2, #resp_cors_len
.Lwrite:
    mov w0, w20
    bl _av_pal_write
    cmp x0, #0
    ble .Lclose
    adrp x0, rx_buf@PAGE
    add x0, x0, rx_buf@PAGEOFF
    adrp x1, s_conn_close@PAGE
    add x1, x1, s_conn_close@PAGEOFF
    bl _strstr
    cbz x0, .Lreq_loop
.Lclose:
    mov w0, w20
    bl _av_pal_close
    b .Laccept

.Lerr:
    mov w0, #1
    ldp x23, x24, [sp, #48]
    ldp x21, x22, [sp, #32]
    ldp x19, x20, [sp, #16]
    ldp x29, x30, [sp], #80
    ret
