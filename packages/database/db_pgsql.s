# ============================================================================
#  db_pgsql.s - Pure x86-64 assembly PostgreSQL wire protocol v3 driver
#
#  Supports:
#    - DATABASE_URL=postgres://user:pass@host:port/db  or  DB_HOST/PORT/DATABASE/USERNAME/PASSWORD
#    - Authentication: Trust, Cleartext, MD5, SCRAM-SHA-256
#    - Simple Query ('Q') for multi-statement exec, Extended Query ('P'/'B'/'D'/'E'/'S')
#      with automatic '?' / '?N' -> '$1' / '$N' parameter translation
#    - Persistent per-worker TCP connection with transparent reconnect
# ============================================================================
.include "asmvel.inc"

.equ DB_DRV_PGSQL, 2
.equ RES_DRIVER,   0
.equ RES_NCOLS,    8
.equ RES_NROWS,    16
.equ RES_CUR,      24
.equ RES_NAMES,    32
.equ RES_TYPES,    40
.equ RES_CELLS,    48
.equ RES_CAP,      56
.equ RES_SIZE,     64

.equ PG_RX_CAP,    65536
.equ PG_MSG_CAP,   262144
.equ PG_STMT_CAP,  64
.equ PG_STMT_MASK, 63
.equ PG_STMT_ENT,  16                 # hash(8), sql_len(8)

.bss
.balign 16
pg_rx_buf:   .skip PG_RX_CAP
pg_msg_buf:  .skip PG_MSG_CAP
pg_stmt_tab: .skip PG_STMT_CAP * PG_STMT_ENT
pg_host_buf: .skip 256
pg_port_buf: .skip 32
pg_user_buf: .skip 128
pg_pass_buf: .skip 256
pg_db_buf:   .skip 128

.data
.balign 8
pg_fd:       .quad -1
pg_rx_pos:   .quad 0
pg_rx_len:   .quad 0
pg_affected:     .quad 0
pg_cfg_ok:       .quad 0
pg_override_url: .quad 0              # dynamic runtime postgres:// URL override (no .env required)
pg_stmt_hits:    .quad 0              # per-worker named prepared statement cache hits

.section .rodata
pg_def_host: .asciz "127.0.0.1"
pg_def_port: .asciz "5432"
pg_def_user: .asciz "postgres"

.text

pg_strcpy_n:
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

pg_load_cfg:
    cmp qword ptr [rip + pg_cfg_ok], 0
    jne 9f
    push rbx
    push r12
    sub rsp, 56
    lea rdi, [rip + pg_host_buf]
    lea rsi, [rip + pg_def_host]
    mov edx, 256
    call pg_strcpy_n
    lea rdi, [rip + pg_port_buf]
    lea rsi, [rip + pg_def_port]
    mov edx, 32
    call pg_strcpy_n
    lea rdi, [rip + pg_user_buf]
    lea rsi, [rip + pg_def_user]
    mov edx, 128
    call pg_strcpy_n
    mov byte ptr [rip + pg_pass_buf], 0
    lea rdi, [rip + pg_db_buf]
    lea rsi, [rip + pg_def_user]
    mov edx, 128
    call pg_strcpy_n
    cstr rdi, "DB_HOST"
    call av_env
    test rdx, rdx
    jz 11f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + pg_host_buf]
    mov rsi, rax
    mov edx, 256
    call pg_strcpy_n
11: cstr rdi, "DB_PORT"
    call av_env
    test rdx, rdx
    jz 12f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + pg_port_buf]
    mov rsi, rax
    mov edx, 32
    call pg_strcpy_n
12: cstr rdi, "DB_USERNAME"
    call av_env
    test rdx, rdx
    jz 13f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + pg_user_buf]
    mov rsi, rax
    mov edx, 128
    call pg_strcpy_n
13: cstr rdi, "DB_PASSWORD"
    call av_env
    test rax, rax
    jz 14f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + pg_pass_buf]
    mov rsi, rax
    mov edx, 256
    call pg_strcpy_n
14: cstr rdi, "DB_DATABASE"
    call av_env
    test rdx, rdx
    jz 2f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + pg_db_buf]
    mov rsi, rax
    mov edx, 128
    call pg_strcpy_n
2:  mov rax, [rip + pg_override_url]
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
201: mov rax, [rsp + 8]
    cmp byte ptr [rax], 0
    je 21f
    lea rdi, [rip + pg_user_buf]
    mov rsi, rax
    mov edx, 128
    call pg_strcpy_n
21: mov rax, [rsp + 16]
    cmp byte ptr [rax], 0
    je 22f
    lea rdi, [rip + pg_pass_buf]
    mov rsi, rax
    mov edx, 256
    call pg_strcpy_n
22: mov rax, [rsp + 24]
    cmp byte ptr [rax], 0
    je 23f
    lea rdi, [rip + pg_host_buf]
    mov rsi, rax
    mov edx, 256
    call pg_strcpy_n
23: mov rax, [rsp + 32]
    cmp byte ptr [rax], 0
    je 24f
    lea rdi, [rip + pg_port_buf]
    mov rsi, rax
    mov edx, 32
    call pg_strcpy_n
