# ============================================================================
#  server.s - High-performance prefork + epoll HTTP/1.1 server, crash handling
#
#  Master binds with SO_REUSEADDR|SO_REUSEPORT, forks SERVER_WORKERS workers
#  (default 4, up to 64), and respawns any worker that crashes.
#  Each worker multiplexes up to 1024 keep-alive connections via Linux epoll
#  (EPOLLEXCLUSIVE) with persistent DB/Redis connections and zero per-conn fork.
# ============================================================================
.include "asmvel.inc"

.weak __start_asmvel_reset
.weak __stop_asmvel_reset
.weak av_h2_serve_conn
.weak av_iouring_available
.weak av_iouring_init
.weak av_iouring_close

.equ MAX_WORKERS,   256
.equ MAX_CONNS,     1024
.equ CONN_SIZE,     48                # fd(8), peer_ip(4), reqs_left(4), last_active(8), carry_l(8), carry_p(8), pad(8)
.equ CARRY_CAP,     4096
.equ EPOLL_EVENTS,  64
.equ EPOLL_EV_SIZE, 12                # x86-64 packed struct epoll_event: u32 events, u64 data
.equ EPOLLIN,       1
.equ EPOLLERR,      8
.equ EPOLLHUP,      16
.equ EPOLLEXCLUSIVE, 0x10000000
.equ EPOLL_CTL_ADD, 1
.equ EPOLL_CTL_DEL, 2

.data
.balign 8
.globl av_client_fd
av_client_fd:     .quad -1
.globl av_response_sent
av_response_sent: .quad 0
listen_fd:        .quad -1
ep_fd:            .quad -1
peer_ip:          .quad 0
one:              .long 1
timeout_tv:       .quad 15, 0
ka_max_cached:    .quad 1000
ka_to_cached:     .quad 5
access_log_on:    .quad 1
num_workers:      .quad 4
use_iouring:      .quad 0
master_stopping:  .quad 0
worker_stopping:  .quad 0
client_ip_p:      .quad 0
client_ip_l:      .quad 0
peer_len:         .quad 0
last_sweep:       .quad 0

.bss
.balign 16
peer_buf:         .skip 24
worker_pids:      .skip MAX_WORKERS * 8
conns:            .skip MAX_CONNS * CONN_SIZE
conn_carries:     .skip MAX_CONNS * CARRY_CAP
epoll_ev_buf:     .skip EPOLL_EVENTS * EPOLL_EV_SIZE

.section .rodata
crash_resp:
    .ascii "HTTP/1.1 500 Internal Server Error\r\nContent-Type: text/plain\r\n"
    .ascii "Content-Length: 21\r\nConnection: close\r\n\r\nInternal Server Error"
crash_resp_end:
crash_msg:  .ascii "asmvel: worker crashed (signal) - 500 sent\n"
crash_msg_end:

.text
# rt_sigaction(rdi = signal, rsi = handler)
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

# Master SIGTERM/SIGINT handler: terminate all workers cleanly and exit 0
master_stop_handler:
    and rsp, -16
    push rbx
    push r12
    mov qword ptr [rip + master_stopping], 1
    xor rbx, rbx
    mov r12, [rip + num_workers]
    lea r13, [rip + worker_pids]
1:  cmp rbx, r12
    jae 2f
    mov rdi, [r13 + rbx*8]
    test rdi, rdi
    jle 11f
    mov eax, SYS_kill
    mov esi, 15                       # SIGTERM
    syscall
11: inc rbx
    jmp 1b
2:  mov eax, SYS_exit_group
    xor edi, edi
    syscall

# Worker SIGTERM/SIGINT handler: async-signal-safe graceful drain flag
worker_stop_handler:
    mov qword ptr [rip + worker_stopping], 1
    ret

# signal handler for SIGSEGV/SIGBUS/SIGFPE/SIGILL inside a worker (writes .asmvel/last-crash.json)
crash_handler:
    and rsp, -16
    mov r12, rdi                      # signal number
    mov rdi, [rip + av_client_fd]
    test rdi, rdi
    js 1f
    cmp qword ptr [rip + av_response_sent], 0
    jne 1f
    mov eax, SYS_write
    lea rsi, [rip + crash_resp]
    mov edx, crash_resp_end - crash_resp
    syscall
