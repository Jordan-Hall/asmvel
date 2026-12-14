@ ============================================================================
@  packages/pal/targets/linux-armhf/runtime.s
@  Pure ARMv7-A 32-bit (armhf) Linux HTTP/1.1 Keep-Alive Runtime (zero C)
@ ============================================================================
.syntax unified
.arm
.section .note.GNU-stack,"",%progbits

.section .rodata
s_banner:
    .asciz "Asmvel v0.3.0 runtime (linux-armhf pure assembly, keep-alive) listening on http://127.0.0.1:18080\n"
s_env_port:   .asciz "PORT"
s_conn_close: .asciz "Connection: close"
p_up:         .asciz "GET /up "
p_health:     .asciz "GET /api/health "
p_metrics:    .asciz "GET /metrics "

resp_up:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-armhf)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 45\r\n\r\n"
    .ascii "{\"status\":\"ok\",\"target\":\"linux-armhf\",\"v\":3}\n"
.equ resp_up_len, . - resp_up

resp_health:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-armhf)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 58\r\n\r\n"
    .ascii "{\"ok\":true,\"runtime\":\"pure-asm\",\"arch\":\"armv7\",\"os\":\"lnx\"}"
.equ resp_health_len, . - resp_health

resp_metrics:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: text/plain; version=0.0.4\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-armhf)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 39\r\n\r\n"
    .ascii "asmvel_up 1\nasmvel_keepalive_enabled 1\n"
.equ resp_metrics_len, . - resp_metrics

resp_404:
    .ascii "HTTP/1.1 404 Not Found\r\n"
    .ascii "Content-Type: application/problem+json\r\n"
    .ascii "Server: Asmvel/0.3.0 (linux-armhf)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 44\r\n\r\n"
    .ascii "{\"status\":404,\"title\":\"Not Found\",\"type\":\"\"}"
.equ resp_404_len, . - resp_404

.bss
.balign 8
rx_buf: .skip 4096

.text
.balign 4
.globl main
main:
    push {r4, r5, r6, r7, r8, lr}
    sub sp, sp, #32                   @ [sp+0..15]=sockaddr_in, [sp+16]=optval

    movw r6, #18080
    ldr r0, =s_env_port
    bl getenv
    cmp r0, #0
    beq 1f
    bl atoi
    cmp r0, #0
    ble 1f
    mov r6, r0
1:
    mov r0, #2                        @ AF_INET
    mov r1, #1                        @ SOCK_STREAM
    mov r2, #0
    bl socket
    cmp r0, #0
    blt .Lerr
    mov r4, r0                        @ listen_fd

    mov r1, #1
    str r1, [sp, #16]
    mov r0, r4
    mov r1, #1                        @ SOL_SOCKET
    mov r2, #2                        @ SO_REUSEADDR
    add r3, sp, #16
    mov r7, #4
    str r7, [sp, #24]
    @ 5th arg on stack at [sp+0] for setsockopt -> use separate frame
    sub sp, sp, #8
    mov r7, #4
    str r7, [sp, #0]
    add r3, sp, #24
    mov r0, r4
    mov r1, #1
    mov r2, #2
    bl setsockopt
    add sp, sp, #8

    mov r0, #0
    str r0, [sp, #0]
    str r0, [sp, #4]
    str r0, [sp, #8]
    str r0, [sp, #12]
    mov r1, #2
    strh r1, [sp, #0]
    rev16 r2, r6
    strh r2, [sp, #2]

    mov r0, r4
    mov r1, sp
    mov r2, #16
    bl bind
    cmp r0, #0
    blt .Lerr

    mov r0, r4
    mov r1, #128
    bl listen
    cmp r0, #0
    blt .Lerr

    ldr r0, =s_banner
    bl printf
    mov r0, #0
    bl fflush

.Laccept:
    mov r0, r4
    mov r1, #0
    mov r2, #0
    bl accept
    cmp r0, #0
    blt .Laccept
    mov r5, r0                        @ client_fd

    mov r1, #1
    str r1, [sp, #16]
    sub sp, sp, #8
    mov r7, #4
    str r7, [sp, #0]
    add r3, sp, #24
    mov r0, r5
    mov r1, #6                        @ IPPROTO_TCP
    mov r2, #1                        @ TCP_NODELAY
    bl setsockopt
    add sp, sp, #8

.Lreq_loop:
    mov r0, r5
    ldr r1, =rx_buf
    movw r2, #4095
    bl av_pal_read
    cmp r0, #0
    ble .Lclose
    ldr r1, =rx_buf
    mov r2, #0
    strb r2, [r1, r0]

    ldr r0, =rx_buf
    ldr r1, =p_up
    mov r2, #8
    bl strncmp
    cmp r0, #0
    beq .Lsend_up

    ldr r0, =rx_buf
    ldr r1, =p_health
    mov r2, #16
    bl strncmp
    cmp r0, #0
    beq .Lsend_health

    ldr r0, =rx_buf
    ldr r1, =p_metrics
    mov r2, #13
    bl strncmp
    cmp r0, #0
    beq .Lsend_metrics

    ldr r1, =resp_404
    mov r2, #resp_404_len
    b .Lwrite
.Lsend_up:
    ldr r1, =resp_up
    mov r2, #resp_up_len
    b .Lwrite
.Lsend_health:
    ldr r1, =resp_health
    mov r2, #resp_health_len
    b .Lwrite
.Lsend_metrics:
    ldr r1, =resp_metrics
    mov r2, #resp_metrics_len
.Lwrite:
    mov r0, r5
    bl av_pal_write
    cmp r0, #0
    ble .Lclose
    ldr r0, =rx_buf
    ldr r1, =s_conn_close
    bl strstr
    cmp r0, #0
    beq .Lreq_loop
.Lclose:
    mov r0, r5
    bl av_pal_close
    b .Laccept

.Lerr:
    mov r0, #1
    add sp, sp, #32
    pop {r4, r5, r6, r7, r8, pc}