24: mov rax, [rsp + 40]
    cmp byte ptr [rax], 0
    je 25f
    lea rdi, [rip + pg_db_buf]
    mov rsi, rax
    mov edx, 128
    call pg_strcpy_n
25: mov qword ptr [rip + pg_cfg_ok], 1
    add rsp, 56
    pop r12
    pop rbx
9:  ret

# Set dynamic runtime PostgreSQL URL (rdi = postgres://... C-string or 0 for .env default)
.globl av_pgsql_use_url
av_pgsql_use_url:
    mov [rip + pg_override_url], rdi
    mov qword ptr [rip + pg_cfg_ok], 0
    jmp pg_close

.globl av_pgsql_stmt_cache_reset
av_pgsql_stmt_cache_reset:
    lea rdi, [rip + pg_stmt_tab]
    xor eax, eax
    mov ecx, (PG_STMT_CAP * PG_STMT_ENT) / 8
    rep stosq
    ret

.globl av_pgsql_stmt_cache_hits
av_pgsql_stmt_cache_hits:
    mov rax, [rip + pg_stmt_hits]
    ret

.globl av_pgsql_forget
av_pgsql_forget:
    mov qword ptr [rip + pg_fd], -1
    mov qword ptr [rip + pg_rx_pos], 0
    mov qword ptr [rip + pg_rx_len], 0
    jmp av_pgsql_stmt_cache_reset

pg_close:
    mov rdi, [rip + pg_fd]
    test rdi, rdi
    js 1f
    mov eax, SYS_close
    syscall
1:  mov qword ptr [rip + pg_fd], -1
    mov qword ptr [rip + pg_rx_pos], 0
    mov qword ptr [rip + pg_rx_len], 0
    jmp av_pgsql_stmt_cache_reset

pg_read_exact:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
1:  test r12, r12
    jz .Lpre_ok
    mov rax, [rip + pg_rx_len]
    sub rax, [rip + pg_rx_pos]
    jnz 2f
    mov qword ptr [rip + pg_rx_pos], 0
    mov qword ptr [rip + pg_rx_len], 0
11: mov eax, SYS_read
    mov rdi, [rip + pg_fd]
    lea rsi, [rip + pg_rx_buf]
    mov edx, PG_RX_CAP
    syscall
    cmp rax, -4
    je 11b
    test rax, rax
    jle .Lpre_err
    mov [rip + pg_rx_len], rax
2:  mov rcx, rax
    cmp r12, rcx
    cmovb rcx, r12
    mov rdi, rbx
    lea rsi, [rip + pg_rx_buf]
    add rsi, [rip + pg_rx_pos]
    mov r13, rcx
    rep movsb
    add [rip + pg_rx_pos], r13
    add rbx, r13
    sub r12, r13
    jmp 1b
.Lpre_ok:
    xor eax, eax
    jmp 9f
.Lpre_err:
    mov rax, -1
9:  pop r13
    pop r12
    pop rbx
    ret

# Read one PG backend message -> eax = type byte (or -1 err), rdx = body ptr, rcx = body len
pg_read_msg:
    push rbx
    push r12
    push r13
    sub rsp, 16
    mov rdi, rsp
    mov esi, 5
    call pg_read_exact
    test rax, rax
    js .Lprm_err
    movzx r13d, byte ptr [rsp]        # type
    mov eax, [rsp + 1]
    bswap eax
    sub eax, 4
    js .Lprm_err
    mov r12d, eax                     # body len
    cmp r12, PG_MSG_CAP
    jbe 1f
    mov rdi, r12
    inc rdi
    call av_alloc
    mov rbx, rax
    jmp 2f
1:  lea rbx, [rip + pg_msg_buf]
2:  mov rdi, rbx
    mov rsi, r12
    call pg_read_exact
    test rax, rax
    js .Lprm_err
    mov byte ptr [rbx + r12], 0
    mov eax, r13d
    mov rdx, rbx
    mov rcx, r12
    jmp 9f
.Lprm_err:
    mov rax, -1
    xor edx, edx
    xor ecx, ecx
9:  add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret

# Send a typed PG frontend message: dil = type byte, rsi = body, rdx = body len
pg_send_msg:
    push rbx
    push r12
    push r13
    movzx ebx, dil
    mov r12, rsi
    mov r13, rdx
    lea rdi, [r13 + 5]
    call av_alloc
    mov byte ptr [rax], bl
    lea ecx, [r13d + 4]
    bswap ecx
    mov [rax + 1], ecx
    mov rdi, rax
    push rax
    lea rdi, [rax + 5]
    mov rsi, r12
    mov rcx, r13
    rep movsb
    pop rsi
    mov rdi, [rip + pg_fd]
    lea rdx, [r13 + 5]
    call av_net_write_all
    pop r13
    pop r12
    pop rbx
    ret

# Extract 'M' field from PG ErrorResponse (rdi = body, rsi = len) into av_db_last_error
pg_save_err:
    push rbx
    push r12
    mov rbx, rdi
    lea r12, [rdi + rsi]
1:  cmp rbx, r12
    jae 8f
    movzx eax, byte ptr [rbx]
    test eax, eax
    jz 8f
    inc rbx
    cmp al, 'M'
    je 2f