1:  # Async-signal-safe crash snapshot to .asmvel/last-crash.json for `anvil ai:diagnose`
    mov eax, SYS_mkdir
    cstr rdi, ".asmvel"
    mov esi, 0755
    syscall
    mov eax, SYS_open
    cstr rdi, ".asmvel/last-crash.json"
    mov esi, O_WRONLY | O_CREAT | O_TRUNC
    mov edx, 0644
    syscall
    test rax, rax
    js 2f
    mov r13, rax
    mov eax, SYS_write
    mov rdi, r13
    strlit rsi, rdx, "{\"event\":\"worker_signal_crash\",\"hint\":\"Rebuild with ASMVEL_DEBUG=1 anvil build and run anvil ai:diagnose\"}\n"
    syscall
    mov eax, SYS_close
    mov rdi, r13
    syscall
2:  mov eax, SYS_write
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
    push rbx
    push r12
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
    xor eax, eax
    xor r8d, r8d
    xor r9d, r9d
    xor r10d, r10d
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

# Decide once whether stdout access logs are enabled
init_worker_cfg:
    push rbx
    push r12
    sub rsp, 8
    cstr rdi, "KEEPALIVE_MAX"
    mov esi, 1000
    call av_env_int
    mov [rip + ka_max_cached], rax
    cstr rdi, "KEEPALIVE_TIMEOUT"
    mov esi, 5
    call av_env_int
    mov [rip + ka_to_cached], rax
    call av_server_timing_init
    mov qword ptr [rip + access_log_on], 1
    cstr rdi, "ACCESS_LOG"
    call av_env
    test rdx, rdx
    jz 1f
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "false"
    call av_streq_cstr
    test eax, eax
    jnz 8f
    cmp r12, 1
    jne 9f
    cmp byte ptr [rbx], '0'
    je 8f
    jmp 9f
1:  # When LOG_LEVEL is warning/error/critical/alert/emergency, suppress noisy access logs
    cstr rdi, "LOG_LEVEL"
    call av_env
    test rdx, rdx
    jz 9f
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "warning"
    call av_streq_cstr
    test eax, eax
    jnz 8f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "error"
    call av_streq_cstr
    test eax, eax
    jnz 8f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "critical"
    call av_streq_cstr
    test eax, eax
    jnz 8f
    jmp 9f
8:  mov qword ptr [rip + access_log_on], 0
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# `app serve` - master process spawns SERVER_WORKERS prefork+epoll workers
.globl av_serve
av_serve:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                       # 16-byte aligned (5 pushes + ret = 48)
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
    # APP_PORT, fallback to PORT (cloud standard), fallback to 8000
    cstr rdi, "APP_PORT"
    call av_env
    test rdx, rdx
    jz 10f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test edx, edx
    jnz 11f
10: cstr rdi, "PORT"
    mov esi, 8000
    call av_env_int
11: mov r13, rax                      # port
    cstr rdi, "SERVER_WORKERS"
    call av_env
    test rdx, rdx
    jz .Lw_auto
    push rax
    push rdx
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "auto"
    call av_streq_cstr
    pop rdx
    pop rdi
    test eax, eax
    jnz .Lw_auto
    mov rsi, rdx
    call av_atoi
    test edx, edx
    jnz .Lw_clamp
.Lw_auto:
    call av_cpu_count                 # auto-scale to full server CPU core count!
.Lw_clamp:
    cmp rax, 1
    jge 12f
    mov eax, 1
12: cmp rax, MAX_WORKERS
    jle 13f
    mov eax, MAX_WORKERS
