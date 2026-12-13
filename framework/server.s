# ============================================================================
#  server.s - accept loop (fork per connection), crash handling, panic
# ============================================================================
.include "asmvel.inc"

.weak __start_asmvel_reset
.weak __stop_asmvel_reset

.data
.balign 8
.globl av_client_fd
av_client_fd: .quad -1
.globl av_response_sent
av_response_sent: .quad 0
listen_fd:    .quad -1
peer_ip:      .quad 0
one:          .long 1
timeout_tv:   .quad 15, 0
idle_tv:      .quad 5, 0
client_ip_p:  .quad 0
client_ip_l:  .quad 0
peer_len:     .quad 0

.bss
peer_buf:     .skip 24

.data

.section .rodata
crash_resp:
    .ascii "HTTP/1.1 500 Internal Server Error\r\nContent-Type: text/plain\r\n"
    .ascii "Content-Length: 21\r\nConnection: close\r\n\r\nInternal Server Error"
crash_resp_end:
crash_msg:  .ascii "asmvel: worker crashed (signal) - 500 sent\n"
crash_msg_end:

.text
# rt_sigaction(rdi = signal, rsi = handler) with SA_RESTORER-free flags
set_signal:
    sub rsp, 40
    mov [rsp], rsi                    # handler
    mov qword ptr [rsp + 8], 0x44000000   # SA_NODEFER | SA_RESTORER
    lea rax, [rip + sig_restorer]
    mov [rsp + 16], rax               # restorer (required on x86-64)
    mov qword ptr [rsp + 24], 0       # mask
    mov eax, SYS_rt_sigaction
    mov rsi, rsp
    xor edx, edx
    mov r10d, 8
    syscall
    add rsp, 40
    ret

sig_restorer:
    mov eax, 15                       # rt_sigreturn
    syscall

# signal handler for SIGSEGV/SIGBUS/SIGFPE/SIGILL inside a worker
crash_handler:
    and rsp, -16
    mov rdi, [rip + av_client_fd]
    test rdi, rdi
    js 1f
    cmp qword ptr [rip + av_response_sent], 0
    jne 1f
    mov eax, SYS_write
    lea rsi, [rip + crash_resp]
    mov edx, crash_resp_end - crash_resp
    syscall
1:  mov eax, SYS_write
    mov edi, 2
    lea rsi, [rip + crash_msg]
    mov edx, crash_msg_end - crash_msg
    syscall
    mov eax, SYS_exit_group
    mov edi, 70
    syscall

.globl av_install_crash_handlers
av_install_crash_handlers:
    sub rsp, 8
    mov edi, 11                       # SIGSEGV
    lea rsi, [rip + crash_handler]
    call set_signal
    mov edi, 7                        # SIGBUS
    lea rsi, [rip + crash_handler]
    call set_signal
    mov edi, 8                        # SIGFPE
    lea rsi, [rip + crash_handler]
    call set_signal
    mov edi, 4                        # SIGILL
    lea rsi, [rip + crash_handler]
    call set_signal
    add rsp, 8
    ret

# av_panic(rdi = message C string): 500 to the client if possible, then exit
.globl av_panic
av_panic:
    and rsp, -16
    mov rbx, rdi
    cstr rdi, "asmvel panic: "
    call av_eprint_cstr
    mov rdi, rbx
    call av_eprint_cstr
    cstr rdi, "\n"
    call av_eprint_cstr
    mov rdi, [rip + av_client_fd]
    test rdi, rdi
    js 1f
    cmp qword ptr [rip + av_response_sent], 0
    jne 1f
    lea rsi, [rip + crash_resp]
    mov edx, crash_resp_end - crash_resp
    call av_write_all
1:  mov rdi, rbx
    call av_strlen
    mov rdx, rax
    mov rsi, rbx
    cstr rdi, "error"
    call av_log
    mov eax, SYS_exit_group
    mov edi, 1
    syscall

# eax = IPv4 address (network order), edx = 1 ok  <- (rdi,rsi) dotted quad
parse_ipv4:
    xor eax, eax                      # result
    xor r8d, r8d                      # octet value
    xor r9d, r9d                      # octet count
    xor r10d, r10d                    # digits in octet
    lea r11, [rdi + rsi]
1:  cmp rdi, r11
    jae 3f
    movzx ecx, byte ptr [rdi]
    inc rdi
    cmp cl, '.'
    je 2f
    sub ecx, '0'
    cmp ecx, 9
    ja 8f
    imul r8d, r8d, 10
    add r8d, ecx
    cmp r8d, 255
    ja 8f
    inc r10d
    jmp 1b
