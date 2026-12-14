# ============================================================================
#  db_mysql.s - Pure x86-64 assembly MySQL 8.4 wire protocol v10 driver
#
#  Supports:
#    - DATABASE_URL=mysql://user:pass@host:port/db  or  DB_HOST/PORT/DATABASE/USERNAME/PASSWORD
#    - caching_sha2_password (fast auth + RSA-OAEP-SHA1 full auth)
#    - mysql_native_password (SHA-1 scramble)
#    - Persistent per-worker TCP connection with transparent reconnect
#    - Buffered 64 KiB socket reader, multi-statement SQL, arena AVRes results
# ============================================================================
.include "asmvel.inc"

.equ DB_DRV_MYSQL, 1
.equ RES_DRIVER,   0
.equ RES_NCOLS,    8
.equ RES_NROWS,    16
.equ RES_CUR,      24
.equ RES_NAMES,    32
.equ RES_TYPES,    40
.equ RES_CELLS,    48
.equ RES_CAP,      56
.equ RES_SIZE,     64

.equ MY_RX_CAP,    65536
.equ MY_PKT_CAP,   262144
.equ MY_STMT_CAP,  64
.equ MY_STMT_MASK, 63
.equ MY_STMT_ENT,  24                 # hash(8), sql_len(8), stmt_id(4), nparams(2), ncols(2)

.bss
.balign 16
my_rx_buf:   .skip MY_RX_CAP
my_pkt_buf:  .skip MY_PKT_CAP
my_stmt_tab: .skip MY_STMT_CAP * MY_STMT_ENT
my_nonce:    .skip 32
my_host_buf: .skip 256
my_port_buf: .skip 32
my_user_buf: .skip 128
my_pass_buf: .skip 256
my_db_buf:   .skip 128

.data
.balign 8
my_fd:       .quad -1
my_rx_pos:   .quad 0
my_rx_len:   .quad 0
my_seq:      .quad 0
my_affected:     .quad 0
my_last_id:      .quad 0
my_cfg_ok:       .quad 0
my_override_url: .quad 0              # dynamic runtime mysql:// URL override (no .env required)
my_stmt_hits:    .quad 0              # per-worker binary prepared statement cache hits

.section .rodata
my_def_host: .asciz "127.0.0.1"
my_def_port: .asciz "3306"
my_def_user: .asciz "root"
my_def_empty:.asciz ""
my_p_sha2:   .asciz "caching_sha2_password"
my_p_native: .asciz "mysql_native_password"

.text

# Copy C string rsi into fixed buffer rdi (max rdx bytes including NUL)
my_strcpy_n:
    test rdx, rdx
    jz 9f
    dec rdx
1:  test rdx, rdx
    jz 2f
    mov al, [rsi]
    test al, al
    jz 2f
    mov [rdi], al
    inc rdi
    inc rsi
    dec rdx
    jmp 1b
2:  mov byte ptr [rdi], 0
9:  ret

# Load connection parameters into static buffers (once per process)
my_load_cfg:
    cmp qword ptr [rip + my_cfg_ok], 0
    jne 9f
    push rbx
    push r12
    sub rsp, 56                       # [0..47] url fields[6]
    # defaults
    lea rdi, [rip + my_host_buf]
    lea rsi, [rip + my_def_host]
    mov edx, 256
    call my_strcpy_n
    lea rdi, [rip + my_port_buf]
    lea rsi, [rip + my_def_port]
    mov edx, 32
    call my_strcpy_n
    lea rdi, [rip + my_user_buf]
    lea rsi, [rip + my_def_user]
    mov edx, 128
    call my_strcpy_n
    mov byte ptr [rip + my_pass_buf], 0
    mov byte ptr [rip + my_db_buf], 0
    # 1) DB_* env vars (from .env or environment)
    cstr rdi, "DB_HOST"
    call av_env
    test rdx, rdx
    jz 11f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + my_host_buf]
    mov rsi, rax
    mov edx, 256
    call my_strcpy_n
11: cstr rdi, "DB_PORT"
    call av_env
    test rdx, rdx
    jz 12f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + my_port_buf]
    mov rsi, rax
    mov edx, 32
    call my_strcpy_n
12: cstr rdi, "DB_USERNAME"
    call av_env
    test rdx, rdx
    jz 13f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + my_user_buf]
    mov rsi, rax
    mov edx, 128
    call my_strcpy_n
13: cstr rdi, "DB_PASSWORD"
    call av_env
    test rax, rax
    jz 14f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + my_pass_buf]
    mov rsi, rax
    mov edx, 256
    call my_strcpy_n
14: cstr rdi, "DB_DATABASE"
    call av_env
    test rdx, rdx
    jz 2f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + my_db_buf]
    mov rsi, rax
    mov edx, 128
    call my_strcpy_n
2:  # 2) Dynamic runtime URL override (av_db_use / av_mysql_use_url) or DATABASE_URL
    mov rax, [rip + my_override_url]
    test rax, rax
    jz 20f
    mov rdi, rax
    mov rsi, rsp
    call av_parse_db_url
    test eax, eax
    jnz 201f
    jmp 25f
20: cstr rdi, "DATABASE_URL"
    call av_env
    test rdx, rdx
    jz 25f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov rdi, rax
    mov rsi, rsp
    call av_parse_db_url
    test eax, eax
    jz 25f
201: mov rax, [rsp + 8]               # user
    cmp byte ptr [rax], 0
    je 21f
    lea rdi, [rip + my_user_buf]
    mov rsi, rax
    mov edx, 128
    call my_strcpy_n
21: mov rax, [rsp + 16]               # pass
    cmp byte ptr [rax], 0
    je 22f
    lea rdi, [rip + my_pass_buf]
    mov rsi, rax
    mov edx, 256
    call my_strcpy_n
22: mov rax, [rsp + 24]               # host
    cmp byte ptr [rax], 0
    je 23f
    lea rdi, [rip + my_host_buf]
    mov rsi, rax
    mov edx, 256
    call my_strcpy_n
23: mov rax, [rsp + 32]               # port
    cmp byte ptr [rax], 0
    je 24f
    lea rdi, [rip + my_port_buf]
    mov rsi, rax
    mov edx, 32
    call my_strcpy_n