11: cmp rbx, r12
    jae 8f
    cmp byte ptr [rbx], 0
    lea rbx, [rbx + 1]
    jne 11b
    jmp 1b
2:  mov rdi, rbx
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call av_dup
    mov [rip + av_db_last_error], rax
    jmp 9f
8:  cstr rax, "PostgreSQL error"
    mov [rip + av_db_last_error], rax
9:  pop r12
    pop rbx
    ret

# Connect and authenticate to PostgreSQL (Trust / Cleartext / MD5 / SCRAM-SHA-256)
pg_connect:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 328
    # [0..31] salted_pw, [32..63] client_key, [64..95] stored_key, [96..127] client_sig
    # [128] c_nonce_p, [136] c_nonce_l, [144] c_first_bare_p, [152] c_first_bare_l
    call pg_load_cfg
    call pg_close
    lea rdi, [rip + pg_host_buf]
    lea rsi, [rip + pg_port_buf]
    mov edx, 10
    call av_tcp_connect
    test rax, rax
    js .Lpgc_conn_err
    mov [rip + pg_fd], rax
    # Build StartupMessage: [len:4][196608:4]["user\0" user "\0database\0" db "\0client_encoding\0UTF8\0\0"]
    mov edi, 1024
    call av_alloc
    mov rbx, rax
    mov dword ptr [rbx + 4], 0x00000300   # 196608 = 0x00030000 big-endian
    lea r12, [rbx + 8]
    # helper inline: write key\0 val\0
    mov dword ptr [r12], 0x72657375       # "user"
    mov byte ptr [r12 + 4], 0
    add r12, 5
    lea rsi, [rip + pg_user_buf]
1:  mov al, [rsi]
    mov [r12], al
    inc rsi
    inc r12
    test al, al
    jnz 1b
    cstr rsi, "database"
2:  mov al, [rsi]
    mov [r12], al
    inc rsi
    inc r12
    test al, al
    jnz 2b
    lea rsi, [rip + pg_db_buf]
3:  mov al, [rsi]
    mov [r12], al
    inc rsi
    inc r12
    test al, al
    jnz 3b
    cstr rsi, "client_encoding"
4:  mov al, [rsi]
    mov [r12], al
    inc rsi
    inc r12
    test al, al
    jnz 4b
    cstr rsi, "UTF8"
5:  mov al, [rsi]
    mov [r12], al
    inc rsi
    inc r12
    test al, al
    jnz 5b
    mov byte ptr [r12], 0
    inc r12
    mov rax, r12
    sub rax, rbx
    mov r13, rax
    bswap eax
    mov [rbx], eax
    mov rdi, [rip + pg_fd]
    mov rsi, rbx
    mov rdx, r13
    call av_net_write_all
    test rax, rax
    js .Lpgc_fail

.Lpgc_loop:
    call pg_read_msg
    test rax, rax
    js .Lpgc_fail
    cmp al, 'Z'                       # ReadyForQuery -> connected!
    je .Lpgc_ok
    cmp al, 'E'                       # ErrorResponse
    je .Lpgc_err_msg
    cmp al, 'R'                       # Authentication
    jne .Lpgc_loop                    # ignore S, K, N
    mov rbx, rdx
    mov r12, rcx
    mov eax, [rbx]
    bswap eax
    test eax, eax                     # 0 = AuthOk
    jz .Lpgc_loop
    cmp eax, 3                        # 3 = CleartextPassword
    je .Lpgc_clear
    cmp eax, 5                        # 5 = MD5Password
    je .Lpgc_md5
    cmp eax, 10                       # 10 = SASL (SCRAM-SHA-256)
    je .Lpgc_sasl
    cmp eax, 11                       # 11 = SASLContinue
    je .Lpgc_sasl_cont
    cmp eax, 12                       # 12 = SASLFinal
    je .Lpgc_loop
    jmp .Lpgc_fail

.Lpgc_clear:
    lea rdi, [rip + pg_pass_buf]
    call av_strlen
    lea rdx, [rax + 1]
    mov dil, 'p'
    lea rsi, [rip + pg_pass_buf]
    call pg_send_msg
    test rax, rax
    js .Lpgc_fail
    jmp .Lpgc_loop

.Lpgc_md5:
    # salt is 4 bytes at [rbx + 4]
    mov r13d, [rbx + 4]
    call av_sb_reset
    lea rdi, [rip + pg_pass_buf]
    call av_sb_cstr
    lea rdi, [rip + pg_user_buf]
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rsp]                    # md5(pass + user) [16 bytes]
    call av_md5
    lea rdi, [rsp]
    mov esi, 16
    lea rdx, [rsp + 32]               # 32 hex chars
    call av_hex
    mov [rsp + 64], r13d              # append 4-byte salt -> 36 bytes at [rsp+32]
    lea rdi, [rsp + 32]
    mov esi, 36
    lea rdx, [rsp]                    # md5(hex1 + salt)
    call av_md5
    # "md5" + 32 hex + '\0' = 36 bytes
    mov byte ptr [rsp + 32], 'm'
    mov byte ptr [rsp + 33], 'd'
    mov byte ptr [rsp + 34], '5'
    lea rdi, [rsp]
    mov esi, 16
    lea rdx, [rsp + 35]
    call av_hex
    mov byte ptr [rsp + 67], 0
    mov dil, 'p'
    lea rsi, [rsp + 32]
    mov edx, 36
    call pg_send_msg
    test rax, rax
    js .Lpgc_fail
    jmp .Lpgc_loop

