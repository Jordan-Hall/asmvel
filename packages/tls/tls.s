# ============================================================================
#  tls.s - Native x86-64 assembly TLS 1.2/1.3 package (OpenSSL 3 libssl.so.3)
#
#  Replaces the Go sidecar completely:
#    - `build/app serve:tls`: native HTTPS server with auto self-signed dev cert,
#      HSTS, keep-alive, gzip, Secure cookies, and preforked workers
#    - Client TLS wrapper (`av_tls_client_wrap`) used by packages/mail for
#      native SMTPS (implicit TLS) and STARTTLS (explicit upgrade)
# ============================================================================
.include "asmvel.inc"

.equ SSL_FILETYPE_PEM,           1
.equ SSL_VERIFY_PEER,            1
.equ SSL_CTRL_SET_TLSEXT_SNI_CB, 53
.equ SSL_CTRL_SET_TLSEXT_HOST,   55
.equ SSL_CTRL_SET_GROUPS_LIST,   92
.equ SSL_CTRL_SET_MIN_PROTO_VER, 123
.equ TLS1_3_VERSION,             0x0304
.equ SSL_TLSEXT_ERR_OK,          0
.equ SSL_TLSEXT_ERR_NOACK,       3
.equ MAX_TLS_WORKERS,            32
.equ MAX_TLS_SNI,                16
.equ SNI_ENTRY_SIZE,             24   # host_cstr(8), ssl_ctx(8), host_len(8)

.weak av_h2_serve_conn
.weak av_h3_start_background

.data
.balign 8
.globl av_active_ssl
av_active_ssl: .quad 0
tls_ctx:       .quad 0
tls_listen_fd: .quad -1
tls_one:       .long 1
tls_tv:        .quad 15, 0
tls_nworkers:  .quad 4
tls_stopping:  .quad 0
tls_cert_p:    .quad 0
tls_key_p:     .quad 0
.globl av_tls_reload_flag
av_tls_reload_flag:  .quad 0
.globl av_tls_reload_count
av_tls_reload_count: .quad 0
tls_sni_n:     .quad 0

.bss
.balign 8
tls_wpids:     .skip MAX_TLS_WORKERS * 8
tls_sni_tbl:   .skip MAX_TLS_SNI * SNI_ENTRY_SIZE

.section .rodata
def_cert:      .asciz "storage/tls/dev.crt"
def_key:       .asciz "storage/tls/dev.key"
tls_dir:       .asciz "storage/tls"

.text

# ============================================================== TLS I/O ===
# av_tls_read(rdi = ssl, rsi = buf, edx = len) -> eax (bytes read or <=0)
.globl av_tls_read
av_tls_read:
    jmp SSL_read@PLT

# av_tls_write_all(rdi = ssl, rsi = buf, rdx = len) -> rax = 0 ok, -1 err
.globl av_tls_write_all
av_tls_write_all:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
1:  test r13, r13
    jz 2f
    mov rdi, rbx
    mov rsi, r12
    mov edx, r13d
    cmp r13, 16384
    jbe 11f
    mov edx, 16384
11: call SSL_write@PLT
    test eax, eax
    jle 8f
    movsxd rax, eax
    add r12, rax
    sub r13, rax
    jmp 1b
2:  xor eax, eax
    jmp 9f
8:  mov rax, -1
9:  pop r13
    pop r12
    pop rbx
    ret

# av_tls_close(rdi = ssl)
.globl av_tls_close
av_tls_close:
    push rbx
    mov rbx, rdi
    test rbx, rbx
    jz 9f
    call SSL_shutdown@PLT
    mov rdi, rbx
    call SSL_free@PLT
9:  pop rbx
    ret

