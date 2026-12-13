// ============================================================================
//  packages/pal/targets/macos-arm64/runtime.s
//  Pure Apple Silicon (macOS ARM64) Mach-O HTTP/1.1 Runtime (zero C)
//  Build: clang -arch arm64 -o asmvel-macos-arm64 \
//           packages/pal/targets/macos-arm64/pal.s \
//           packages/pal/targets/macos-arm64/runtime.s
// ============================================================================
.section __TEXT,__cstring
s_banner:   .asciz "Asmvel v0.1.0 runtime (macos-arm64 pure assembly) listening on http://127.0.0.1:18080\n"
s_env_port: .asciz "PORT"
p_up:       .asciz "GET /up "
p_health:   .asciz "GET /api/health "

.section __TEXT,__const
resp_up:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.1.0 (macos-arm64)\r\n"
    .ascii "Connection: close\r\n"
    .ascii "Content-Length: 45\r\n\r\n"
    .ascii "{\"status\":\"ok\",\"target\":\"macos-arm64\",\"v\":1}\n"
.equ resp_up_len, . - resp_up

resp_health:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.1.0 (macos-arm64)\r\n"
    .ascii "Connection: close\r\n"
    .ascii "Content-Length: 60\r\n\r\n"
    .ascii "{\"ok\":true,\"runtime\":\"pure-asm\",\"arch\":\"arm64\",\"os\":\"macos\"}"
.equ resp_health_len, . - resp_health

resp_404:
    .ascii "HTTP/1.1 404 Not Found\r\n"
    .ascii "Content-Type: application/problem+json\r\n"
    .ascii "Server: Asmvel/0.1.0 (macos-arm64)\r\n"
    .ascii "Connection: close\r\n"
    .ascii "Content-Length: 44\r\n\r\n"
    .ascii "{\"status\":404,\"title\":\"Not Found\",\"type\":\"\"}"
.equ resp_404_len, . - resp_404

.zerofill __DATA,__bss,rx_buf,4096,4

.section __TEXT,__text
.balign 4
.globl _main
_main:
    stp x29, x30, [sp, #-64]!
    mov x29, sp
    stp x19, x20, [sp, #16]
    stp x21, x22, [sp, #32]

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
    bl _av_pal_socket_tcp
    cmp w0, #0
    blt .Lerr
    mov w19, w0

    mov w1, #1
    str w1, [sp, #48]
    mov w0, w19
    mov w1, #0xffff                   // SOL_SOCKET on Darwin
    mov w2, #0x0004                   // SO_REUSEADDR on Darwin
    add x3, sp, #48
    mov w4, #4
    bl _setsockopt

    // Darwin sockaddr_in: sin_len=16, sin_family=2 -> 0x0210
    str xzr, [sp, #48]
    str xzr, [sp, #56]
    mov w1, #0x0210
    strh w1, [sp, #48]
    rev16 w2, w21
    strh w2, [sp, #50]

    mov w0, w19
    add x1, sp, #48
    mov w2, #16
    bl _bind
    cmp w0, #0
    blt .Lerr

    mov w0, w19
    mov w1, #128
    bl _listen
    cmp w0, #0
    blt .Lerr

    adrp x0, s_banner@PAGE
    add x0, x0, s_banner@PAGEOFF
    bl _printf
    mov x0, #0
    bl _fflush

.Laccept:
    mov w0, w19
    mov x1, #0
    mov x2, #0
    bl _accept
    cmp w0, #0
    blt .Laccept
    mov w20, w0

    // Darwin optimizations: TCP_NODELAY + SO_NOSIGPIPE
    mov w1, #1
    str w1, [sp, #48]
    mov w0, w20
    mov w1, #6                        // IPPROTO_TCP
    mov w2, #1                        // TCP_NODELAY
    add x3, sp, #48
    mov w4, #4
    bl _setsockopt
    mov w0, w20
    mov w1, #0xffff                   // SOL_SOCKET
    mov w2, #0x1022                   // SO_NOSIGPIPE on Darwin
    add x3, sp, #48
    mov w4, #4
    bl _setsockopt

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

    adrp x1, resp_404@PAGE
    add x1, x1, resp_404@PAGEOFF
    mov x2, #resp_404_len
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
.Lwrite:
    mov w0, w20
    bl _av_pal_write
.Lclose:
    mov w0, w20
    bl _av_pal_close
    b .Laccept

.Lerr:
    mov w0, #1
    ldp x21, x22, [sp, #32]
    ldp x19, x20, [sp, #16]
    ldp x29, x30, [sp], #64
    ret