.Lpgc_sasl:
    # Generate 18 random bytes -> 24-char base64 client nonce
    lea rdi, [rsp + 200]
    mov esi, 18
    call av_random
    lea rdi, [rsp + 200]
    mov esi, 18
    xor edx, edx
    call av_b64_encode
    mov [rsp + 128], rax              # c_nonce_p
    mov [rsp + 136], rdx              # c_nonce_l
    # client-first-bare = "n=,r=" + c_nonce
    call av_sb_reset
    cstr rdi, "n=,r="
    call av_sb_cstr
    mov rdi, [rsp + 128]
    mov rsi, [rsp + 136]
    call av_sb_mem
    call av_sb_finish
    mov [rsp + 144], rax              # c_first_bare_p
    mov [rsp + 152], rdx              # c_first_bare_l
    # SASLInitialResponse: "SCRAM-SHA-256\0" (14) + len:4 (3 + c_first_bare_l) + "n,," + c_first_bare
    mov r13, rdx
    add r13, 3                        # client-first-message len
    lea rdi, [r13 + 18]
    call av_alloc
    mov r14, rax
    mov rdi, r14
    cstr rsi, "SCRAM-SHA-256"
    mov ecx, 14
    rep movsb
    mov eax, r13d
    bswap eax
    mov [r14 + 14], eax
    mov byte ptr [r14 + 18], 'n'
    mov byte ptr [r14 + 19], ','
    mov byte ptr [r14 + 20], ','
    lea rdi, [r14 + 21]
    mov rsi, [rsp + 144]
    mov rcx, [rsp + 152]
    rep movsb
    mov dil, 'p'
    mov rsi, r14
    lea rdx, [r13 + 18]
    call pg_send_msg
    test rax, rax
    js .Lpgc_fail
    jmp .Lpgc_loop

.Lpgc_sasl_cont:
    # server-first-message is at [rbx + 4 .. rbx + r12 - 1]
    lea r13, [rbx + 4]
    lea r14, [r12 - 4]
    # duplicate server-first-message to arena so it stays safe
    mov rdi, r13
    mov rsi, r14
    call av_dup
    mov r13, rax                      # server_first_p
    mov r14, rdx                      # server_first_l
    # parse r=..., s=..., i=...
    mov [rsp + 160], r13              # save server_first_p
    mov [rsp + 168], r14              # save server_first_l
    # find ",s=" and ",i="
    mov rdi, r13
    mov rsi, r14
    strlit rdx, rcx, ",s="
    call av_find
    test rax, rax
    js .Lpgc_fail
    mov r15, rax                      # r_field len (starts with "r=")
    lea rbx, [r13 + r15 + 3]          # b64 salt start
    mov rdi, rbx
    mov rsi, r14
    sub rsi, r15
    sub rsi, 3
    strlit rdx, rcx, ",i="
    call av_find
    test rax, rax
    js .Lpgc_fail
    mov rbp, rax                      # b64 salt len
    # parse iterations after ",i="
    lea rdi, [rbx + rbp + 3]
    mov rsi, r13
    add rsi, r14
    sub rsi, rdi
    call av_atoi
    test rax, rax
    jle .Lpgc_fail
    mov [rsp + 176], rax              # iterations
    # decode salt
    mov rdi, rbx
    mov rsi, rbp
    call av_b64_decode
    test rax, rax
    jz .Lpgc_fail
    mov [rsp + 184], rax              # salt_p
    mov [rsp + 192], rdx              # salt_l
    # SaltedPassword = PBKDF2-HMAC-SHA256(pw, salt, iter) -> [rsp]
    lea rdi, [rip + pg_pass_buf]
    call av_strlen
    lea rdi, [rip + pg_pass_buf]
    mov rsi, rax
    mov rdx, [rsp + 184]
    mov rcx, [rsp + 192]
    mov r8, [rsp + 176]
    mov r9, rsp
    call av_pbkdf2
    # ClientKey = HMAC(SaltedPassword, "Client Key") -> [rsp + 32]
    mov rdi, rsp
    mov esi, 32
    strlit rdx, rcx, "Client Key"
    lea r8, [rsp + 32]
    call av_hmac_sha256
    # StoredKey = SHA256(ClientKey) -> [rsp + 64]
    lea rdi, [rsp + 32]
    mov esi, 32
    lea rdx, [rsp + 64]
    call av_sha256
    # client-final-without-proof = "c=biws," + r=<full_nonce> (first r15 bytes of server_first)
    call av_sb_reset
    cstr rdi, "c=biws,"
    call av_sb_cstr
    mov rdi, [rsp + 160]
    mov rsi, r15
    call av_sb_mem
    call av_sb_finish
    mov [rsp + 200], rax              # c_final_wp_p
    mov [rsp + 208], rdx              # c_final_wp_l
    # AuthMessage = c_first_bare + "," + server_first + "," + c_final_wp
    call av_sb_reset
    mov rdi, [rsp + 144]
    mov rsi, [rsp + 152]
    call av_sb_mem
    mov dil, ','
    call av_sb_char
    mov rdi, [rsp + 160]
    mov rsi, [rsp + 168]
    call av_sb_mem
    mov dil, ','
    call av_sb_char
    mov rdi, [rsp + 200]
    mov rsi, [rsp + 208]
    call av_sb_mem
    call av_sb_finish
    # ClientSignature = HMAC(StoredKey, AuthMessage) -> [rsp + 96]
    lea rdi, [rsp + 64]
    mov esi, 32
    mov rcx, rdx
    mov rdx, rax
    lea r8, [rsp + 96]
    call av_hmac_sha256
    # ClientProof = ClientKey XOR ClientSignature -> [rsp + 32]
    xor ecx, ecx