# ============================================================= Client TLS ==
# av_tls_client_wrap(rdi = fd, rsi = sni_host C string or 0, edx = verify (0/1))
# -> rax = SSL* or 0 on handshake failure
.globl av_tls_client_wrap
av_tls_client_wrap:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                      # fd
    mov r12, rsi                      # sni_host
    mov r13d, edx                     # verify
    call TLS_client_method@PLT
    mov rdi, rax
    call SSL_CTX_new@PLT
    test rax, rax
    jz 8f
    mov r14, rax                      # ctx
    test r13d, r13d
    jz 1f
    mov rdi, r14
    call SSL_CTX_set_default_verify_paths@PLT
    mov rdi, r14
    mov esi, SSL_VERIFY_PEER
    xor edx, edx
    call SSL_CTX_set_verify@PLT
1:  mov rdi, r14
    call SSL_new@PLT
    test rax, rax
    jz 7f
    mov r15, rax                      # ssl
    # Set SNI hostname if provided
    test r12, r12
    jz 2f
    cmp byte ptr [r12], 0
    je 2f
    mov rdi, r15
    mov esi, SSL_CTRL_SET_TLSEXT_HOST
    xor edx, edx
    mov rcx, r12
    call SSL_ctrl@PLT
2:  mov rdi, r15
    mov esi, ebx
    call SSL_set_fd@PLT
    mov rdi, r15
    call SSL_connect@PLT
    cmp eax, 1
    jne 6f
    # SSL holds a ref to ctx, so free our local ctx ref
    mov rdi, r14
    call SSL_CTX_free@PLT
    mov rax, r15
    jmp 9f
6:  mov rdi, r15
    call SSL_free@PLT
7:  mov rdi, r14
    call SSL_CTX_free@PLT
8:  xor eax, eax
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ======================================================= Self-signed cert ==
# Generate self-signed cert+key at (rdi = cert_path, rsi = key_path) if missing
ensure_tls_cert:
    push rbx
    push r12
    sub rsp, 152                      # [0..135] argv[17], [144] status
    mov rbx, rdi
    mov r12, rsi
    mov eax, SYS_access
    mov rdi, rbx
    xor esi, esi
    syscall
    test rax, rax
    jnz 1f
    mov eax, SYS_access
    mov rdi, r12
    xor esi, esi
    syscall
    test rax, rax
    jz 9f                             # both exist
1:  lea rdi, [rip + tls_dir]
    call av_mkdir_p
    cstr rdi, "  INFO  Generating self-signed TLS certificate...\n"
    call av_print_cstr
    mov eax, SYS_fork
    syscall
    test rax, rax
    js 9f
    jnz 2f
    # child: exec openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 ...
    cstr rax, "/usr/bin/openssl"
    mov [rsp], rax
    cstr rax, "req"
    mov [rsp + 8], rax
    cstr rax, "-x509"
    mov [rsp + 16], rax
    cstr rax, "-newkey"
    mov [rsp + 24], rax
    cstr rax, "ec"
    mov [rsp + 32], rax
    cstr rax, "-pkeyopt"
    mov [rsp + 40], rax
    cstr rax, "ec_paramgen_curve:prime256v1"
    mov [rsp + 48], rax
    cstr rax, "-keyout"
    mov [rsp + 56], rax
    mov [rsp + 64], r12
    cstr rax, "-out"
    mov [rsp + 72], rax
    mov [rsp + 80], rbx
    cstr rax, "-days"
    mov [rsp + 88], rax
    cstr rax, "365"
    mov [rsp + 96], rax
    cstr rax, "-nodes"
    mov [rsp + 104], rax
    cstr rax, "-subj"
    mov [rsp + 112], rax
    cstr rax, "/CN=localhost"
    mov [rsp + 120], rax
    mov qword ptr [rsp + 128], 0
    # silence openssl stderr
    cstr rdi, "/dev/null"
    mov esi, O_WRONLY
    xor edx, edx
    mov eax, SYS_open
    syscall
    test rax, rax
    js 11f
    mov rdi, rax
    mov esi, 2
    mov eax, 33                       # SYS_dup2
    syscall
11: mov rdi, [rsp]
    mov rsi, rsp
    mov rdx, [rip + av_envp]
    mov eax, 59                       # SYS_execve
    syscall
    mov eax, SYS_exit_group
    mov edi, 1
    syscall
2:  mov rdi, rax
    lea rsi, [rsp + 144]
    xor edx, edx
    xor r10d, r10d
    mov eax, SYS_wait4
    syscall
    cmp rax, -4
    je 2b