2:  test r10d, r10d
    jz 8f
    mov ecx, r9d
    shl ecx, 3
    shl r8d, cl
    or eax, r8d
    xor r8d, r8d
    xor r10d, r10d
    inc r9d
    cmp r9d, 3
    ja 8f
    jmp 1b
3:  test r10d, r10d
    jz 8f
    cmp r9d, 3
    jne 8f
    shl r8d, 24
    or eax, r8d
    mov edx, 1
    ret
8:  xor eax, eax
    xor edx, edx
    ret

# append IPv4 (network order in edi) to the string builder
sb_ipv4:
    push rbx
    push r12
    sub rsp, 8
    mov ebx, edi
    xor r12d, r12d
1:  movzx edi, bl
    call av_sb_int
    shr ebx, 8
    inc r12d
    cmp r12d, 4
    je 2f
    mov dil, '.'
    call av_sb_char
    jmp 1b
2:  add rsp, 8
    pop r12
    pop rbx
    ret

# `app serve`
.globl av_serve
av_serve:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    cstr rdi, "APP_HOST"
    cstr rsi, "127.0.0.1"
    call av_env_or
    mov r14, rax                      # host string
    mov rdi, rax
    mov rsi, rdx
    call parse_ipv4
    test edx, edx
    jz .Lbad_host
    mov r12d, eax
    cstr rdi, "APP_PORT"
    mov esi, 8000
    call av_env_int
    mov r13, rax
    # socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0)
    mov eax, SYS_socket
    mov edi, 2
    mov esi, 1 | 0x80000
    xor edx, edx
    syscall
    test rax, rax
    js .Lsock_fail
    mov rbx, rax
    mov [rip + listen_fd], rax
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 1                        # SOL_SOCKET
    mov edx, 2                        # SO_REUSEADDR
    lea r10, [rip + one]
    mov r8d, 4
    syscall
    # sockaddr_in
    mov word ptr [rsp], 2
    mov eax, r13d
    xchg al, ah
    mov [rsp + 2], ax
    mov [rsp + 4], r12d
    mov qword ptr [rsp + 8], 0
    mov eax, SYS_bind
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 16
    syscall
    test rax, rax
    js .Lbind_fail
    mov eax, SYS_listen
    mov rdi, rbx
    mov esi, 512
    syscall
    # reap children automatically, survive broken pipes
    mov edi, 17                       # SIGCHLD
    mov esi, 1                        # SIG_IGN
    call set_signal
    mov edi, 13                       # SIGPIPE
    mov esi, 1
    call set_signal
    # banner
    call av_sb_reset
    cstr rdi, "\n   INFO  Asmvel server running on [http://"
    call av_sb_cstr
    mov rdi, r14
    call av_sb_cstr
    mov dil, ':'
    call av_sb_char
    mov rdi, r13
    call av_sb_int
    cstr rdi, "].\n\n  Press Ctrl+C to stop the server\n\n"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_print_cstr
.Laccept:
    mov dword ptr [rsp + 16], 16
    mov eax, SYS_accept
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 16]
    syscall
    test rax, rax
    js .Laccept
    mov r15, rax                      # client fd
    mov eax, [rsp + 4]
    mov [rip + peer_ip], rax
    mov eax, SYS_fork
    syscall
    test rax, rax
    jz .Lchild
    mov rdi, r15                      # parent (or fork failure)
    mov eax, SYS_close
    syscall
    jmp .Laccept
.Lchild:
    mov eax, SYS_close
    mov rdi, rbx
    syscall
    mov eax, 157                      # prctl(PR_SET_PDEATHSIG, SIGTERM):
    mov edi, 1                        # idle keep-alive workers exit with
    mov esi, 15                       # the server
    syscall
    mov rdi, r15
    call handle_connection
    mov eax, SYS_exit_group
    xor edi, edi
    syscall
.Lbad_host:
    cstr rdi, "APP_HOST must be an IPv4 address\n"
    jmp .Lfail
.Lsock_fail:
    cstr rdi, "socket() failed\n"
    jmp .Lfail
.Lbind_fail:
    cstr rdi, "bind() failed - is the port already in use?\n"