6:  mov al, [rsp + 32 + rcx]
    xor al, [rsp + 96 + rcx]
    mov [rsp + 32 + rcx], al
    inc ecx
    cmp ecx, 32
    jb 6b
    lea rdi, [rsp + 32]
    mov esi, 32
    xor edx, edx
    call av_b64_encode
    mov rbx, rax
    mov r12, rdx
    # client-final-message = c_final_wp + ",p=" + b64(ClientProof)
    call av_sb_reset
    mov rdi, [rsp + 200]
    mov rsi, [rsp + 208]
    call av_sb_mem
    cstr rdi, ",p="
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_sb_finish
    mov dil, 'p'
    mov rsi, rax
    # rdx already len
    call pg_send_msg
    test rax, rax
    js .Lpgc_fail
    jmp .Lpgc_loop

.Lpgc_err_msg:
    mov rdi, rdx
    mov rsi, rcx
    call pg_save_err
    call pg_close
    mov rax, -1
    jmp 9f
.Lpgc_conn_err:
    cstr rax, "cannot connect to PostgreSQL server"
    mov [rip + av_db_last_error], rax
    mov rax, -1
    jmp 9f
.Lpgc_fail:
    cstr rax, "PostgreSQL authentication/protocol failed"
    mov [rip + av_db_last_error], rax
    call pg_close
    mov rax, -1
    jmp 9f
.Lpgc_ok:
    xor eax, eax
9:  add rsp, 328
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

pg_ensure_conn:
    cmp qword ptr [rip + pg_fd], 0
    jge 1f
    jmp pg_connect
1:  xor eax, eax
    ret

# Rewrite '?' and '?N' placeholders in SQL rdi -> '$1', '$N' in arena -> (rax, rdx)
pg_rewrite_sql:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 24                       # [0] out_buf, [8] auto_idx, [16] quote
    mov rbx, rdi
    call av_strlen
    lea rdi, [rax * 2 + 64]
    call av_alloc
    mov [rsp], rax
    mov r12, rax
    mov qword ptr [rsp + 8], 1        # 1-based auto_idx
    mov qword ptr [rsp + 16], 0
1:  movzx eax, byte ptr [rbx]
    test al, al
    jz 9f
    mov rcx, [rsp + 16]
    test rcx, rcx
    jz 2f
    mov [r12], al
    inc r12
    inc rbx
    cmp eax, ecx
    jne 1b
    mov qword ptr [rsp + 16], 0
    jmp 1b
2:  cmp al, 39
    je 21f
    cmp al, '"'
    je 21f
    cmp al, '?'
    je 3f
    mov [r12], al
    inc r12
    inc rbx
    jmp 1b
21: mov [rsp + 16], rax
    mov [r12], al
    inc r12
    inc rbx
    jmp 1b
3:  inc rbx
    mov byte ptr [r12], '$'
    inc r12
    movzx eax, byte ptr [rbx]
    sub eax, '1'
    cmp eax, 8
    ja 32f
    # copy digits directly (?1 -> $1)
31: movzx eax, byte ptr [rbx]
    sub eax, '0'
    cmp eax, 9
    ja 1b
    mov al, [rbx]
    mov [r12], al
    inc r12
    inc rbx
    jmp 31b
32: mov rdi, [rsp + 8]
    inc qword ptr [rsp + 8]
    mov rsi, r12
    call av_itoa
    add r12, rax
    jmp 1b
9:  mov byte ptr [r12], 0
    mov rax, [rsp]
    mov rdx, r12
    sub rdx, rax
    add rsp, 24
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Map PG OID (edi) -> AV type (1=INT, 2=FLOAT, 3=TEXT)
pg_map_oid:
    cmp edi, 20                       # int8
    je 1f
    cmp edi, 21                       # int2
    je 1f
    cmp edi, 23                       # int4
    je 1f
    cmp edi, 700                      # float4
    je 2f
    cmp edi, 701                      # float8
    je 2f
    cmp edi, 1700                     # numeric
    je 2f
    mov eax, 3
    ret
1:  mov eax, 1
    ret
2:  mov eax, 2
    ret

# Parse affected row count from CommandComplete tag C string rdi (last integer token)
pg_parse_tag:
    push rbx
    mov rbx, rdi
    call av_strlen
    mov rcx, rax
    test rcx, rcx
    jz 8f