9:  add rsp, 152
    pop r12
    pop rbx
    ret

# ALPN selection callback: prefer "h2" (RFC 9113), fallback "http/1.1" (RFC 9112)
.pushsection .rodata
alpn_srv_protos:
    .byte 2, 'h', '2'
    .byte 8, 'h', 't', 't', 'p', '/', '1', '.', '1'
alpn_srv_protos_end:
pq_groups:
    .asciz "X25519MLKEM768:X25519:P-256"
.popsection

# int tls_alpn_cb(SSL *ssl, const u8 **out, u8 *outlen, const u8 *in, u32 inlen, void *arg)
tls_alpn_cb:
    sub rsp, 8
    # SSL_select_next_proto(out=rsi, outlen=rdx, server=alpn_srv_protos, slen, client=rcx, clen=r8d)
    mov r9d, r8d                      # client_len
    mov r8, rcx                       # client
    mov rdi, rsi                      # out
    mov rsi, rdx                      # outlen
    lea rdx, [rip + alpn_srv_protos]
    mov ecx, alpn_srv_protos_end - alpn_srv_protos
    call SSL_select_next_proto@PLT
    add rsp, 8
    cmp eax, 1                        # OPENSSL_NPN_NEGOTIATED
    je 1f
    mov eax, SSL_TLSEXT_ERR_NOACK
    ret
1:  mov eax, SSL_TLSEXT_ERR_OK
    ret

# ========================================= Multi-Domain SNI & SIGHUP Reload ==
# OpenSSL SNI callback: int tls_sni_cb(SSL *ssl, int *ad, void *arg)
tls_sni_cb:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi                      # ssl
    cmp qword ptr [rip + tls_sni_n], 0
    je .Lsni_noack
    xor esi, esi                      # TLSEXT_NAMETYPE_host_name = 0
    call SSL_get_servername@PLT
    test rax, rax
    jz .Lsni_noack
    mov r12, rax                      # client SNI hostname
    mov rdi, rax
    call av_strlen
    mov r13, rax                      # client SNI len
    xor r14d, r14d
.Lsni_loop:
    cmp r14, [rip + tls_sni_n]
    jae .Lsni_noack
    imul rax, r14, SNI_ENTRY_SIZE
    lea rdx, [rip + tls_sni_tbl]
    add rdx, rax
    mov rdi, r12
    mov rsi, r13
    mov rcx, [rdx + 16]               # entry host_len
    mov rdx, [rdx]                    # entry host_cstr
    call av_streq_ci
    test eax, eax
    jnz .Lsni_match
    inc r14
    jmp .Lsni_loop
.Lsni_match:
    imul rax, r14, SNI_ENTRY_SIZE
    lea rdx, [rip + tls_sni_tbl]
    mov rsi, [rdx + rax + 8]          # matched SSL_CTX*
    mov rdi, rbx
    call SSL_set_SSL_CTX@PLT
    mov eax, SSL_TLSEXT_ERR_OK
    jmp .Lsni_ret
.Lsni_noack:
    mov eax, SSL_TLSEXT_ERR_NOACK