24: mov rax, [rsp + 40]               # db
    cmp byte ptr [rax], 0
    je 25f
    lea rdi, [rip + my_db_buf]
    mov rsi, rax
    mov edx, 128
    call my_strcpy_n
25: mov qword ptr [rip + my_cfg_ok], 1
    add rsp, 56
    pop r12
    pop rbx
9:  ret

# Set dynamic runtime MySQL URL (rdi = mysql://... C-string or 0 for .env default)
.globl av_mysql_use_url
av_mysql_use_url:
    mov [rip + my_override_url], rdi
    mov qword ptr [rip + my_cfg_ok], 0
    jmp my_close

# Reset per-worker MySQL binary prepared statement cache (called on close/fork)
.globl av_mysql_stmt_cache_reset
av_mysql_stmt_cache_reset:
    lea rdi, [rip + my_stmt_tab]
    xor eax, eax
    mov ecx, (MY_STMT_CAP * MY_STMT_ENT) / 8
    rep stosq
    ret

.globl av_mysql_stmt_cache_hits
av_mysql_stmt_cache_hits:
    mov rax, [rip + my_stmt_hits]
    ret

# Forget inherited socket after fork()
.globl av_mysql_forget
av_mysql_forget:
    mov qword ptr [rip + my_fd], -1
    mov qword ptr [rip + my_rx_pos], 0
    mov qword ptr [rip + my_rx_len], 0
    jmp av_mysql_stmt_cache_reset

my_close:
    mov rdi, [rip + my_fd]
    test rdi, rdi
    js 1f
    mov eax, SYS_close
    syscall
1:  mov qword ptr [rip + my_fd], -1
    mov qword ptr [rip + my_rx_pos], 0
    mov qword ptr [rip + my_rx_len], 0
    jmp av_mysql_stmt_cache_reset

# Buffered read of exact rsi bytes into rdi -> rax = 0 ok, -1 err
my_read_exact:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
1:  test r12, r12
    jz .Lmre_ok
    mov rax, [rip + my_rx_len]
    sub rax, [rip + my_rx_pos]
    jnz 2f
    # refill rx_buf
    mov qword ptr [rip + my_rx_pos], 0
    mov qword ptr [rip + my_rx_len], 0
11: mov eax, SYS_read
    mov rdi, [rip + my_fd]
    lea rsi, [rip + my_rx_buf]
    mov edx, MY_RX_CAP
    syscall
    cmp rax, -4                       # EINTR
    je 11b
    test rax, rax
    jle .Lmre_err
    mov [rip + my_rx_len], rax
2:  mov rcx, rax
    cmp r12, rcx
    cmovb rcx, r12
    mov rdi, rbx
    lea rsi, [rip + my_rx_buf]
    add rsi, [rip + my_rx_pos]
    mov r13, rcx
    rep movsb
    add [rip + my_rx_pos], r13
    add rbx, r13
    sub r12, r13
    jmp 1b
.Lmre_ok:
    xor eax, eax
    jmp 9f
.Lmre_err:
    mov rax, -1
9:  pop r13
    pop r12
    pop rbx
    ret

# Read one MySQL packet -> rax = payload len (or -1 err), rdx = ptr
# Fast path: zero-copy slice directly out of my_rx_buf when full packet is buffered!
my_read_pkt:
    # Check if full header + payload already sits in my_rx_buf (post-handshake: my_seq > 0)
    cmp qword ptr [rip + my_seq], 0
    je .Lmrp_slow
    mov rcx, [rip + my_rx_pos]
    mov r8, [rip + my_rx_len]
    sub r8, rcx                       # r8 = avail bytes in my_rx_buf
    cmp r8, 4
    jb .Lmrp_slow
    lea r9, [rip + my_rx_buf]
    mov eax, [r9 + rcx]
    mov edx, eax
    and edx, 0x00ffffff               # payload len
    lea r10, [rdx + 4]
    cmp r8, r10
    jb .Lmrp_slow
    # Zero-copy hit! Advance my_rx_pos, bump my_seq, return slice in (rax=len, rdx=ptr)
    shr eax, 24
    inc eax
    and eax, 0xff
    mov [rip + my_seq], rax
    add rcx, 4
    lea r8, [r9 + rcx]                # payload ptr
    add rcx, rdx
    mov [rip + my_rx_pos], rcx
    mov rax, rdx
    mov rdx, r8
    ret
.Lmrp_slow:
    push rbx
    push r12
    sub rsp, 8
    mov rdi, rsp
    mov esi, 4
    call my_read_exact
    test rax, rax
    js .Lmrp_err
    mov eax, [rsp]
    mov r12d, eax
    and r12d, 0x00ffffff              # payload length
    shr eax, 24
    inc eax
    and eax, 0xff
    mov [rip + my_seq], rax           # next expected seq
    cmp r12, MY_PKT_CAP
    jbe 1f
    # dynamically allocate in arena if huge packet
    mov rdi, r12
    inc rdi
    call av_alloc
    mov rbx, rax
    jmp 2f
1:  lea rbx, [rip + my_pkt_buf]
2:  mov rdi, rbx
    mov rsi, r12
    call my_read_exact
    test rax, rax
    js .Lmrp_err
    mov byte ptr [rbx + r12], 0
    mov rax, r12
    mov rdx, rbx
    jmp 9f
.Lmrp_err:
    mov rax, -1
    xor edx, edx
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# Write one MySQL packet: rdi = payload, rsi = len -> rax = 0 ok, -1 err
# Fast path: single zero-alloc SYS_writev(2 iovecs: 4-byte hdr + payload)!
my_write_pkt:
    push rbx
    push r12
    push r13
    sub rsp, 48                       # [0..31] iovec[2], [32..35] 4-byte pkt hdr
    mov rbx, rdi
    mov r12, rsi
    mov rax, r12
    and eax, 0x00ffffff
    mov rcx, [rip + my_seq]
    and ecx, 0xff
    shl ecx, 24
    or eax, ecx
    mov [rsp + 32], eax
    inc qword ptr [rip + my_seq]
    lea rax, [rsp + 32]
    mov [rsp], rax
    mov qword ptr [rsp + 8], 4
    mov [rsp + 16], rbx
    mov [rsp + 24], r12
    lea r13, [r12 + 4]                # total bytes to send