13: mov [rip + num_workers], rax
    # socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0)
    mov eax, SYS_socket
    mov edi, 2
    mov esi, 1 | 0x800 | 0x80000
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
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 1                        # SOL_SOCKET
    mov edx, 15                       # SO_REUSEPORT
    lea r10, [rip + one]
    mov r8d, 4
    syscall
    # Inherit TCP_NODELAY onto every accepted socket automatically (saves 1 syscall/accept!)
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 6                        # IPPROTO_TCP
    mov edx, 1                        # TCP_NODELAY
    lea r10, [rip + one]
    mov r8d, 4
    syscall
    # TCP_DEFER_ACCEPT: wake worker only when HTTP request bytes arrive (best-effort)
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 6                        # IPPROTO_TCP
    mov edx, 9                        # TCP_DEFER_ACCEPT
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
    mov esi, 4096
    syscall
    mov edi, 13                       # SIGPIPE = SIG_IGN
    mov esi, 1
    call set_signal
    # Optional Linux io_uring engine probe (SERVER_ENGINE=io_uring)
    mov qword ptr [rip + use_iouring], 0
    cstr rdi, "SERVER_ENGINE"
    call av_env
    test rdx, rdx
    jz .Lbanner
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "io_uring"
    call av_streq_cstr
    test eax, eax
    jz .Lbanner
    mov rax, [rip + av_iouring_available@GOTPCREL]
    test rax, rax
    jz .Lbanner
    call rax
    test eax, eax
    jz .Liou_fallback
    mov qword ptr [rip + use_iouring], 1
    jmp .Lbanner
.Liou_fallback:
    cstr rdi, "  WARN  SERVER_ENGINE=io_uring blocked by kernel/seccomp; falling back to epoll.\n"
    call av_eprint_cstr
.Lbanner:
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
    cstr rdi, "] ("
    call av_sb_cstr
    mov rdi, [rip + num_workers]
    call av_sb_int
    cmp qword ptr [rip + use_iouring], 0
    je .Lban_ep
    cstr rdi, " io_uring+epoll workers).\n\n  Press Ctrl+C to stop the server\n\n"
    jmp .Lban_end
.Lban_ep:
    cstr rdi, " epoll workers).\n\n  Press Ctrl+C to stop the server\n\n"
.Lban_end:
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_print_cstr

    # If SERVER_WORKERS == 1, still fork 1 worker so master can respawn on crash & handle SIGTERM cleanly
    mov edi, 15                       # SIGTERM
    lea rsi, [rip + master_stop_handler]
    call set_signal
    mov edi, 2                        # SIGINT
    lea rsi, [rip + master_stop_handler]
    call set_signal

    xor r15d, r15d
.Lspawn_init:
    cmp r15, [rip + num_workers]
    jae .Lmaster_wait
    mov rdi, r15
    call spawn_worker
    inc r15
    jmp .Lspawn_init

.Lmaster_wait:
    cmp qword ptr [rip + master_stopping], 0
    jne .Lmaster_exit
    mov eax, SYS_wait4
    mov rdi, -1
    lea rsi, [rsp + 24]
    xor edx, edx
    xor r10d, r10d
    syscall
    cmp rax, -4                       # EINTR
    je .Lmaster_wait
    test rax, rax
    jle .Lmaster_wait
    cmp qword ptr [rip + master_stopping], 0
    jne .Lmaster_exit
    # Find dead worker slot and respawn it immediately
    mov rcx, rax
    xor r15d, r15d
    lea rdx, [rip + worker_pids]
.Lfind_dead:
    cmp r15, [rip + num_workers]
    jae .Lmaster_wait
    cmp [rdx + r15*8], rcx
    je .Lrespawn
    inc r15
    jmp .Lfind_dead
.Lrespawn:
    mov rdi, r15
    call spawn_worker
    jmp .Lmaster_wait

.Lmaster_exit:
    xor eax, eax
    jmp .Ldone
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
.Ldone:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Spawn worker into slot rdi
spawn_worker:
    push rbx
    mov rbx, rdi
    mov eax, SYS_fork
    syscall
    test rax, rax
    js 9f
    jz .Lsw_child
    lea rcx, [rip + worker_pids]
    mov [rcx + rbx*8], rax
9:  pop rbx
    ret
.Lsw_child:
    # prctl(PR_SET_PDEATHSIG, SIGTERM)
    mov eax, 157
    mov edi, 1
    mov esi, 15
    syscall
    # Install graceful drain handler for SIGTERM/SIGINT in worker (finishes in-flight requests!)
    mov qword ptr [rip + worker_stopping], 0
    mov edi, 15
    lea rsi, [rip + worker_stop_handler]
    call set_signal
    mov edi, 2
    lea rsi, [rip + worker_stop_handler]
    call set_signal
    call worker_loop
    mov eax, SYS_exit_group
    xor edi, edi
    syscall