.Lfail:
    call av_eprint_cstr
    mov eax, 1
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Serve requests on fd rdi (runs in the forked worker). HTTP/1.1 keep-alive:
# the worker answers up to KEEPALIVE_MAX requests, waiting KEEPALIVE_TIMEOUT
# seconds for each next one; every request starts from clean state.
handle_connection:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov [rip + av_client_fd], rdi
    call av_install_crash_handlers
    mov eax, SYS_setsockopt           # SO_RCVTIMEO
    mov rdi, rbx
    mov esi, 1
    mov edx, 20
    lea r10, [rip + timeout_tv]
    mov r8d, 16
    syscall
    mov eax, SYS_setsockopt           # SO_SNDTIMEO
    mov rdi, rbx
    mov esi, 1
    mov edx, 21
    lea r10, [rip + timeout_tv]
    mov r8d, 16
    syscall
    mov eax, SYS_setsockopt           # TCP_NODELAY
    mov rdi, rbx
    mov esi, 6
    mov edx, 1
    lea r10, [rip + one]
    mov r8d, 4
    syscall
    cstr rdi, "KEEPALIVE_MAX"
    mov esi, 1000
    call av_env_int
    mov r14, rax                      # requests left
    cstr rdi, "KEEPALIVE_TIMEOUT"
    mov esi, 5
    call av_env_int
    mov [rip + idle_tv], rax
    call av_arena_mark
    mov r13, rax                      # arena start for every request
.Lreq:
    mov rdi, r13
    call av_request_reset
    call av_now_us
    mov r12, rax
    mov rdi, rbx
    call av_request_read
    cmp rax, -1
    je 9f
    dec r14
    test rax, rax
    jz 1f
    mov qword ptr [rip + av_keep_alive], 0
    mov rdi, rax
    call av_abort
    jmp 2f
1:  call av_request_keep_alive
    test r14, r14
    jg 11f
    xor eax, eax
11: mov [rip + av_keep_alive], rax
    call av_dispatch_request
2:  mov rdi, rbx
    call av_send
    mov qword ptr [rip + av_response_sent], 1
    call access_log
    cmp qword ptr [rip + av_keep_alive], 0
    je 9f
    mov eax, SYS_setsockopt           # idle timeout between requests
    mov rdi, rbx
    mov esi, 1
    mov edx, 20
    lea r10, [rip + idle_tv]
    mov r8d, 16
    syscall
    jmp .Lreq
9:  mov eax, SYS_close
    mov rdi, rbx
    syscall
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Reset all per-request state: arena (to mark rdi), response, parser, and
# every module's hook registered with `on_request_reset`
.globl av_request_reset
av_request_reset:
    push rbx
    push r12
    sub rsp, 8
    call av_arena_reset
    call av_out_reset
    call av_http_reset
    mov qword ptr [rip + av_response_sent], 0
    mov qword ptr [rip + client_ip_p], 0
    lea rbx, [rip + __start_asmvel_reset]
    lea r12, [rip + __stop_asmvel_reset]
1:  cmp rbx, r12
    jae 9f
    call [rbx]
    add rbx, 8
    jmp 1b
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# access log on stdout:  [time] ip METHOD /path -> 200 (123us)   (r12 = start)
access_log:
    push rbx
    sub rsp, 32
    call av_sb_reset
    mov dil, '['
    call av_sb_char
    call av_now
    mov rdi, rax
    mov rsi, rsp
    call av_fmt_time
    mov rdi, rsp
    mov rsi, rax
    call av_sb_mem
    cstr rdi, "] "
    call av_sb_cstr
    call av_client_ip
    mov rbx, rdx
    mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
    mov dil, ' '
    call av_sb_char
    call av_method
    mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
    mov dil, ' '
    call av_sb_char
    call av_path
    mov rdi, rax
    mov rsi, rdx
    cmp rsi, 200
    jbe 3f
    mov esi, 200
3:  call av_sb_mem
    cstr rdi, " -> "
    call av_sb_cstr
    call av_get_status
    mov rdi, rax
    call av_sb_int
    cstr rdi, " ("
    call av_sb_cstr
    call av_now_us
    sub rax, r12
    mov rdi, rax
    call av_sb_int
    cstr rdi, "us)\n"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_print_cstr
    add rsp, 32
    pop rbx
    ret

# rax = 1 if the TCP peer is a trusted proxy (TRUSTED_PROXIES: comma list of
# IPv4 addresses or "*"; default 127.0.0.1)
.globl av_peer_trusted
av_peer_trusted:
    push rbx
    push r12
    sub rsp, 8
    call peer_str
    mov rbx, rax
    mov r12, rdx
    mov rdi, rax
    mov rsi, rdx
    call ip_trusted
    add rsp, 8
    pop r12
    pop rbx
    ret