1:  test rcx, rcx
    jz 2f
    dec rcx
    cmp byte ptr [rbx + rcx], ' '
    je 2f
    jmp 1b
2:  cmp byte ptr [rbx + rcx], ' '
    jne 8f
    lea rdi, [rbx + rcx + 1]
    mov rsi, rax
    sub rsi, rcx
    dec rsi
    call av_atoi
    test edx, edx
    jz 8f
    mov [rip + pg_affected], rax
    pop rbx
    ret
8:  mov qword ptr [rip + pg_affected], 0
    pop rbx
    ret

# Drain messages until ReadyForQuery ('Z'), optionally collecting AVRes when rdi = 1
# Returns: if want_res==1 -> rax = AVRes* (or 0 on error); else rax = 0 ok / 1 err
pg_read_result:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 24                       # [0] want_res, [8] had_err, [16] res
    mov [rsp], rdi
    mov qword ptr [rsp + 8], 0
    mov qword ptr [rsp + 16], 0
    mov qword ptr [rip + pg_affected], 0
.Lprr_loop:
    call pg_read_msg
    test rax, rax
    js .Lprr_ioerr
    cmp al, 'Z'                       # ReadyForQuery
    je .Lprr_done
    cmp al, 'E'                       # ErrorResponse
    je .Lprr_err
    cmp al, 'C'                       # CommandComplete
    je .Lprr_cmd
    cmp al, 'T'                       # RowDescription
    je .Lprr_desc
    cmp al, 'D'                       # DataRow
    je .Lprr_row
    jmp .Lprr_loop                    # ignore 1, 2, n, I, N, S, t
.Lprr_err:
    mov rdi, rdx
    mov rsi, rcx
    call pg_save_err
    mov qword ptr [rsp + 8], 1
    jmp .Lprr_loop
.Lprr_cmd:
    mov rdi, rdx
    call pg_parse_tag
    jmp .Lprr_loop
.Lprr_desc:
    cmp qword ptr [rsp], 0
    je .Lprr_loop
    mov rbx, rdx
    movzx r13d, word ptr [rbx]
    rol r13w, 8                       # ncols (big-endian u16)
    add rbx, 2
    mov edi, RES_SIZE
    call av_alloc
    mov rbp, rax
    mov [rsp + 16], rbp
    mov qword ptr [rbp + RES_DRIVER], DB_DRV_PGSQL
    mov [rbp + RES_NCOLS], r13
    mov qword ptr [rbp + RES_NROWS], 0
    mov qword ptr [rbp + RES_CUR], -1
    lea rdi, [r13 * 8]
    call av_alloc
    mov [rbp + RES_NAMES], rax
    mov rdi, r13
    call av_alloc
    mov [rbp + RES_TYPES], rax
    mov qword ptr [rbp + RES_CAP], 64
    imul rdi, r13, 64 * 16
    call av_alloc
    mov [rbp + RES_CELLS], rax
    xor r14d, r14d
1:  cmp r14, r13
    jae .Lprr_loop
    mov rdi, rbx
    call av_strlen
    mov r15, rax
    mov rdi, rbx
    mov rsi, r15
    call av_dup
    mov rcx, [rbp + RES_NAMES]
    mov [rcx + r14*8], rax
    lea rbx, [rbx + r15 + 1]          # past name\0
    # table_oid(4) + attr_num(2) + type_oid(4) + type_size(2) + type_mod(4) + fmt(2) = 18
    mov edi, [rbx + 6]
    bswap edi
    call pg_map_oid
    mov rcx, [rbp + RES_TYPES]
    mov [rcx + r14], al
    add rbx, 18
    inc r14
    jmp 1b
.Lprr_row:
    mov rbp, [rsp + 16]
    test rbp, rbp
    jz .Lprr_loop
    mov rbx, rdx
    mov r13, [rbp + RES_NCOLS]
    add rbx, 2                        # skip ncols u16
    mov rax, [rbp + RES_NROWS]
    cmp rax, [rbp + RES_CAP]
    jb 21f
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
21: mov rax, [rbp + RES_NROWS]
    imul rax, r13
    shl rax, 4
    add rax, [rbp + RES_CELLS]
    mov r15, rax
    xor r14d, r14d
22: cmp r14, r13
    jae 25f
    mov eax, [rbx]
    bswap eax
    add rbx, 4
    cmp eax, -1
    jne 23f
    mov qword ptr [r15], 0
    mov qword ptr [r15 + 8], 0
    jmp 24f
23: movsxd r12, eax
    mov rdi, rbx
    mov rsi, r12
    call av_dup
    mov [r15], rax
    mov [r15 + 8], rdx
    add rbx, r12
24: add r15, 16
    inc r14
    jmp 22b
25: inc qword ptr [rbp + RES_NROWS]
    jmp .Lprr_loop
.Lprr_done:
    cmp qword ptr [rsp + 8], 0
    jne .Lprr_fail
    cmp qword ptr [rsp], 0
    je 81f
    mov rax, [rsp + 16]
    test rax, rax
    jnz 9f
    # empty AVRes
    mov edi, RES_SIZE
    call av_alloc
    mov qword ptr [rax + RES_DRIVER], DB_DRV_PGSQL
    mov qword ptr [rax + RES_NCOLS], 0
    mov qword ptr [rax + RES_NROWS], 0
    mov qword ptr [rax + RES_CUR], -1
    jmp 9f