# ====================================================== epoll worker loop ==
# Close connection in slot rdi and remove from epoll
conn_close_slot:
    push rbx
    imul rbx, rdi, CONN_SIZE
    lea rax, [rip + conns]
    add rbx, rax
    mov rdi, [rbx]
    test rdi, rdi
    js 9f
    push rdi
    mov eax, SYS_epoll_ctl
    mov rdi, [rip + ep_fd]
    mov esi, EPOLL_CTL_DEL
    mov rdx, [rsp]
    xor r10d, r10d
    syscall
    pop rdi
    mov eax, SYS_close
    syscall
    mov qword ptr [rbx], -1
    mov qword ptr [rbx + 24], 0
9:  pop rbx
    ret

# Sweep connections idle past KEEPALIVE_TIMEOUT
sweep_idle_conns:
    push rbx
    push r12
    push r13
    call av_now
    cmp rax, [rip + last_sweep]
    je 9f
    mov [rip + last_sweep], rax
    mov r12, rax
    sub r12, [rip + ka_to_cached]
    xor ebx, ebx
    lea r13, [rip + conns]
1:  cmp rbx, MAX_CONNS
    jae 9f
    cmp qword ptr [r13], 0
    jl 2f
    cmp [r13 + 16], r12
    jg 2f
    mov rdi, rbx
    call conn_close_slot
2:  add r13, CONN_SIZE
    inc rbx
    jmp 1b
9:  pop r13
    pop r12
    pop rbx
    ret

# Allocate a free slot in conns[] -> rax = slot index or -1
conn_alloc_slot:
    xor eax, eax
    lea rcx, [rip + conns]
1:  cmp rax, MAX_CONNS
    jae 8f
    cmp qword ptr [rcx], 0
    jl 9f
    add rcx, CONN_SIZE
    inc eax
    jmp 1b
8:  mov rax, -1
9:  ret

# Worker main loop: epoll multiplexing over listen_fd + up to MAX_CONNS keep-alive sockets
worker_loop:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 56                       # [0..15] sockaddr_in, [16] salen, [24..35] epoll_event, [40] arena_mark
    call av_db_forget
    call av_install_crash_handlers
    call init_worker_cfg
    # init all conn slots to free (-1) and assign carry buffer pointers
    xor ecx, ecx
    lea rdx, [rip + conns]
    lea r8, [rip + conn_carries]
1:  cmp rcx, MAX_CONNS
    jae 2f
    mov qword ptr [rdx], -1
    mov qword ptr [rdx + 24], 0
    mov [rdx + 32], r8
    add rdx, CONN_SIZE
    add r8, CARRY_CAP
    inc rcx
    jmp 1b
2:  # epoll_create1(EPOLL_CLOEXEC = 0x80000)
    mov eax, SYS_epoll_create1
    mov edi, 0x80000
    syscall
    test rax, rax
    js .Lwl_exit
    mov [rip + ep_fd], rax
    # add listen_fd with EPOLLIN | EPOLLEXCLUSIVE, data = -1
    mov dword ptr [rsp + 24], EPOLLIN | EPOLLEXCLUSIVE
    mov qword ptr [rsp + 28], -1
    mov eax, SYS_epoll_ctl
    mov rdi, [rip + ep_fd]
    mov esi, EPOLL_CTL_ADD
    mov rdx, [rip + listen_fd]
    lea r10, [rsp + 24]
    syscall
    call av_arena_mark
    mov [rsp + 40], rax               # permanent arena mark for every request
    cmp qword ptr [rip + use_iouring], 0
    je .Lwl_wait
    mov rax, [rip + av_iouring_init@GOTPCREL]
    test rax, rax
    jz .Lwl_wait
    mov edi, 256
    call rax
    test rax, rax
    jns .Lwl_wait
    mov qword ptr [rip + use_iouring], 0

.Lwl_wait:
    cmp qword ptr [rip + worker_stopping], 0
    jne .Lwl_drain
    mov eax, SYS_epoll_wait
    mov rdi, [rip + ep_fd]
    lea rsi, [rip + epoll_ev_buf]
    mov edx, EPOLL_EVENTS
    mov r10d, 1000                    # 1s timeout for idle keep-alive sweeping
    syscall
    cmp rax, -4                       # EINTR
    je .Lwl_wait
    test rax, rax
    js .Lwl_drain
    mov r14, rax                      # n events
    xor r15d, r15d                    # event index