.Lsni_ret:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Register a virtual-host TLS 1.3 certificate for multi-domain SNI routing.
### av_tls_register_sni(rdi = host_cstr, rsi = cert_path_cstr, rdx = key_path_cstr) -> rax = 0 ok / -1 err
.globl av_tls_register_sni
av_tls_register_sni:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi                      # host
    mov r12, rsi                      # cert
    mov r13, rdx                      # key
    cmp qword ptr [rip + tls_sni_n], MAX_TLS_SNI
    jae .Lrsni_err
    call TLS_server_method@PLT
    mov rdi, rax
    call SSL_CTX_new@PLT
    test rax, rax
    jz .Lrsni_err
    mov r14, rax                      # new SSL_CTX*
    mov rdi, r14
    mov esi, SSL_CTRL_SET_MIN_PROTO_VER
    mov edx, TLS1_3_VERSION
    xor ecx, ecx
    call SSL_CTX_ctrl@PLT
    mov rdi, r14
    mov esi, SSL_CTRL_SET_GROUPS_LIST
    xor edx, edx
    lea rcx, [rip + pq_groups]
    call SSL_CTX_ctrl@PLT
    mov rdi, r14
    lea rsi, [rip + tls_alpn_cb]
    xor edx, edx
    call SSL_CTX_set_alpn_select_cb@PLT
    mov rdi, r14
    mov rsi, r12
    mov edx, SSL_FILETYPE_PEM
    call SSL_CTX_use_certificate_file@PLT
    cmp eax, 1
    jne .Lrsni_free
    mov rdi, r14
    mov rsi, r13
    mov edx, SSL_FILETYPE_PEM
    call SSL_CTX_use_PrivateKey_file@PLT
    cmp eax, 1
    jne .Lrsni_free
    mov rdi, rbx
    call av_strlen
    mov rcx, rax
    mov rax, [rip + tls_sni_n]
    imul rdx, rax, SNI_ENTRY_SIZE
    lea rsi, [rip + tls_sni_tbl]
    add rsi, rdx
    mov [rsi], rbx
    mov [rsi + 8], r14
    mov [rsi + 16], rcx
    inc qword ptr [rip + tls_sni_n]
    xor eax, eax
    jmp .Lrsni_ret
.Lrsni_free:
    mov rdi, r14
    call SSL_CTX_free@PLT
.Lrsni_err:
    mov rax, -1
.Lrsni_ret:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Return the number of registered multi-domain SNI certificates.
.globl av_tls_sni_count
av_tls_sni_count:
    mov rax, [rip + tls_sni_n]
    ret

### Live-reload default TLS certificate and private key into active SSL_CTX (SIGHUP).
### Returns rax = 0 on reload success, -1 if no active SSL_CTX or invalid cert/key.
.globl av_tls_reload_certs
av_tls_reload_certs:
    push rbx
    push r12
    sub rsp, 8
    mov qword ptr [rip + av_tls_reload_flag], 0
    mov rbx, [rip + tls_ctx]
    test rbx, rbx
    jz .Lrl_err
    mov r12, [rip + tls_cert_p]
    test r12, r12
    jnz 1f
    lea r12, [rip + def_cert]
1:  mov rdi, rbx
    mov rsi, r12
    mov edx, SSL_FILETYPE_PEM
    call SSL_CTX_use_certificate_file@PLT
    cmp eax, 1
    jne .Lrl_err
    mov r12, [rip + tls_key_p]
    test r12, r12
    jnz 2f
    lea r12, [rip + def_key]
2:  mov rdi, rbx
    mov rsi, r12
    mov edx, SSL_FILETYPE_PEM
    call SSL_CTX_use_PrivateKey_file@PLT
    cmp eax, 1
    jne .Lrl_err
    inc qword ptr [rip + av_tls_reload_count]
    cstr rdi, "  INFO  TLS certificates reloaded live via SIGHUP.\n"
    call av_print_cstr
    xor eax, eax
    jmp .Lrl_ret
.Lrl_err:
    mov rax, -1
.Lrl_ret:
    add rsp, 8
    pop r12
    pop rbx
    ret

# Master SIGHUP handler: propagate SIGHUP to all TLS workers for zero-downtime cert reload
tls_master_sighup:
    and rsp, -16
    push rbx
    push r12
    push r13
    xor rbx, rbx
    mov r12, [rip + tls_nworkers]
    lea r13, [rip + tls_wpids]
1:  cmp rbx, r12
    jae 2f
    mov rdi, [r13 + rbx*8]
    test rdi, rdi
    jle 11f
    mov eax, SYS_kill
    mov esi, 1                        # SIGHUP
    syscall
11: inc rbx
    jmp 1b
2:  pop r13
    pop r12
    pop rbx
    ret

# Worker SIGHUP handler: async-signal-safe reload flag
tls_worker_sighup:
    mov qword ptr [rip + av_tls_reload_flag], 1
    ret