1:  mov eax, 20                       # SYS_writev
    mov rdi, [rip + my_fd]
    mov rsi, rsp
    mov edx, 2
    syscall
    cmp rax, -4                       # EINTR
    je 1b
    cmp rax, r13
    jne 2f
    xor eax, eax
    jmp 9f
2:  test rax, rax
    js .Lmwp_err
    # Partial writev fallback: finish remaining bytes cleanly
    cmp rax, 4
    jae 3f
    mov rdi, [rip + my_fd]
    lea rsi, [rsp + 32 + rax]
    mov edx, 4
    sub rdx, rax
    call av_net_write_all
    test rax, rax
    js .Lmwp_err
    mov rdi, [rip + my_fd]
    mov rsi, rbx
    mov rdx, r12
    call av_net_write_all
    jmp 9f
3:  sub rax, 4
    mov rdi, [rip + my_fd]
    lea rsi, [rbx + rax]
    mov rdx, r12
    sub rdx, rax
    call av_net_write_all
    jmp 9f
.Lmwp_err:
    mov rax, -1
9:  add rsp, 48
    pop r13
    pop r12
    pop rbx
    ret

# Read length-encoded integer at rdi -> rax = value, rdx = next ptr
my_lenenc_int:
    movzx eax, byte ptr [rdi]
    inc rdi
    cmp eax, 0xfb
    jb 9f
    cmp eax, 0xfc
    je 1f
    cmp eax, 0xfd
    je 2f
    cmp eax, 0xfe
    je 3f
    mov rax, -1                       # 0xfb = NULL
    jmp 9f
1:  movzx eax, word ptr [rdi]
    add rdi, 2
    jmp 9f
2:  movzx eax, word ptr [rdi]
    movzx ecx, byte ptr [rdi + 2]
    shl ecx, 16
    or eax, ecx
    add rdi, 3
    jmp 9f
3:  mov rax, [rdi]
    add rdi, 8
9:  mov rdx, rdi
    ret

# Compute auth scramble into out[32] rdx for plugin name C string rdi, password C string rsi
# Uses my_nonce[0..19]. Returns rax = response length (0, 20, or 32).
my_auth_response:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 104                      # [0..31] h1, [32..63] h2, [64..95] tmp
    mov rbx, rdi                      # plugin name
    mov r12, rsi                      # password
    mov r13, rdx                      # out
    mov rdi, r12
    call av_strlen
    mov r14, rax                      # pw_len
    test r14, r14
    jz .Lmar_empty
    # Check if mysql_native_password
    mov rdi, rbx
    lea rsi, [rip + my_p_native]
    call strcmp@PLT
    test eax, eax
    jz .Lmar_native
    # Default: caching_sha2_password
    # h1 = SHA256(pw)
    mov rdi, r12
    mov rsi, r14
    mov rdx, rsp
    call av_sha256
    # h2 = SHA256(h1)
    mov rdi, rsp
    mov esi, 32
    lea rdx, [rsp + 32]
    call av_sha256
    # buf = h2[32] || nonce[20] (52 bytes in arena)
    mov edi, 52
    call av_alloc
    mov rdi, rax
    lea rsi, [rsp + 32]
    mov ecx, 32
    rep movsb
    lea rsi, [rip + my_nonce]
    mov ecx, 20
    rep movsb
    sub rdi, 52
    mov esi, 52
    lea rdx, [rsp + 64]
    call av_sha256
    # out = h1 XOR h3 (32 bytes)
    xor ecx, ecx
1:  mov al, [rsp + rcx]
    xor al, [rsp + 64 + rcx]
    mov [r13 + rcx], al
    inc ecx
    cmp ecx, 32
    jb 1b
    mov eax, 32
    jmp 9f
.Lmar_native:
    # h1 = SHA1(pw)
    mov rdi, r12
    mov rsi, r14
    mov rdx, rsp
    call av_sha1
    # h2 = SHA1(h1)
    mov rdi, rsp
    mov esi, 20
    lea rdx, [rsp + 32]
    call av_sha1
    # buf = nonce[20] || h2[20] (40 bytes)
    mov edi, 40
    call av_alloc
    mov rdi, rax
    lea rsi, [rip + my_nonce]
    mov ecx, 20
    rep movsb
    lea rsi, [rsp + 32]
    mov ecx, 20
    rep movsb
    sub rdi, 40
    mov esi, 40
    lea rdx, [rsp + 64]
    call av_sha1
    xor ecx, ecx
2:  mov al, [rsp + rcx]
    xor al, [rsp + 64 + rcx]
    mov [r13 + rcx], al
    inc ecx
    cmp ecx, 20
    jb 2b
    mov eax, 20
    jmp 9f
.Lmar_empty:
    xor eax, eax
9:  add rsp, 104
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Save ERR packet (rdi = pkt, rsi = len) into av_db_last_error
my_save_err:
    push rbx
    cmp rsi, 3
    jbe 8f
    lea rbx, [rdi + 3]
    sub rsi, 3
    cmp rsi, 6
    jb 1f
    cmp byte ptr [rbx], '#'
    jne 1f
    add rbx, 6
    sub rsi, 6
1:  mov rdi, rbx
    call av_dup
    mov [rip + av_db_last_error], rax
    pop rbx
    ret
8:  cstr rax, "MySQL error"
    mov [rip + av_db_last_error], rax
    pop rbx
    ret

# Connect and authenticate to MySQL server -> rax = 0 ok, -1 err
my_connect:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 648                      # [0..511] out/rsa buf, [512..543] auth_resp, [544] plugin ptr, [552] pkt_end
    call my_load_cfg
    call my_close
    lea rdi, [rip + my_host_buf]
    lea rsi, [rip + my_port_buf]
    mov edx, 10
    call av_tcp_connect
    test rax, rax
    js .Lmc_conn_err
    mov [rip + my_fd], rax
    # 1) Read Initial Handshake packet
    call my_read_pkt
    test rax, rax
    js .Lmc_fail
    mov rbx, rdx                      # cursor
    lea r12, [rdx + rax]              # end
    mov [rsp + 552], r12
    cmp byte ptr [rbx], 0xff
    je .Lmc_srv_err
    cmp byte ptr [rbx], 10
    jne .Lmc_fail
    inc rbx                           # skip protocol version 10
    # skip server_version C string