.Lwl_ev:
    cmp r15, r14
    jae .Lwl_after_evs
    imul rax, r15, EPOLL_EV_SIZE
    lea rcx, [rip + epoll_ev_buf]
    add rcx, rax
    mov r12d, [rcx]                   # events mask
    mov r13, [rcx + 4]                # data (slot or -1 for listen_fd)
    cmp r13, -1
    je .Lwl_accept
    # ---- client socket readable or closed
    imul rbx, r13, CONN_SIZE
    lea rax, [rip + conns]
    add rbx, rax                      # conn ptr
    mov rbp, [rbx]                    # client fd
    test rbp, rbp
    js .Lwl_ev_next
    test r12d, EPOLLIN
    jnz .Lwl_serve_conn
    # EPOLLERR/EPOLLHUP without EPOLLIN
    mov rdi, r13
    call conn_close_slot
    jmp .Lwl_ev_next

.Lwl_accept:
    mov dword ptr [rsp + 16], 16
    mov eax, SYS_accept4
    mov rdi, [rip + listen_fd]
    mov rsi, rsp
    lea rdx, [rsp + 16]
    mov r10d, 0x80000                 # SOCK_CLOEXEC (blocking client fd with timeouts)
    syscall
    test rax, rax
    js .Lwl_ev_next                   # EAGAIN / no more pending accepts
    mov rbp, rax                      # new client fd
    call conn_alloc_slot
    test rax, rax
    jns .Lwl_acc_add
    mov eax, SYS_close
    mov rdi, rbp
    syscall
    jmp .Lwl_accept
.Lwl_acc_add:
    mov r12, rax                      # slot
    # TCP_NODELAY is already inherited from listen_fd; only set SO_RCVTIMEO / SO_SNDTIMEO
    mov eax, SYS_setsockopt
    mov rdi, rbp
    mov esi, 1
    mov edx, 20
    lea r10, [rip + timeout_tv]
    mov r8d, 16
    syscall
    mov eax, SYS_setsockopt
    mov rdi, rbp
    mov esi, 1
    mov edx, 21
    lea r10, [rip + timeout_tv]
    mov r8d, 16
    syscall
    imul rbx, r12, CONN_SIZE
    lea rax, [rip + conns]
    add rbx, rax
    mov [rbx], rbp                    # fd
    mov eax, [rsp + 4]                # peer_ip
    mov [rbx + 8], eax
    mov eax, [rip + ka_max_cached]
    mov [rbx + 12], eax               # reqs_left
    call av_now
    mov [rbx + 16], rax               # last_active
    mov qword ptr [rbx + 24], 0       # carry_l
    # register in epoll
    mov dword ptr [rsp + 24], EPOLLIN
    mov [rsp + 28], r12
    mov eax, SYS_epoll_ctl
    mov rdi, [rip + ep_fd]
    mov esi, EPOLL_CTL_ADD
    mov rdx, rbp
    lea r10, [rsp + 24]
    syscall
    jmp .Lwl_accept                   # drain accept queue

.Lwl_serve_conn:
    # Set up per-connection globals (peer_ip, av_client_fd, carry buffer)
    mov [rip + av_client_fd], rbp
    mov eax, [rbx + 8]
    mov [rip + peer_ip], rax
    mov byte ptr [rip + peer_buf], 0  # invalidate cached peer string
    # RFC 9113 §3.3 h2c prior knowledge detection on fresh connections (only when HTTP/2 is linked!)
    mov rax, [rip + av_h2_serve_conn@GOTPCREL]
    test rax, rax
    jz .Lwl_h1_start
    cmp qword ptr [rbx + 24], 0
    jne .Lwl_h1_start
    mov eax, [rbx + 12]
    cmp eax, [rip + ka_max_cached]
    jne .Lwl_h1_start
    mov eax, SYS_recvfrom
    mov rdi, rbp
    lea rsi, [rsp + 24]
    mov edx, 4
    mov r10d, 2                       # MSG_PEEK
    xor r8d, r8d
    xor r9d, r9d
    syscall
    cmp rax, 4
    jne .Lwl_h1_start
    cmp dword ptr [rsp + 24], 0x20495250  # "PRI "
    jne .Lwl_h1_start
    mov rax, [rip + av_h2_serve_conn@GOTPCREL]
    mov rdi, rbp
    xor esi, esi                      # plaintext h2c
    xor edx, edx                      # preface not yet consumed
    call rax
    jmp .Lwl_close_conn