# ====================================================== Native HTTPS server ==
tls_stop_handler:
    and rsp, -16
    mov qword ptr [rip + tls_stopping], 1
    xor rbx, rbx
    mov r12, [rip + tls_nworkers]
    lea r13, [rip + tls_wpids]
1:  cmp rbx, r12
    jae 2f
    mov rdi, [r13 + rbx*8]
    test rdi, rdi
    jle 11f
    mov eax, SYS_kill
    mov esi, 15
    syscall
11: inc rbx
    jmp 1b
2:  mov eax, SYS_exit_group
    xor edi, edi
    syscall

tls_set_sig:
    sub rsp, 40
    mov [rsp], rsi
    mov qword ptr [rsp + 8], 0x44000000
    lea rax, [rip + tls_sig_restorer]
    mov [rsp + 16], rax
    mov qword ptr [rsp + 24], 0
    mov eax, SYS_rt_sigaction
    mov rsi, rsp
    xor edx, edx
    mov r10d, 8
    syscall
    add rsp, 40
    ret

tls_sig_restorer:
    mov eax, 15
    syscall

# Serve one accepted TLS connection (rdi = fd, esi = peer_ip)
tls_handle_conn:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov rbx, rdi
    mov [rip + av_client_fd], rdi
    mov edi, esi
    call av_set_peer_ip
    # TCP_NODELAY + timeouts
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 6
    mov edx, 1
    lea r10, [rip + tls_one]
    mov r8d, 4
    syscall
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 1
    mov edx, 20
    lea r10, [rip + tls_tv]
    mov r8d, 16
    syscall
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 1
    mov edx, 21
    lea r10, [rip + tls_tv]
    mov r8d, 16
    syscall
    # Wrap in OpenSSL SSL*
    mov rdi, [rip + tls_ctx]
    call SSL_new@PLT
    test rax, rax
    jz .Lthc_close
    mov r12, rax                      # ssl
    mov rdi, r12
    mov esi, ebx
    call SSL_set_fd@PLT
    mov rdi, r12
    call SSL_accept@PLT
    cmp eax, 1
    jne .Lthc_free
    mov [rip + av_active_ssl], r12
    mov qword ptr [rip + av_tls_active], 1
    # Check ALPN: if client negotiated "h2", serve native RFC 9113 HTTP/2!
    lea rsi, [rsp]                    # const u8 *proto
    lea rdx, [rsp + 8]                # u32 len
    mov qword ptr [rsp], 0
    mov dword ptr [rsp + 8], 0
    mov rdi, r12
    call SSL_get0_alpn_selected@PLT
    cmp dword ptr [rsp + 8], 2
    jne .Lthc_h1
    mov rax, [rsp]
    test rax, rax
    jz .Lthc_h1
    cmp word ptr [rax], 0x3268        # "h2"
    jne .Lthc_h1
    mov rax, [rip + av_h2_serve_conn@GOTPCREL]
    test rax, rax
    jz .Lthc_h1
    mov rdi, rbx
    mov rsi, r12
    xor edx, edx                      # preface not yet read
    call rax
    jmp .Lthc_done
.Lthc_h1:
    call av_carry_clear
    cstr rdi, "KEEPALIVE_MAX"
    mov esi, 1000
    call av_env_int
    mov r14, rax
    call av_arena_mark
    mov r13, rax
.Lthc_req:
    mov rdi, r13
    call av_request_reset
    mov rdi, rbx
    call av_request_read
    cmp rax, -1
    je .Lthc_done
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
    cmp qword ptr [rip + av_keep_alive], 0
    jne .Lthc_req
.Lthc_done:
    call av_carry_clear
    mov qword ptr [rip + av_active_ssl], 0
    mov qword ptr [rip + av_tls_active], 0
    mov qword ptr [rip + av_client_fd], -1
.Lthc_free:
    mov rdi, r12
    call av_tls_close
.Lthc_close:
    mov eax, SYS_close
    mov rdi, rbx
    syscall
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

tls_worker_loop:
    push rbx
    sub rsp, 32
    call av_db_forget
    call av_install_crash_handlers