1:  cmp rbx, r12
    jae .Lmc_fail
    cmp byte ptr [rbx], 0
    lea rbx, [rbx + 1]
    jne 1b
    add rbx, 4                        # skip connection_id
    # copy 8 bytes of auth_plugin_data_part_1 into my_nonce[0..7]
    mov rax, [rbx]
    mov [rip + my_nonce], rax
    add rbx, 9                        # 8 bytes + filler
    movzx r13d, word ptr [rbx]        # cap_low
    add rbx, 2
    add rbx, 3                        # charset (1) + status_flags (2)
    movzx eax, word ptr [rbx]         # cap_high
    shl eax, 16
    or r13d, eax                      # server capabilities
    add rbx, 2
    movzx r14d, byte ptr [rbx]        # auth_plugin_data_len
    add rbx, 11                       # len (1) + reserved (10)
    # auth_plugin_data_part_2: max(13, r14d - 8) bytes; copy 12 bytes into my_nonce[8..19]
    mov eax, r14d
    sub eax, 8
    cmp eax, 13
    jge 2f
    mov eax, 13
2:  mov r15d, eax
    mov rax, [rbx]
    mov [rip + my_nonce + 8], rax
    mov eax, [rbx + 8]
    mov [rip + my_nonce + 16], eax
    add rbx, r15
    # auth_plugin_name (if present in packet, else caching_sha2_password)
    lea r15, [rip + my_p_sha2]
    cmp rbx, r12
    jae 3f
    cmp byte ptr [rbx], 0
    je 3f
    mov rdi, rbx
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call av_dup
    mov r15, rax
3:  mov [rsp + 544], r15
    # 2) Build HandshakeResponse41 in [rsp]
    # capabilities: LONG_PASSWORD|LONG_FLAG|PROTOCOL_41|TRANSACTIONS|SECURE_CONN|MULTI_STMT|MULTI_RES|PLUGIN_AUTH
    mov eax, 0x000BA205
    cmp byte ptr [rip + my_db_buf], 0
    je 31f
    or eax, 8                         # CLIENT_CONNECT_WITH_DB
31: mov [rsp], eax
    mov dword ptr [rsp + 4], 0x01000000   # max_packet_size 16MB
    mov byte ptr [rsp + 8], 45            # utf8mb4_general_ci
    lea rdi, [rsp + 9]
    xor eax, eax
    mov ecx, 23
    rep stosb
    lea rbx, [rsp + 32]               # write cursor
    # username\0
    lea rsi, [rip + my_user_buf]
32: mov al, [rsi]
    mov [rbx], al
    inc rsi
    inc rbx
    test al, al
    jnz 32b
    # auth response
    mov rdi, [rsp + 544]
    lea rsi, [rip + my_pass_buf]
    lea rdx, [rsp + 512]
    call my_auth_response
    mov [rbx], al
    inc rbx
    mov rdi, rbx
    lea rsi, [rsp + 512]
    mov rcx, rax
    rep movsb
    mov rbx, rdi
    # database\0 (if non-empty)
    cmp byte ptr [rip + my_db_buf], 0
    je 34f
    lea rsi, [rip + my_db_buf]
33: mov al, [rsi]
    mov [rbx], al
    inc rsi
    inc rbx
    test al, al
    jnz 33b
34: # auth_plugin_name\0
    mov rsi, [rsp + 544]
35: mov al, [rsi]
    mov [rbx], al
    inc rsi
    inc rbx
    test al, al
    jnz 35b
    # send HandshakeResponse41
    mov rdi, rsp
    mov rsi, rbx
    sub rsi, rsp
    call my_write_pkt
    test rax, rax
    js .Lmc_fail

    # 3) Auth response loop (handles OK, ERR, AuthSwitchRequest 0xFE, AuthMoreData 0x01)
.Lmc_auth_loop:
    call my_read_pkt
    test rax, rax
    js .Lmc_fail
    mov rbx, rdx
    mov r12, rax
    movzx ecx, byte ptr [rbx]
    test ecx, ecx                     # 0x00 OK
    jz .Lmc_ok
    cmp ecx, 0xff                     # ERR
    je .Lmc_srv_err
    cmp ecx, 0xfe                     # AuthSwitchRequest
    je .Lmc_switch
    cmp ecx, 0x01                     # AuthMoreData (caching_sha2_password)
    je .Lmc_more
    jmp .Lmc_fail

.Lmc_switch:
    # 0xfe + plugin_name\0 + auth_data (20 bytes)
    lea rdi, [rbx + 1]
    mov r13, rdi
    call av_strlen
    lea r14, [r13 + rax + 1]          # new nonce
    # copy up to 20 bytes into my_nonce
    lea rdi, [rip + my_nonce]
    mov rsi, r14
    mov ecx, 20
    rep movsb
    mov rdi, r13
    lea rsi, [rip + my_pass_buf]
    lea rdx, [rsp + 512]
    call my_auth_response
    lea rdi, [rsp + 512]
    mov rsi, rax
    call my_write_pkt
    test rax, rax
    js .Lmc_fail
    jmp .Lmc_auth_loop

.Lmc_more:
    cmp r12, 2
    jb .Lmc_fail
    movzx ecx, byte ptr [rbx + 1]
    cmp ecx, 3                        # 0x03 = fast auth success -> read final OK
    je .Lmc_auth_loop
    cmp ecx, 4                        # 0x04 = perform full auth (RSA-OAEP)
    jne .Lmc_fail
    # Request server RSA public key (1 byte: 0x02)
    mov byte ptr [rsp], 2
    mov rdi, rsp
    mov esi, 1
    call my_write_pkt
    test rax, rax
    js .Lmc_fail
    call my_read_pkt
    test rax, rax
    js .Lmc_fail
    cmp byte ptr [rdx], 1
    jne .Lmc_srv_err
    # PEM public key is at [rdx + 1 .. rdx + rax - 1]
    lea r13, [rdx + 1]
    lea r14, [rax - 1]
    # Build plain = (password || '\0') XOR repeated(my_nonce[0..19])
    lea rdi, [rip + my_pass_buf]
    call av_strlen
    lea r15, [rax + 1]                # pw_len + 1
    mov rdi, r15
    call av_alloc
    mov rbp, rax
    lea r9, [rip + my_pass_buf]
    lea r10, [rip + my_nonce]
    xor ecx, ecx