# rax = 1 if IP (rdi,rsi) is listed in TRUSTED_PROXIES
ip_trusted:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    cstr rdi, "TRUSTED_PROXIES"
    cstr rsi, "127.0.0.1"
    call av_env_or
    mov r13, rax
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "*"
    call av_streq_cstr
    test eax, eax
    jnz 9f
    mov rdi, r13
    mov rsi, rbx
    mov rdx, r12
    call av_list_contains
9:  pop r13
    pop r12
    pop rbx
    ret

# (rax,rdx) = TCP peer address as text
peer_str:
    lea rax, [rip + peer_buf]
    cmp byte ptr [rax], 0
    je 1f
    mov rdx, [rip + peer_len]
    ret
1:  mov ecx, [rip + peer_ip]       # network order: first octet in low byte
    lea rdi, [rip + peer_buf]
    mov r8d, 4
2:  movzx eax, cl
    cmp eax, 100
    jb 3f
    xor edx, edx
    mov r9d, 100
    div r9d
    add al, '0'
    stosb
    mov eax, edx
    cmp eax, 10
    jae 4f
    mov byte ptr [rdi], '0'
    inc rdi
    jmp 5f
3:  cmp eax, 10
    jb 5f
4:  xor edx, edx
    mov r9d, 10
    div r9d
    add al, '0'
    stosb
    mov eax, edx
5:  add al, '0'
    stosb
    shr ecx, 8
    dec r8d
    jz 6f
    mov byte ptr [rdi], '.'
    inc rdi
    jmp 2b
6:  mov byte ptr [rdi], 0
    lea rax, [rip + peer_buf]
    mov rdx, rdi
    sub rdx, rax
    mov [rip + peer_len], rdx
    ret

# (rax,rdx) = client IP. Behind trusted proxies the X-Forwarded-For chain is
# walked from the right, skipping trusted hops (like Laravel's TrustProxies).
.globl av_client_ip
av_client_ip:
    mov rax, [rip + client_ip_p]
    test rax, rax
    jz 0f
    mov rdx, [rip + client_ip_l]
    ret
0:  push rbx
    push r12
    push r13
    push r14
    push r15
    call peer_str
    mov [rip + client_ip_p], rax
    mov [rip + client_ip_l], rdx
    call av_peer_trusted
    test eax, eax
    jz 9f
    cstr rdi, "X-Forwarded-For"
    call av_header
    test rax, rax
    jz 9f
    mov rbx, rax                      # list start
    lea r12, [rax + rdx]              # segment end (moves left)
1:  mov r13, r12                      # find segment start
2:  cmp r13, rbx
    je 3f
    cmp byte ptr [r13 - 1], ','
    je 3f
    dec r13
    jmp 2b
3:  mov rdi, r13
    mov rsi, r12
    sub rsi, r13
    call av_trim
    mov r14, rax
    mov r15, rdx
    test rdx, rdx
    jz 4f
    mov [rip + client_ip_p], rax
    mov [rip + client_ip_l], rdx
    mov rdi, rax
    mov rsi, rdx
    call ip_trusted
    test eax, eax
    jz 9f                             # first untrusted hop is the client
4:  cmp r13, rbx
    je 9f
    lea r12, [r13 - 1]
    jmp 1b
9:  mov rax, [rip + client_ip_p]
    mov rdx, [rip + client_ip_l]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = 1 for HTTPS (X-Forwarded-Proto from a trusted proxy)
.globl av_is_secure
av_is_secure:
    sub rsp, 8
    call av_peer_trusted
    test eax, eax
    jz 9f
    cstr rdi, "X-Forwarded-Proto"
    call av_header
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "https"
    call av_streq_cstr
9:  add rsp, 8
    ret

# Absolute URL for path (rdi,rsi): APP_URL, else (unset or empty) scheme://Host of the request
.globl av_url
av_url:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    cstr rdi, "APP_URL"
    call av_env
    test rdx, rdx                     # unset or empty: use the request's Host
    jz 1f
    mov r13, rax
    push rdx
    sub rsp, 8
    call av_sb_reset
    add rsp, 8
    pop rsi
    mov rdi, r13
    cmp rsi, 0
    je 3f
    cmp byte ptr [rdi + rsi - 1], '/'
    jne 2f
    dec rsi
2:  call av_sb_mem
    jmp 3f
1:  call av_sb_reset
    cmp qword ptr [rip + av_client_fd], 0
    jl 3f
    call av_is_secure
    cstr rdi, "http://"
    test eax, eax
    jz 12f
    cstr rdi, "https://"
12: call av_sb_cstr
    cstr rdi, "Host"
    call av_header
    mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
3:  mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_sb_finish
    pop r13
    pop r12
    pop rbx
    ret