81: xor eax, eax
    jmp 9f
.Lprr_ioerr:
    call pg_close
    mov rax, -2                       # sentinel for reconnect
    jmp 9f
.Lprr_fail:
    cmp qword ptr [rsp], 0
    je 82f
    xor eax, eax
    jmp 9f
82: mov eax, 1
9:  add rsp, 24
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# FNV-1a 64-bit SQL hash for PostgreSQL named statement cache: rdi = p, rsi = len -> rax != 0
pg_sql_hash:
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

# Extended query execution with 64-slot named prepared statement cache ("s00".."s63"):
# rdi = sql, rsi = binds, rdx = count, rcx = want_res
pg_ext_query:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 88                       # [0] sql, [8] binds, [16] count, [24] want_res, [32] retried, [40] sql_pg, [48] hash, [56] slot_ptr, [64] stmt_name(4B), [72] cache_hit
    mov [rsp], rdi
    mov [rsp + 8], rsi
    mov [rsp + 16], rdx
    mov [rsp + 24], rcx
    mov qword ptr [rsp + 32], 0
    call pg_rewrite_sql
    mov [rsp + 40], rax
    mov r14, rdx                      # sql_pg len
    mov rdi, rax
    mov rsi, rdx
    call pg_sql_hash
    mov [rsp + 48], rax               # hash
    and eax, PG_STMT_MASK
    # Build 3-byte NUL-terminated statement name "sXY\0" at [rsp + 64]
    mov byte ptr [rsp + 64], 's'
    xor edx, edx
    mov ecx, 10
    div ecx                           # eax = tens, edx = ones
    add al, '0'
    add dl, '0'
    mov [rsp + 65], al
    mov [rsp + 66], dl
    mov byte ptr [rsp + 67], 0
    mov rax, [rsp + 48]
    and eax, PG_STMT_MASK
    shl rax, 4                        # * 16 (PG_STMT_ENT)
    lea rcx, [rip + pg_stmt_tab]
    add rax, rcx
    mov [rsp + 56], rax               # slot_ptr
.Lpeq_try:
    call pg_ensure_conn
    test rax, rax
    js .Lpeq_err
    # Check 64-slot prepared statement cache
    mov rcx, [rsp + 56]
    mov qword ptr [rsp + 72], 0
    mov rax, [rsp + 48]
    cmp [rcx], rax
    jne 101f
    cmp [rcx + 8], r14
    jne 101f
    mov qword ptr [rsp + 72], 1       # CACHE HIT -> skip Parse completely!
    inc qword ptr [rip + pg_stmt_hits]
101:
    mov r13, [rsp + 16]               # nparams
    mov r12, [rsp + 8]                # binds
    lea r15, [r14 + 128]
    xor ecx, ecx
1:  cmp rcx, r13
    jae 2f
    mov rax, rcx
    shl rax, 4
    add r15, 4
    cmp qword ptr [r12 + rax], 0
    je 11f
    add r15, [r12 + rax + 8]
11: inc rcx
    jmp 1b
2:  mov rdi, r15
    call av_alloc
    mov rbx, rax                      # start of pipeline buf
    mov rbp, rax                      # cursor
    cmp qword ptr [rsp + 72], 0
    jne 25f                           # CACHE HIT -> jump straight to Bind!
    # If slot had a prior statement, Close ('C', 'S', "sXY\0") first so server releases it cleanly
    mov rcx, [rsp + 56]
    cmp qword ptr [rcx], 0
    je 21f
    mov byte ptr [rbp], 'C'
    mov dword ptr [rbp + 1], 0x09000000   # len = 9 BE (4 + 1('S') + 4("sXY\0"))
    mov byte ptr [rbp + 5], 'S'
    mov eax, [rsp + 64]
    mov [rbp + 6], eax
    add rbp, 10
21: # --- Parse ('P', "sXY\0", sql, 0)
    mov byte ptr [rbp], 'P'
    lea eax, [r14d + 11]              # len = 4 + 4("sXY\0") + sql_len + 1 + 2
    bswap eax
    mov [rbp + 1], eax
    mov eax, [rsp + 64]
    mov [rbp + 5], eax                # "sXY\0"
    lea rdi, [rbp + 9]
    mov rsi, [rsp + 40]
    mov rcx, r14
    rep movsb
    mov byte ptr [rdi], 0
    mov word ptr [rdi + 1], 0         # 0 param type OIDs
    lea rbp, [rdi + 3]
25: # --- Bind ('B', portal="", stmt="sXY\0")
    mov r15, rbp                      # save Bind start to patch length
    mov byte ptr [rbp], 'B'
    add rbp, 5
    mov byte ptr [rbp], 0             # portal ""
    mov eax, [rsp + 64]
    mov [rbp + 1], eax                # stmt "sXY\0"
    mov word ptr [rbp + 5], 0         # 0 param format codes (all text)
    mov eax, r13d
    xchg al, ah
    mov [rbp + 7], ax                 # nparams (BE u16)
    add rbp, 9
    xor ecx, ecx