41: cmp rcx, r15
    jae 42f
    mov rax, rcx
    xor edx, edx
    mov r8d, 20
    div r8d
    mov al, [r9 + rcx]
    xor al, [r10 + rdx]
    mov [rbp + rcx], al
    inc rcx
    jmp 41b
42: # RSA-OAEP-SHA1 encrypt into [rsp] (512 bytes max)
    mov rdi, r13
    mov rsi, r14
    mov rdx, rbp
    mov rcx, r15
    mov r8, rsp
    call av_rsa_oaep_encrypt
    test rax, rax
    js .Lmc_fail
    mov rdi, rsp
    mov rsi, rax
    call my_write_pkt
    test rax, rax
    js .Lmc_fail
    jmp .Lmc_auth_loop

.Lmc_srv_err:
    mov rdi, rbx
    mov rsi, r12
    call my_save_err
    call my_close
    mov rax, -1
    jmp 9f
.Lmc_conn_err:
    cstr rax, "cannot connect to MySQL server"
    mov [rip + av_db_last_error], rax
    mov rax, -1
    jmp 9f
.Lmc_fail:
    cstr rax, "MySQL authentication/protocol failed"
    mov [rip + av_db_last_error], rax
    call my_close
    mov rax, -1
    jmp 9f
.Lmc_ok:
    xor eax, eax
9:  add rsp, 648
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Ensure connected -> rax = 0 ok, -1 err
my_ensure_conn:
    cmp qword ptr [rip + my_fd], 0
    jge 1f
    jmp my_connect
1:  xor eax, eax
    ret

# ====================================================== SQL formatting =====
# Format SQL (rdi = C string) with binds (rsi = {p,l}[], rdx = count) into arena -> (rax, rdx)
my_format_sql:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 40                       # [0] out_buf, [8] out_len, [16] out_cap, [24] auto_idx, [32] quote
    mov rbx, rdi                      # sql cursor
    mov r12, rsi                      # binds
    mov r13, rdx                      # bind count
    # fast path: count == 0
    test r13, r13
    jnz 0f
    call av_strlen
    mov rdx, rax
    mov rax, rbx
    jmp 9f
0:  # calculate generous upper bound: strlen(sql) + sum(bind_len)*2 + bind_count*6 + 64
    call av_strlen
    mov r14, rax
    add r14, 64
    xor ecx, ecx
10: cmp rcx, r13
    jae 11f
    mov rax, rcx
    shl rax, 4
    mov rdx, [r12 + rax + 8]
    lea r14, [r14 + rdx*2 + 8]
    inc rcx
    jmp 10b
11: mov rdi, r14
    call av_alloc
    mov [rsp], rax                    # out_buf
    mov r14, rax                      # write cursor
    mov qword ptr [rsp + 24], 0       # auto_idx
    mov qword ptr [rsp + 32], 0       # active quote char (0, '\'', '"')
.Lmfs_loop:
    movzx eax, byte ptr [rbx]
    test al, al
    jz .Lmfs_done
    mov rcx, [rsp + 32]
    test rcx, rcx
    jz .Lmfs_unq
    # inside quoted string
    mov [r14], al
    inc r14
    inc rbx
    cmp al, '\\'
    jne 11f
    mov al, [rbx]
    test al, al
    jz .Lmfs_done
    mov [r14], al
    inc r14
    inc rbx
    jmp .Lmfs_loop
11: cmp eax, ecx
    jne .Lmfs_loop
    mov qword ptr [rsp + 32], 0
    jmp .Lmfs_loop
.Lmfs_unq:
    cmp al, 39                        # '\''
    je 12f
    cmp al, '"'
    je 12f
    cmp al, '?'
    je .Lmfs_param
    mov [r14], al
    inc r14
    inc rbx
    jmp .Lmfs_loop
12: mov [rsp + 32], rax
    mov [r14], al
    inc r14
    inc rbx
    jmp .Lmfs_loop
.Lmfs_param:
    inc rbx
    # check for optional positional digits (?1, ?2, ...)
    movzx eax, byte ptr [rbx]
    sub eax, '1'
    cmp eax, 8
    ja 21f
    xor r15d, r15d
20: movzx eax, byte ptr [rbx]
    sub eax, '0'
    cmp eax, 9
    ja 201f
    imul r15, r15, 10
    add r15, rax
    inc rbx
    jmp 20b
201: dec r15                          # 1-based -> 0-based
    jmp 22f
21: mov r15, [rsp + 24]
    inc qword ptr [rsp + 24]
22: cmp r15, r13
    jae .Lmfs_null
    shl r15, 4
    mov rbp, [r12 + r15]              # val ptr
    mov rcx, [r12 + r15 + 8]          # val len
    test rbp, rbp
    jz .Lmfs_null
    mov byte ptr [r14], 39            # '\''
    inc r14
23: test rcx, rcx
    jz 25f
    movzx eax, byte ptr [rbp]
    inc rbp
    dec rcx
    cmp al, 0
    je 240f
    cmp al, 10
    je 241f
    cmp al, 13
    je 242f
    cmp al, 26
    je 243f
    cmp al, '\\'
    je 244f
    cmp al, 39
    je 244f
    cmp al, '"'
    je 244f
    mov [r14], al
    inc r14
    jmp 23b
240: mov byte ptr [r14], '\\'
    mov byte ptr [r14 + 1], '0'
    add r14, 2
    jmp 23b
241: mov byte ptr [r14], '\\'
    mov byte ptr [r14 + 1], 'n'
    add r14, 2
    jmp 23b
242: mov byte ptr [r14], '\\'
    mov byte ptr [r14 + 1], 'r'
    add r14, 2
    jmp 23b
243: mov byte ptr [r14], '\\'
    mov byte ptr [r14 + 1], 'Z'
    add r14, 2
    jmp 23b
244: mov byte ptr [r14], '\\'
    mov [r14 + 1], al
    add r14, 2
    jmp 23b
25: mov byte ptr [r14], 39
    inc r14
    jmp .Lmfs_loop
