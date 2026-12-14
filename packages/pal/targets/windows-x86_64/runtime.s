# ============================================================================
#  packages/pal/targets/windows-x86_64/runtime.s
#  Pure Windows x86-64 (PE-COFF, Win64 ABI) HTTP/1.1 Runtime (zero C)
#  Build: gcc -Wl,-s -o asmvel-win64.exe \
#           packages/pal/targets/windows-x86_64/pal.s \
#           packages/pal/targets/windows-x86_64/runtime.s -lws2_32 -lbcrypt
# ============================================================================
.intel_syntax noprefix

.section .rodata
s_banner:     .asciz "Asmvel v0.3.0 runtime (windows-x86_64 pure assembly, keep-alive) listening on http://127.0.0.1:18080\n"
s_env_port:   .asciz "PORT"
s_conn_close: .asciz "Connection: close"
p_up:         .asciz "GET /up "
p_health:     .asciz "GET /api/health "
p_metrics:    .asciz "GET /metrics "
p_echo:       .asciz "POST /api/echo "
p_options:    .asciz "OPTIONS "

resp_up:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (windows-x86_64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 48\r\n\r\n"
    .ascii "{\"status\":\"ok\",\"target\":\"windows-x86_64\",\"v\":3}\n"
.equ resp_up_len, . - resp_up

resp_health:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (windows-x86_64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 61\r\n\r\n"
    .ascii "{\"ok\":true,\"runtime\":\"pure-asm\",\"arch\":\"x86_64\",\"os\":\"win64\"}"
.equ resp_health_len, . - resp_health

resp_metrics:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: text/plain; version=0.0.4\r\n"
    .ascii "Server: Asmvel/0.3.0 (windows-x86_64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 39\r\n\r\n"
    .ascii "asmvel_up 1\nasmvel_keepalive_enabled 1\n"
.equ resp_metrics_len, . - resp_metrics

resp_echo:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (windows-x86_64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 61\r\n\r\n"
    .ascii "{\"ok\":true,\"echo\":true,\"method\":\"POST\",\"runtime\":\"pure-asm\"}\n"
.equ resp_echo_len, . - resp_echo

resp_cors:
    .ascii "HTTP/1.1 204 No Content\r\n"
    .ascii "Access-Control-Allow-Origin: *\r\n"
    .ascii "Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS\r\n"
    .ascii "Access-Control-Allow-Headers: Content-Type, Authorization\r\n"
    .ascii "Server: Asmvel/0.3.0 (windows-x86_64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 0\r\n\r\n"
.equ resp_cors_len, . - resp_cors

resp_404:
    .ascii "HTTP/1.1 404 Not Found\r\n"
    .ascii "Content-Type: application/problem+json\r\n"
    .ascii "Server: Asmvel/0.3.0 (windows-x86_64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 44\r\n\r\n"
    .ascii "{\"status\":404,\"title\":\"Not Found\",\"type\":\"\"}"
.equ resp_404_len, . - resp_404

.bss
.balign 16
rx_buf: .skip 4096

.text
.globl main
main:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    # 4 pushes + ret = 40; sub 72 -> 112 (16-byte aligned!)
    # [0..31] Win64 shadow space, [32..39] 5th arg, [48..63] sockaddr_in / optval
    sub rsp, 72

    call av_pal_net_init
    test eax, eax
    jnz .Lerr

    mov r13d, 18080
    lea rcx, [rip + s_env_port]
    call getenv
    test rax, rax
    jz 1f
    mov rcx, rax
    call atoi
    test eax, eax
    jle 1f
    mov r13d, eax
1:
    call av_pal_socket_tcp
    cmp rax, -1
    je .Lerr
    mov rbx, rax                      # listen SOCKET

    mov dword ptr [rsp + 48], 1
    mov rcx, rbx
    mov edx, 0xffff                   # SOL_SOCKET
    mov r8d, 0x0004                   # SO_REUSEADDR
    lea r9, [rsp + 48]
    mov dword ptr [rsp + 32], 4       # 5th arg
    call setsockopt

    mov qword ptr [rsp + 48], 0
    mov qword ptr [rsp + 56], 0
    mov word ptr [rsp + 48], 2        # AF_INET
    mov eax, r13d
    xchg al, ah
    mov word ptr [rsp + 50], ax

    mov rcx, rbx
    lea rdx, [rsp + 48]
    mov r8d, 16
    call bind
    test eax, eax
    jnz .Lerr

    mov rcx, rbx
    mov edx, 128
    call listen
    test eax, eax
    jnz .Lerr

    lea rcx, [rip + s_banner]
    call printf
    xor ecx, ecx
    call fflush

.Laccept:
    mov rcx, rbx
    xor edx, edx
    xor r8d, r8d
    call accept
    cmp rax, -1
    je .Laccept
    mov r12, rax                      # client SOCKET

    # Win64 Winsock2 optimization: TCP_NODELAY
    mov dword ptr [rsp + 48], 1
    mov rcx, r12
    mov edx, 6                        # IPPROTO_TCP
    mov r8d, 1                        # TCP_NODELAY
    lea r9, [rsp + 48]
    mov dword ptr [rsp + 32], 4
    call setsockopt

    # HTTP/1.1 Keep-Alive connection loop
.Lreq_loop:
    mov rcx, r12
    lea rdx, [rip + rx_buf]
    mov r8d, 4095
    call av_pal_read
    test eax, eax
    jle .Lclose
    movsxd rax, eax
    lea rcx, [rip + rx_buf]
    mov byte ptr [rcx + rax], 0

    lea rdx, [rip + p_up]
    mov r8d, 8
    call strncmp
    test eax, eax
    jz .Lsend_up

    lea rcx, [rip + rx_buf]
    lea rdx, [rip + p_health]
    mov r8d, 16
    call strncmp
    test eax, eax
    jz .Lsend_health

    lea rcx, [rip + rx_buf]
    lea rdx, [rip + p_metrics]
    mov r8d, 13
    call strncmp
    test eax, eax
    jz .Lsend_metrics

    lea rcx, [rip + rx_buf]
    lea rdx, [rip + p_echo]
    mov r8d, 15
    call strncmp
    test eax, eax
    jz .Lsend_echo

    lea rcx, [rip + rx_buf]
    lea rdx, [rip + p_options]
    mov r8d, 8
    call strncmp
    test eax, eax
    jz .Lsend_cors

    lea rdx, [rip + resp_404]
    mov r8d, resp_404_len
    jmp .Lwrite
.Lsend_up:
    lea rdx, [rip + resp_up]
    mov r8d, resp_up_len
    jmp .Lwrite
.Lsend_health:
    lea rdx, [rip + resp_health]
    mov r8d, resp_health_len
    jmp .Lwrite
.Lsend_metrics:
    lea rdx, [rip + resp_metrics]
    mov r8d, resp_metrics_len
    jmp .Lwrite
.Lsend_echo:
    lea rdx, [rip + resp_echo]
    mov r8d, resp_echo_len
    jmp .Lwrite
.Lsend_cors:
    lea rdx, [rip + resp_cors]
    mov r8d, resp_cors_len
.Lwrite:
    mov rcx, r12
    call av_pal_write
    test eax, eax
    jle .Lclose
    lea rcx, [rip + rx_buf]
    lea rdx, [rip + s_conn_close]
    call strstr
    test rax, rax
    jz .Lreq_loop
.Lclose:
    mov rcx, r12
    call av_pal_close
    jmp .Laccept

.Lerr:
    mov eax, 1
    add rsp, 72
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