.Lwl_h1_start:
    mov rdi, [rbx + 32]
    mov rsi, [rbx + 24]
    call av_carry_load
    mov qword ptr [rbx + 24], 0

.Lwl_req_loop:
    mov rdi, [rsp + 40]
    call av_request_reset
    mov rax, [rip + access_log_on]
    or  rax, [rip + av_server_timing_on]
    jz 31f
    call av_now_us
    mov r12, rax                      # start_us for access_log & Server-Timing
    mov [rip + av_req_start_us], rax
31: mov rdi, rbp
    call av_request_read
    cmp rax, -1
    je .Lwl_close_conn
    dec dword ptr [rbx + 12]
    test rax, rax
    jz 32f
    mov qword ptr [rip + av_keep_alive], 0
    mov rdi, rax
    call av_abort
    jmp 34f
32: call av_request_keep_alive
    cmp qword ptr [rip + worker_stopping], 0
    jne 321f                          # force Connection: close during graceful shutdown drain
    cmp dword ptr [rbx + 12], 0
    jg 33f
321:
    xor eax, eax
33: mov [rip + av_keep_alive], rax
    call av_dispatch_request
34: mov rdi, rbp
    call av_send
    mov qword ptr [rip + av_response_sent], 1
    cmp qword ptr [rip + access_log_on], 0
    je 35f
    call access_log
35: cmp qword ptr [rip + av_keep_alive], 0
    je .Lwl_close_conn
    # If pipelined bytes remain in carry buffer, process next request immediately!
    call av_carry_len
    test rax, rax
    jnz .Lwl_req_loop
    # Otherwise keep connection alive in epoll
    call av_now
    mov [rbx + 16], rax
    mov qword ptr [rip + av_client_fd], -1
    jmp .Lwl_ev_next

.Lwl_close_conn:
    call av_carry_clear
    mov qword ptr [rip + av_client_fd], -1
    mov rdi, r13
    call conn_close_slot

.Lwl_ev_next:
    inc r15
    jmp .Lwl_ev

.Lwl_after_evs:
    call sweep_idle_conns
    jmp .Lwl_wait

.Lwl_drain:
    # Gracefully close all active keep-alive slots and listening fd before exiting 0
    xor r12d, r12d
.Lwl_dr_loop:
    cmp r12, MAX_CONNS
    jae .Lwl_exit
    mov rdi, r12
    call conn_close_slot
    inc r12
    jmp .Lwl_dr_loop

.Lwl_exit:
    cmp qword ptr [rip + use_iouring], 0
    je .Lwl_ret
    mov rax, [rip + av_iouring_close@GOTPCREL]
    test rax, rax
    jz .Lwl_ret
    call rax
.Lwl_ret:
    add rsp, 56
    pop rbp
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
1:  mov ecx, [rip + peer_ip]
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

# Set peer IPv4 address for non-epoll servers (e.g. native TLS)
.globl av_server_workers
av_server_workers:
    mov rax, [rip + num_workers]
    ret

.globl av_set_peer_ip
av_set_peer_ip:
    mov [rip + peer_ip], edi
    mov qword ptr [rip + peer_len], 0
    mov qword ptr [rip + client_ip_p], 0
    ret

# (rax,rdx) = client IP (X-Forwarded-For honored behind trusted proxies)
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
    mov rbx, rax
    lea r12, [rax + rdx]
1:  mov r13, r12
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
    jz 9f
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

# rax = 1 for HTTPS (X-Forwarded-Proto from a trusted proxy, or native TLS)
.globl av_is_secure
av_is_secure:
    sub rsp, 8
    cmp qword ptr [rip + av_tls_active], 0
    jne 1f
    call av_peer_trusted
    test eax, eax
    jz 9f
    cstr rdi, "X-Forwarded-Proto"
    call av_header
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "https"
    call av_streq_cstr
    jmp 9f
1:  mov eax, 1
9:  add rsp, 8
    ret

.data
.balign 8
.globl av_tls_active
av_tls_active: .quad 0
.text

# Absolute URL for path (rdi,rsi): APP_URL, else scheme://Host of the request
.globl av_url
av_url:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    cstr rdi, "APP_URL"
    call av_env
    test rdx, rdx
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