.Lmfs_null:
    mov dword ptr [r14], 0x4c4c554e   # "NULL"
    add r14, 4
    jmp .Lmfs_loop
.Lmfs_done:
    mov byte ptr [r14], 0
    mov rax, [rsp]
    mov rdx, r14
    sub rdx, rax
9:  add rsp, 40
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Map MySQL wire column type (dil) -> AV type (1=INT, 2=FLOAT, 3=TEXT)
my_map_type:
    cmp dil, 0x01                     # TINY
    je 1f
    cmp dil, 0x02                     # SHORT
    je 1f
    cmp dil, 0x03                     # LONG
    je 1f
    cmp dil, 0x08                     # LONGLONG
    je 1f
    cmp dil, 0x09                     # INT24
    je 1f
    cmp dil, 0x0d                     # YEAR
    je 1f
    cmp dil, 0x00                     # DECIMAL
    je 2f
    cmp dil, 0x04                     # FLOAT
    je 2f
    cmp dil, 0x05                     # DOUBLE
    je 2f
    cmp dil, 0xf6                     # NEWDECIMAL
    je 2f
    mov eax, 3                        # TEXT
    ret
1:  mov eax, 1                        # INT
    ret
2:  mov eax, 2                        # FLOAT
    ret

# Drain any remaining result sets (when SERVER_MORE_RESULTS_EXISTS is set)
my_drain_more:
    push rbx
    push r12
    sub rsp, 8
.Ldm_next:
    call my_read_pkt
    test rax, rax
    js 9f
    mov rbx, rdx
    mov r12, rax
    movzx ecx, byte ptr [rbx]
    cmp ecx, 0xff
    je 9f
    test ecx, ecx                     # OK packet
    jnz 1f
    lea rdi, [rbx + 1]
    call my_lenenc_int                # affected
    mov rdi, rdx
    call my_lenenc_int                # last_id
    movzx eax, word ptr [rdx]         # status_flags
    test eax, 8
    jnz .Ldm_next
    jmp 9f
1:  # resultset: skip cols + EOF + rows + EOF
    mov rdi, rbx
    call my_lenenc_int
    mov rbx, rax                      # ncols
2:  test rbx, rbx
    jz 3f
    call my_read_pkt
    test rax, rax
    js 9f
    dec rbx
    jmp 2b
3:  call my_read_pkt                  # EOF after cols
    test rax, rax
    js 9f
4:  call my_read_pkt                  # row or EOF
    test rax, rax
    js 9f
    cmp byte ptr [rdx], 0xff
    je 9f
    cmp byte ptr [rdx], 0xfe
    jne 4b
    cmp rax, 9
    jae 4b
    cmp rax, 5
    jb 9f
    movzx eax, word ptr [rdx + 3]     # status_flags
    test eax, 8
    jnz .Ldm_next
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# Core query execution: rdi = sql_p, rsi = sql_l, edx = want_res (1=return AVRes*, 0=return 0 ok / 1 err)
# Retries once on connection drop.
my_exec_raw:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 40                       # [0] sql_p, [8] sql_l, [16] want_res, [24] retried, [32] res
    mov [rsp], rdi
    mov [rsp + 8], rsi
    mov [rsp + 16], rdx
    mov qword ptr [rsp + 24], 0
.Lmer_try:
    call my_ensure_conn
    test rax, rax
    js .Lmer_err
    # Zero-alloc COM_QUERY (0x03) via single SYS_writev([4B hdr + 0x03], sql) — 0 arena alloc, 0 memcpy!
    mov r12, [rsp + 8]                # sql_l
    mov qword ptr [rip + my_seq], 0
    mov dil, 3                        # COM_QUERY
    mov rsi, [rsp]                    # sql_p
    mov rdx, r12
    call my_write_cmd_pkt
    test rax, rax
    js .Lmer_reconnect
    call my_read_pkt
    test rax, rax
    js .Lmer_reconnect
    mov rbx, rdx
    mov r12, rax
    movzx ecx, byte ptr [rbx]
    cmp ecx, 0xff                     # ERR
    je .Lmer_srv_err
    test ecx, ecx                     # 0x00 OK packet
    jz .Lmer_ok_pkt
    # Resultset!
    mov rdi, rbx
    call my_lenenc_int
    mov r13, rax                      # ncols
    # Allocate AVRes
    mov edi, RES_SIZE
    call av_alloc
    mov rbp, rax
    mov [rsp + 32], rbp
    mov qword ptr [rbp + RES_DRIVER], DB_DRV_MYSQL
    mov [rbp + RES_NCOLS], r13
    mov qword ptr [rbp + RES_NROWS], 0
    mov qword ptr [rbp + RES_CUR], -1
    lea rdi, [r13 * 8]
    call av_alloc
    mov [rbp + RES_NAMES], rax
    mov rdi, r13
    call av_alloc
    mov [rbp + RES_TYPES], rax
    # Initial row capacity: 64 rows
    mov qword ptr [rbp + RES_CAP], 64
    imul rdi, r13, 64 * 16
    call av_alloc
    mov [rbp + RES_CELLS], rax
    # Read ncols ColumnDefinition41 packets
    xor r14d, r14d
.Lmer_col:
    cmp r14, r13
    jae .Lmer_col_eof
    call my_read_pkt
    test rax, rax
    js .Lmer_err
    mov rdi, rdx
    # skip 4 lenenc strings: catalog, schema, table, org_table
    mov r15d, 4
1:  call my_lenenc_int
    lea rdi, [rdx + rax]
    dec r15d
    jnz 1b
    # 5th lenenc string: column name
    call my_lenenc_int
    mov rbx, rdx                      # name ptr
    mov r12, rax                      # name len
    lea r15, [rdx + rax]              # after name
    mov rdi, rbx
    mov rsi, r12
    call av_dup
    mov rcx, [rbp + RES_NAMES]
    mov [rcx + r14*8], rax
    # skip 6th lenenc string: org_name
    mov rdi, r15
    call my_lenenc_int
    lea rdi, [rdx + rax]
    # filler (1) + charset (2) + col_len (4) = 7 bytes -> then type (1 byte)
    movzx edi, byte ptr [rdi + 7]
    call my_map_type
    mov rcx, [rbp + RES_TYPES]
    mov [rcx + r14], al
    inc r14
    jmp .Lmer_col
