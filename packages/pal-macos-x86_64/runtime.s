# ============================================================================
#  packages/pal/targets/macos-x86_64/runtime.s
#  Pure macOS Intel x86-64 Mach-O HTTP/1.1 Runtime (zero C)
#  Build: clang -arch x86_64 -o asmvel-macos-x86_64 \
#           packages/pal/targets/macos-x86_64/pal.s \
#           packages/pal/targets/macos-x86_64/runtime.s
# ============================================================================
.intel_syntax noprefix

.section __TEXT,__cstring
s_banner:     .asciz "Asmvel v0.3.0 runtime (macos-x86_64 pure assembly, keep-alive) listening on http://127.0.0.1:18080\n"
s_env_port:   .asciz "PORT"
s_conn_close: .asciz "Connection: close"
p_up:         .asciz "GET /up "
p_health:     .asciz "GET /api/health "
p_metrics:    .asciz "GET /metrics "
p_echo:       .asciz "POST /api/echo "
p_options:    .asciz "OPTIONS "

.section __TEXT,__const
resp_up:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (macos-x86_64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 46\r\n\r\n"
    .ascii "{\"status\":\"ok\",\"target\":\"macos-x86_64\",\"v\":3}\n"
.equ resp_up_len, . - resp_up

resp_health:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (macos-x86_64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 61\r\n\r\n"
    .ascii "{\"ok\":true,\"runtime\":\"pure-asm\",\"arch\":\"x86_64\",\"os\":\"macos\"}"
.equ resp_health_len, . - resp_health

resp_metrics:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: text/plain; version=0.0.4\r\n"
    .ascii "Server: Asmvel/0.3.0 (macos-x86_64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 39\r\n\r\n"
    .ascii "asmvel_up 1\nasmvel_keepalive_enabled 1\n"
.equ resp_metrics_len, . - resp_metrics

resp_echo:
    .ascii "HTTP/1.1 200 OK\r\n"
    .ascii "Content-Type: application/json\r\n"
    .ascii "Server: Asmvel/0.3.0 (macos-x86_64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 61\r\n\r\n"
    .ascii "{\"ok\":true,\"echo\":true,\"method\":\"POST\",\"runtime\":\"pure-asm\"}\n"
.equ resp_echo_len, . - resp_echo

resp_cors:
    .ascii "HTTP/1.1 204 No Content\r\n"
    .ascii "Access-Control-Allow-Origin: *\r\n"
    .ascii "Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS\r\n"
    .ascii "Access-Control-Allow-Headers: Content-Type, Authorization\r\n"
    .ascii "Server: Asmvel/0.3.0 (macos-x86_64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 0\r\n\r\n"
.equ resp_cors_len, . - resp_cors

resp_404:
    .ascii "HTTP/1.1 404 Not Found\r\n"
    .ascii "Content-Type: application/problem+json\r\n"
    .ascii "Server: Asmvel/0.3.0 (macos-x86_64)\r\n"
    .ascii "Connection: keep-alive\r\n"
    .ascii "Content-Length: 44\r\n\r\n"
    .ascii "{\"status\":404,\"title\":\"Not Found\",\"type\":\"\"}"
.equ resp_404_len, . - resp_404

.zerofill __DATA,__bss,rx_buf,4096,4

.section __TEXT,__text
.globl _main
_main:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 40                       # 4 pushes + ret = 40; + 40 = 80 (16-byte aligned)

    mov r13d, 18080
    lea rdi, [rip + s_env_port]
    call _getenv
    test rax, rax
    jz 1f
    mov rdi, rax
    call _atoi
    test eax, eax
    jle 1f
    mov r13d, eax
1:
    call _av_pal_socket_tcp
    test eax, eax
    js .Lerr
    mov ebx, eax

    mov dword ptr [rsp], 1
    mov edi, ebx
    mov esi, 0xffff                   # SOL_SOCKET
    mov edx, 0x0004                   # SO_REUSEADDR
    mov rcx, rsp
    mov r8d, 4
    call _setsockopt

    mov qword ptr [rsp], 0
    mov qword ptr [rsp + 8], 0
    mov word ptr [rsp], 0x0210        # sin_len=16, sin_family=AF_INET
    mov eax, r13d
    xchg al, ah
    mov word ptr [rsp + 2], ax

    mov edi, ebx
    mov rsi, rsp
    mov edx, 16
    call _bind
    test eax, eax
    js .Lerr

    mov edi, ebx
    mov esi, 128
    call _listen
    test eax, eax
    js .Lerr

    lea rdi, [rip + s_banner]
    xor eax, eax
    call _printf
    xor edi, edi
    call _fflush

.Laccept:
    mov edi, ebx
    xor esi, esi
    xor edx, edx
    call _accept
    test eax, eax
    js .Laccept
    mov r12d, eax

    # Darwin optimizations: TCP_NODELAY + SO_NOSIGPIPE
    mov dword ptr [rsp], 1
    mov edi, r12d
    mov esi, 6                        # IPPROTO_TCP
    mov edx, 1                        # TCP_NODELAY
    mov rcx, rsp
    mov r8d, 4
    call _setsockopt
    mov edi, r12d
    mov esi, 0xffff                   # SOL_SOCKET
    mov edx, 0x1022                   # SO_NOSIGPIPE
    mov rcx, rsp
    mov r8d, 4
    call _setsockopt

    # HTTP/1.1 Keep-Alive connection loop
.Lreq_loop:
    mov edi, r12d
    lea rsi, [rip + rx_buf]
    mov edx, 4095
    call _av_pal_read
    test rax, rax
    jle .Lclose
    lea rcx, [rip + rx_buf]
    mov byte ptr [rcx + rax], 0

    mov rdi, rcx
    lea rsi, [rip + p_up]
    mov edx, 8
    call _strncmp
    test eax, eax
    jz .Lsend_up

    lea rdi, [rip + rx_buf]
    lea rsi, [rip + p_health]
    mov edx, 16
    call _strncmp
    test eax, eax
    jz .Lsend_health

    lea rdi, [rip + rx_buf]
    lea rsi, [rip + p_metrics]
    mov edx, 13
    call _strncmp
    test eax, eax
    jz .Lsend_metrics

    lea rdi, [rip + rx_buf]
    lea rsi, [rip + p_echo]
    mov edx, 15
    call _strncmp
    test eax, eax
    jz .Lsend_echo

    lea rdi, [rip + rx_buf]
    lea rsi, [rip + p_options]
    mov edx, 8
    call _strncmp
    test eax, eax
    jz .Lsend_cors

    lea rsi, [rip + resp_404]
    mov edx, resp_404_len
    jmp .Lwrite
.Lsend_up:
    lea rsi, [rip + resp_up]
    mov edx, resp_up_len
    jmp .Lwrite
.Lsend_health:
    lea rsi, [rip + resp_health]
    mov edx, resp_health_len
    jmp .Lwrite
.Lsend_metrics:
    lea rsi, [rip + resp_metrics]
    mov edx, resp_metrics_len
    jmp .Lwrite
.Lsend_echo:
    lea rsi, [rip + resp_echo]
    mov edx, resp_echo_len
    jmp .Lwrite
.Lsend_cors:
    lea rsi, [rip + resp_cors]
    mov edx, resp_cors_len
.Lwrite:
    mov edi, r12d
    call _av_pal_write
    test rax, rax
    jle .Lclose
    lea rdi, [rip + rx_buf]
    lea rsi, [rip + s_conn_close]
    call _strstr
    test rax, rax
    jz .Lreq_loop
.Lclose:
    mov edi, r12d
    call _av_pal_close
    jmp .Laccept

.Lerr:
    mov eax, 1
    add rsp, 40
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