3:  cmp rcx, r13
    jae 4f
    mov rax, rcx
    shl rax, 4
    mov rsi, [r12 + rax]
    mov rdx, [r12 + rax + 8]
    test rsi, rsi
    jnz 31f
    mov dword ptr [rbp], -1           # SQL NULL
    add rbp, 4
    jmp 32f
31: mov eax, edx
    bswap eax
    mov [rbp], eax
    add rbp, 4
    push rcx
    mov rdi, rbp
    mov rcx, rdx
    rep movsb
    mov rbp, rdi
    pop rcx
32: inc rcx
    jmp 3b
4:  mov word ptr [rbp], 0             # 0 result format codes (all text)
    add rbp, 2
    mov rax, rbp
    sub rax, r15
    dec eax                           # exclude 'B'
    bswap eax
    mov [r15 + 1], eax
    # --- Describe ('D' 'P' "")
    mov byte ptr [rbp], 'D'
    mov dword ptr [rbp + 1], 0x06000000   # len = 6 BE
    mov byte ptr [rbp + 5], 'P'
    mov byte ptr [rbp + 6], 0
    add rbp, 7
    # --- Execute ('E' "" 0)
    mov byte ptr [rbp], 'E'
    mov dword ptr [rbp + 1], 0x09000000   # len = 9 BE
    mov byte ptr [rbp + 5], 0
    mov dword ptr [rbp + 6], 0
    add rbp, 10
    # --- Sync ('S')
    mov byte ptr [rbp], 'S'
    mov dword ptr [rbp + 1], 0x04000000   # len = 4 BE
    add rbp, 5
    # send all 5 messages in ONE syscall!
    mov rdi, [rip + pg_fd]
    mov rsi, rbx
    mov rdx, rbp
    sub rdx, rbx
    call av_net_write_all
    test rax, rax
    js .Lpeq_reconn
    mov rdi, [rsp + 24]
    call pg_read_result
    cmp rax, -2
    je .Lpeq_reconn
    # Record named statement in cache on success!
    cmp qword ptr [rsp + 72], 0
    jne 9f
    cmp qword ptr [rsp + 24], 0
    je 85f
    test rax, rax                     # want_res=1: non-NULL AVRes* = ok
    jz 9f
    jmp 86f
85: test rax, rax                     # want_res=0: 0 = ok
    jnz 9f
86: mov rcx, [rsp + 56]
    mov rdx, [rsp + 48]
    mov [rcx], rdx
    mov [rcx + 8], r14
    jmp 9f
.Lpeq_reconn:
    call pg_close
    cmp qword ptr [rsp + 32], 0
    jne .Lpeq_err
    mov qword ptr [rsp + 32], 1
    jmp .Lpeq_try
.Lpeq_err:
    cmp qword ptr [rsp + 24], 0
    je 81f
    xor eax, eax
    jmp 9f
81: mov eax, 1
9:  add rsp, 88
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ============================================================= public API ==
# av_pgsql_exec(rdi = SQL C string, may be multi-statement) -> rax = 0 ok / 1 err
.globl av_pgsql_exec
av_pgsql_exec:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    xor r12d, r12d
1:  call pg_ensure_conn
    test rax, rax
    js 8f
    mov rdi, rbx
    call av_strlen
    lea rdx, [rax + 1]
    mov dil, 'Q'
    mov rsi, rbx
    call pg_send_msg
    test rax, rax
    js 2f
    xor edi, edi
    call pg_read_result
    cmp rax, -2
    jne 9f
2:  call pg_close
    test r12d, r12d
    jnz 8f
    mov r12d, 1
    jmp 1b
8:  mov eax, 1
9:  add rsp, 8
    pop r12
    pop rbx
    ret

.globl av_pgsql_prepare
av_pgsql_prepare:
    push rbx
    mov rbx, rdi
    mov ecx, 1
    call pg_ext_query
    test rax, rax
    jz 8f
    pop rbx
    ret
8:  call av_sb_reset
    cstr rdi, "PostgreSQL query failed: "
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

.globl av_pgsql_run
av_pgsql_run:
    sub rsp, 8
    xor ecx, ecx
    call pg_ext_query
    mov rdx, [rip + pg_affected]
    test eax, eax
    jz 1f
    xor edx, edx
1:  add rsp, 8
    ret

.globl av_pgsql_last_id
av_pgsql_last_id:
    sub rsp, 8
    cstr rdi, "SELECT LASTVAL()"
    xor esi, esi
    xor edx, edx
    mov ecx, 1
    call pg_ext_query
    test rax, rax
    jz 8f
    cmp qword ptr [rax + RES_NROWS], 0
    je 8f
    mov rcx, [rax + RES_CELLS]
    mov rdi, [rcx]
    mov rsi, [rcx + 8]
    test rdi, rdi
    jz 8f
    call av_atoi
    jmp 9f
8:  xor eax, eax
9:  add rsp, 8
    ret

.globl av_pgsql_drop_all
av_pgsql_drop_all:
    sub rsp, 8
    cstr rdi, "DROP SCHEMA public CASCADE; CREATE SCHEMA public;"
    call av_pgsql_exec
    add rsp, 8
    ret