.Lmer_col_eof:
    call my_read_pkt                  # EOF after columns
    test rax, rax
    js .Lmer_err
    # Read row packets until EOF (0xfe, len < 9)
.Lmer_row:
    call my_read_pkt
    test rax, rax
    js .Lmer_err
    mov rbx, rdx
    mov r12, rax
    cmp byte ptr [rbx], 0xff
    je .Lmer_srv_err
    cmp byte ptr [rbx], 0xfe
    jne 2f
    cmp r12, 9
    jb .Lmer_rows_done
2:  # ensure capacity
    mov rax, [rbp + RES_NROWS]
    cmp rax, [rbp + RES_CAP]
    jb 21f
    # double capacity in arena
    mov r14, [rbp + RES_CAP]
    shl r14, 1
    mov [rbp + RES_CAP], r14
    imul rdi, r14, 16
    imul rdi, r13
    call av_alloc
    mov r15, rax
    mov rdi, r15
    mov rsi, [rbp + RES_CELLS]
    mov rcx, [rbp + RES_NROWS]
    imul rcx, r13
    shl rcx, 4
    rep movsb
    mov [rbp + RES_CELLS], r15
21: # decode ncols fields of this row
    mov rax, [rbp + RES_NROWS]
    imul rax, r13
    shl rax, 4
    add rax, [rbp + RES_CELLS]
    mov r15, rax                      # cell cursor
    mov rdi, rbx                      # pkt cursor
    xor r14d, r14d
22: cmp r14, r13
    jae 25f
    cmp byte ptr [rdi], 0xfb          # SQL NULL
    jne 23f
    inc rdi
    mov qword ptr [r15], 0
    mov qword ptr [r15 + 8], 0
    jmp 24f
23: call my_lenenc_int
    # rax = len, rdx = data ptr
    push rdx
    push rax
    mov rdi, rdx
    mov rsi, rax
    call av_dup
    mov [r15], rax
    mov [r15 + 8], rdx
    pop rax
    pop rdx
    lea rdi, [rdx + rax]
24: add r15, 16
    inc r14
    jmp 22b
25: inc qword ptr [rbp + RES_NROWS]
    jmp .Lmer_row

.Lmer_rows_done:
    # check SERVER_MORE_RESULTS_EXISTS in EOF packet (bytes 3..4)
    cmp r12, 5
    jb 3f
    movzx eax, word ptr [rbx + 3]
    test eax, 8
    jz 3f
    call my_drain_more
3:  cmp qword ptr [rsp + 16], 0
    je .Lmer_ret_zero
    mov rax, [rsp + 32]
    jmp 9f

.Lmer_ok_pkt:
    lea rdi, [rbx + 1]
    call my_lenenc_int
    mov [rip + my_affected], rax
    mov rdi, rdx
    call my_lenenc_int
    mov [rip + my_last_id], rax
    movzx eax, word ptr [rdx]         # status_flags
    test eax, 8
    jz 4f
    call my_drain_more
4:  cmp qword ptr [rsp + 16], 0
    je .Lmer_ret_zero
    # return empty AVRes (0 rows) if caller prepared a non-SELECT
    mov edi, RES_SIZE
    call av_alloc
    mov qword ptr [rax + RES_DRIVER], DB_DRV_MYSQL
    mov qword ptr [rax + RES_NCOLS], 0
    mov qword ptr [rax + RES_NROWS], 0
    mov qword ptr [rax + RES_CUR], -1
    jmp 9f

.Lmer_ret_zero:
    xor eax, eax
    jmp 9f

.Lmer_reconnect:
    call my_close
    cmp qword ptr [rsp + 24], 0
    jne .Lmer_err
    mov qword ptr [rsp + 24], 1
    jmp .Lmer_try

.Lmer_srv_err:
    mov rdi, rbx
    mov rsi, r12
    call my_save_err
.Lmer_err:
    cmp qword ptr [rsp + 16], 0
    je 81f
    xor eax, eax                      # NULL AVRes on error
    jmp 9f
81: mov eax, 1                        # nonzero rc on error
9:  add rsp, 40
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ============================================================= public API ==
# Zero-alloc command packet write: dil = cmd byte (e.g. 0x03 COM_QUERY / 0x16 COM_STMT_PREPARE),
# rsi = payload ptr, rdx = payload len -> rax = 0 ok, -1 err
my_write_cmd_pkt:
    push rbx
    push r12
    push r13
    sub rsp, 48                       # [0..31] iovec[2], [32..36] 4-byte hdr + 1-byte cmd
    mov rbx, rsi
    mov r12, rdx
    lea eax, [r12d + 1]               # packet payload len = 1 + sql_len
    and eax, 0x00ffffff
    mov rcx, [rip + my_seq]
    and ecx, 0xff
    shl ecx, 24
    or eax, ecx
    mov [rsp + 32], eax
    mov [rsp + 36], dil               # command opcode byte
    inc qword ptr [rip + my_seq]
    lea rax, [rsp + 32]
    mov [rsp], rax
    mov qword ptr [rsp + 8], 5
    mov [rsp + 16], rbx
    mov [rsp + 24], r12
    lea r13, [r12 + 5]
1:  mov eax, 20                       # SYS_writev
    mov rdi, [rip + my_fd]
    mov rsi, rsp
    mov edx, 2
    syscall
    cmp rax, -4                       # EINTR
    je 1b
    cmp rax, r13
    jne 2f
    xor eax, eax
    jmp 9f
2:  test rax, rax
    js 8f
    cmp rax, 5
    jae 3f
    mov rdi, [rip + my_fd]
    lea rsi, [rsp + 32 + rax]
    mov edx, 5
    sub rdx, rax
    call av_net_write_all
    test rax, rax
    js 8f
    mov rdi, [rip + my_fd]
    mov rsi, rbx
    mov rdx, r12
    call av_net_write_all
    jmp 9f
3:  sub rax, 5
    mov rdi, [rip + my_fd]
    lea rsi, [rbx + rax]
    mov rdx, r12
    sub rdx, rax
    call av_net_write_all
    jmp 9f
8:  mov rax, -1
9:  add rsp, 48
    pop r13
    pop r12
    pop rbx
    ret