1:  cmp qword ptr [rip + av_tls_reload_flag], 0
    je 10f
    call av_tls_reload_certs
10: mov dword ptr [rsp + 16], 16
    mov eax, SYS_accept4
    mov rdi, [rip + tls_listen_fd]
    mov rsi, rsp
    lea rdx, [rsp + 16]
    mov r10d, 0x80000
    syscall
    test rax, rax
    js 1b
    mov rdi, rax
    mov esi, [rsp + 4]
    call tls_handle_conn
    jmp 1b

command "serve:tls", av_serve_tls, "Serve HTTPS natively via OpenSSL (TLS_HOST, TLS_PORT, TLS_CERT, TLS_KEY)"
.globl av_serve_tls
av_serve_tls:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    # Resolve cert & key paths
    cstr rdi, "TLS_CERT"
    lea rsi, [rip + def_cert]
    call av_env_or
    mov r14, rax
    cstr rdi, "TLS_KEY"
    lea rsi, [rip + def_key]
    call av_env_or
    mov r15, rax
    mov [rip + tls_cert_p], r14
    mov [rip + tls_key_p], r15
    mov rdi, r14
    mov rsi, r15
    call ensure_tls_cert
    # Create SSL_CTX
    call TLS_server_method@PLT
    mov rdi, rax
    call SSL_CTX_new@PLT
    test rax, rax
    jz .Lst_ssl_err
    mov [rip + tls_ctx], rax
    # Enforce TLS 1.3 ONLY (RFC 8446 — drop legacy TLS 1.0/1.1/1.2)
    mov rdi, rax
    mov esi, SSL_CTRL_SET_MIN_PROTO_VER
    mov edx, TLS1_3_VERSION
    xor ecx, ecx
    call SSL_CTX_ctrl@PLT
    # Prefer FIPS 203 Post-Quantum Hybrid Key Exchange (X25519MLKEM768) + X25519 + P-256
    mov rdi, [rip + tls_ctx]
    mov esi, SSL_CTRL_SET_GROUPS_LIST
    xor edx, edx
    lea rcx, [rip + pq_groups]
    call SSL_CTX_ctrl@PLT
    # Advertise ALPN h2 + http/1.1 & register multi-domain SNI router callback
    mov rdi, [rip + tls_ctx]
    lea rsi, [rip + tls_alpn_cb]
    xor edx, edx
    call SSL_CTX_set_alpn_select_cb@PLT
    mov rdi, [rip + tls_ctx]
    mov esi, SSL_CTRL_SET_TLSEXT_SNI_CB
    lea rdx, [rip + tls_sni_cb]
    call SSL_CTX_callback_ctrl@PLT
    mov rdi, [rip + tls_ctx]
    mov rsi, r14
    mov edx, SSL_FILETYPE_PEM
    call SSL_CTX_use_certificate_file@PLT
    cmp eax, 1
    jne .Lst_cert_err
    mov rdi, [rip + tls_ctx]
    mov rsi, r15
    mov edx, SSL_FILETYPE_PEM
    call SSL_CTX_use_PrivateKey_file@PLT
    cmp eax, 1
    jne .Lst_cert_err
    # Resolve TLS_HOST / TLS_PORT
    cstr rdi, "TLS_HOST"
    call av_env
    test rdx, rdx
    jnz 1f
    cstr rdi, "APP_HOST"
    cstr rsi, "127.0.0.1"
    call av_env_or
1:  mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov r14, rax
    # Parse IPv4 via inet_pton(AF_INET=2, host, &addr)
    mov edi, 2
    mov rsi, r14
    lea rdx, [rsp + 4]
    call inet_pton@PLT
    cmp eax, 1
    jne .Lst_host_err
    cstr rdi, "TLS_PORT"
    mov esi, 8443
    call av_env_int
    mov r13, rax
    cstr rdi, "SERVER_WORKERS"
    mov esi, 4
    call av_env_int
    cmp rax, 1
    jge 2f
    mov eax, 1
2:  cmp rax, MAX_TLS_WORKERS
    jle 3f
    mov eax, MAX_TLS_WORKERS