# FNV-1a 64-bit SQL hash: rdi = sql_p, rsi = sql_l -> rax = hash (never 0)
my_sql_hash:
    movabs rax, 0xcbf29ce484222325
    movabs r8, 0x100000001b3
    xor ecx, ecx
1:  cmp rcx, rsi
    jae 2f
    movzx edx, byte ptr [rdi + rcx]
    xor rax, rdx
    imul rax, r8
    inc rcx
    jmp 1b
2:  test rax, rax
    jnz 3f
    mov eax, 1
3:  ret

# Prepare (or fetch cached) MySQL binary statement via COM_STMT_PREPARE (0x16).
# rdi = sql_p, rsi = sql_l -> rax = stmt_id (>0) or -1 on error.
.globl av_mysql_stmt_prepare_cached
av_mysql_stmt_prepare_cached:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                      # sql_p
    mov r12, rsi                      # sql_l
    call my_sql_hash
    mov r13, rax                      # hash
    and eax, MY_STMT_MASK
    imul r14, rax, MY_STMT_ENT
    lea rcx, [rip + my_stmt_tab]
    add r14, rcx                      # slot ptr
    cmp [r14], r13
    jne .Lmsp_miss
    cmp [r14 + 8], r12
    jne .Lmsp_miss
    mov eax, [r14 + 16]
    test eax, eax
    jz .Lmsp_miss
    inc qword ptr [rip + my_stmt_hits]
    jmp .Lmsp_ret
.Lmsp_miss:
    call my_ensure_conn
    test rax, rax
    js .Lmsp_err
    mov qword ptr [rip + my_seq], 0
    mov dil, 0x16                     # COM_STMT_PREPARE
    mov rsi, rbx
    mov rdx, r12
    call my_write_cmd_pkt
    test rax, rax
    js .Lmsp_err
    call my_read_pkt
    test rax, rax
    js .Lmsp_err
    cmp byte ptr [rdx], 0             # COM_STMT_PREPARE_OK starts with 0x00
    jne .Lmsp_err
    cmp rax, 12
    jb .Lmsp_err
    mov r15d, [rdx + 1]               # stmt_id (u32 LE)
    movzx ebx, word ptr [rdx + 5]     # num_columns (u16 LE)
    movzx eax, word ptr [rdx + 7]     # num_params (u16 LE)
    mov [r14], r13                    # cache hash
    mov [r14 + 8], r12                # cache sql_len
    mov [r14 + 16], r15d              # cache stmt_id
    mov [r14 + 20], ax                # cache nparams
    mov [r14 + 22], bx                # cache ncols
    mov r12, rax                      # r12 = num_params to drain
    # Drain param definition packets + EOF (if num_params > 0)
    test r12, r12
    jz .Lmsp_drain_cols
1:  call my_read_pkt
    test rax, rax
    js .Lmsp_err
    dec r12
    jnz 1b
    call my_read_pkt                  # EOF after params
    test rax, rax
    js .Lmsp_err
.Lmsp_drain_cols:
    test rbx, rbx
    jz .Lmsp_ok
2:  call my_read_pkt
    test rax, rax
    js .Lmsp_err
    dec rbx
    jnz 2b
    call my_read_pkt                  # EOF after columns
    test rax, rax
    js .Lmsp_err
.Lmsp_ok:
    mov eax, r15d
    jmp .Lmsp_ret
.Lmsp_err:
    mov rax, -1
.Lmsp_ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_mysql_exec(rdi = SQL C string) -> rax = 0 ok / 1 err
.globl av_mysql_exec
av_mysql_exec:
    push rbx
    mov rbx, rdi
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    xor edx, edx
    call my_exec_raw
    pop rbx
    ret

# av_mysql_prepare(rdi = SQL, rsi = binds, rdx = count) -> rax = AVRes* (panics on error)
.globl av_mysql_prepare
av_mysql_prepare:
    push rbx
    mov rbx, rdi
    call my_format_sql
    mov rdi, rax
    mov rsi, rdx
    mov edx, 1
    call my_exec_raw
    test rax, rax
    jz 8f
    pop rbx
    ret
8:  call av_sb_reset
    cstr rdi, "MySQL query failed: "
    call av_sb_cstr
    mov rdi, [rip + av_db_last_error]
    call av_sb_cstr
    cstr rdi, " -- "
    call av_sb_cstr
    mov rdi, rbx
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    jmp av_panic

# av_mysql_run(rdi = SQL, rsi = binds, rdx = count) -> rax = 0 ok / 1 err, rdx = affected rows
.globl av_mysql_run
av_mysql_run:
    sub rsp, 8
    call my_format_sql
    mov rdi, rax
    mov rsi, rdx
    xor edx, edx
    call my_exec_raw
    mov rdx, [rip + my_affected]
    test eax, eax
    jz 1f
    xor edx, edx
1:  add rsp, 8
    ret

.globl av_mysql_last_id
av_mysql_last_id:
    mov rax, [rip + my_last_id]
    ret

# Drop all tables in the current MySQL database (for migrate:fresh)
.globl av_mysql_drop_all
av_mysql_drop_all:
    push rbx
    push r12
    push r13
    cstr rdi, "SET FOREIGN_KEY_CHECKS = 0"
    call av_mysql_exec
    cstr rdi, "SHOW TABLES"
    xor esi, esi
    xor edx, edx
    call av_mysql_prepare
    mov rbx, rax
    mov r12, [rbx + RES_NROWS]
    xor r13d, r13d
1:  cmp r13, r12
    jae 2f
    mov rax, [rbx + RES_CELLS]
    mov rcx, r13
    shl rcx, 4
    mov rdi, [rax + rcx]
    mov rsi, [rax + rcx + 8]
    test rdi, rdi
    jz 11f
    push rdi
    push rsi
    call av_sb_reset
    cstr rdi, "DROP TABLE IF EXISTS `"
    call av_sb_cstr
    pop rsi
    pop rdi
    call av_sb_mem
    mov dil, '`'
    call av_sb_char
    call av_sb_finish
    mov rdi, rax
    call av_mysql_exec
11: inc r13
    jmp 1b
2:  cstr rdi, "SET FOREIGN_KEY_CHECKS = 1"
    call av_mysql_exec
    pop r13
    pop r12
    pop rbx
    ret