3:  mov [rip + tls_nworkers], rax
    # Bind listening socket
    mov eax, SYS_socket
    mov edi, 2
    mov esi, 1 | 0x80000
    xor edx, edx
    syscall
    test rax, rax
    js .Lst_bind_err
    mov rbx, rax
    mov [rip + tls_listen_fd], rax
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 1
    mov edx, 2
    lea r10, [rip + tls_one]
    mov r8d, 4
    syscall
    mov word ptr [rsp], 2
    mov eax, r13d
    xchg al, ah
    mov [rsp + 2], ax
    mov qword ptr [rsp + 8], 0
    mov eax, SYS_bind
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 16
    syscall
    test rax, rax
    js .Lst_bind_err
    mov eax, SYS_listen
    mov rdi, rbx
    mov esi, 1024
    syscall
    mov edi, 13                       # SIGPIPE = SIG_IGN
    mov esi, 1
    call tls_set_sig
    mov edi, 15                       # SIGTERM
    lea rsi, [rip + tls_stop_handler]
    call tls_set_sig
    mov edi, 2                        # SIGINT
    lea rsi, [rip + tls_stop_handler]
    call tls_set_sig
    mov edi, 1                        # SIGHUP (zero-downtime cert reload)
    lea rsi, [rip + tls_master_sighup]
    call tls_set_sig
    # Banner
    call av_sb_reset
    cstr rdi, "\n   INFO  Asmvel native TLS server running on [https://"
    call av_sb_cstr
    mov rdi, r14
    call av_sb_cstr
    mov dil, ':'
    call av_sb_char
    mov rdi, r13
    call av_sb_int
    cstr rdi, "] (OpenSSL 3.5 TLS 1.3 PQ + HTTP/2 + HTTP/1.1, zero Go).\n\n  Press Ctrl+C to stop the server\n\n"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_print_cstr
    # Start co-hosted native HTTP/3 over QUIC UDP listener on the same TLS_PORT if linked
    mov rax, [rip + av_h3_start_background@GOTPCREL]
    test rax, rax
    jz .Lst_noh3
    mov rdi, r14                      # host
    mov rsi, r13                      # port
    call rax
.Lst_noh3:
    # Spawn workers
    xor r15d, r15d
.Lst_spawn:
    cmp r15, [rip + tls_nworkers]
    jae .Lst_wait
    mov eax, SYS_fork
    syscall
    test rax, rax
    js .Lst_wait
    jz .Lst_child
    lea rcx, [rip + tls_wpids]
    mov [rcx + r15*8], rax
    inc r15
    jmp .Lst_spawn
.Lst_child:
    mov eax, 157                      # PR_SET_PDEATHSIG
    mov edi, 1
    mov esi, 15
    syscall
    mov edi, 15
    xor esi, esi
    call tls_set_sig
    mov edi, 2
    xor esi, esi
    call tls_set_sig
    mov edi, 1                        # SIGHUP (live cert reload in worker)
    lea rsi, [rip + tls_worker_sighup]
    call tls_set_sig
    call tls_worker_loop
    mov eax, SYS_exit_group
    xor edi, edi
    syscall
.Lst_wait:
    cmp qword ptr [rip + tls_stopping], 0
    jne .Lst_ok
    mov eax, SYS_wait4
    mov rdi, -1
    lea rsi, [rsp + 24]
    xor edx, edx
    xor r10d, r10d
    syscall
    cmp rax, -4
    je .Lst_wait
    test rax, rax
    jg .Lst_wait
.Lst_ok:
    xor eax, eax
    jmp 9f
.Lst_ssl_err:
    cstr rdi, "TLS: SSL_CTX_new failed\n"
    jmp 8f
.Lst_cert_err:
    cstr rdi, "TLS: failed to load certificate or private key\n"
    jmp 8f
.Lst_host_err:
    cstr rdi, "TLS_HOST must be an IPv4 address\n"
    jmp 8f
.Lst_bind_err:
    cstr rdi, "TLS: bind() failed\n"
8:  call av_eprint_cstr
    mov eax, 1
9:  add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
