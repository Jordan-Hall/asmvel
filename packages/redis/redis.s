# ============================================================================
#  redis.s - Pure x86-64 assembly Redis RESP2 client
#
#  Config: REDIS_HOST (127.0.0.1), REDIS_PORT (6379), REDIS_PASSWORD, REDIS_DB (0),
#          REDIS_PREFIX ("asmvel:")
#  Used when CACHE_DRIVER=redis, SESSION_DRIVER=redis, or QUEUE_CONNECTION=redis.
# ============================================================================
.include "asmvel.inc"

.equ RD_RX_CAP, 65536

.bss
.balign 16
rd_rx_buf:   .skip RD_RX_CAP
rd_host_buf: .skip 256
rd_port_buf: .skip 32
rd_pass_buf: .skip 256
rd_db_buf:   .skip 32
rd_pfx_buf:  .skip 128

.data
.balign 8
rd_fd:       .quad -1
rd_rx_pos:   .quad 0
rd_rx_len:   .quad 0
rd_cfg_ok:   .quad 0

.section .rodata
rd_def_host: .asciz "127.0.0.1"
rd_def_port: .asciz "6379"
rd_def_pfx:  .asciz "asmvel:"

.text

rd_strcpy_n:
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

rd_load_cfg:
    cmp qword ptr [rip + rd_cfg_ok], 0
    jne 9f
    push rbx
    lea rdi, [rip + rd_host_buf]
    lea rsi, [rip + rd_def_host]
    mov edx, 256
    call rd_strcpy_n
    lea rdi, [rip + rd_port_buf]
    lea rsi, [rip + rd_def_port]
    mov edx, 32
    call rd_strcpy_n
    mov byte ptr [rip + rd_pass_buf], 0
    mov byte ptr [rip + rd_db_buf], 0
    lea rdi, [rip + rd_pfx_buf]
    lea rsi, [rip + rd_def_pfx]
    mov edx, 128
    call rd_strcpy_n
    cstr rdi, "REDIS_HOST"
    call av_env
    test rdx, rdx
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + rd_host_buf]
    mov rsi, rax
    mov edx, 256
    call rd_strcpy_n
1:  cstr rdi, "REDIS_PORT"
    call av_env
    test rdx, rdx
    jz 2f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + rd_port_buf]
    mov rsi, rax
    mov edx, 32
    call rd_strcpy_n
2:  cstr rdi, "REDIS_PASSWORD"
    call av_env
    test rdx, rdx
    jz 3f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + rd_pass_buf]
    mov rsi, rax
    mov edx, 256
    call rd_strcpy_n
3:  cstr rdi, "REDIS_DB"
    call av_env
    test rdx, rdx
    jz 4f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + rd_db_buf]
    mov rsi, rax
    mov edx, 32
    call rd_strcpy_n
4:  cstr rdi, "REDIS_PREFIX"
    call av_env
    test rax, rax
    jz 5f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    lea rdi, [rip + rd_pfx_buf]
    mov rsi, rax
    mov edx, 128
    call rd_strcpy_n
5:  mov qword ptr [rip + rd_cfg_ok], 1
    pop rbx
9:  ret

.globl av_redis_forget
av_redis_forget:
    mov qword ptr [rip + rd_fd], -1
    mov qword ptr [rip + rd_rx_pos], 0
    mov qword ptr [rip + rd_rx_len], 0
    ret

rd_close:
    mov rdi, [rip + rd_fd]
    test rdi, rdi
    js 1f
    mov eax, SYS_close
    syscall
1:  mov qword ptr [rip + rd_fd], -1
    mov qword ptr [rip + rd_rx_pos], 0
    mov qword ptr [rip + rd_rx_len], 0
    ret

rd_read_byte:
    mov rax, [rip + rd_rx_pos]
    cmp rax, [rip + rd_rx_len]
    jb 1f
    mov qword ptr [rip + rd_rx_pos], 0
    mov qword ptr [rip + rd_rx_len], 0
0:  mov eax, SYS_read
    mov rdi, [rip + rd_fd]
    lea rsi, [rip + rd_rx_buf]
    mov edx, RD_RX_CAP
    syscall
    cmp rax, -4
    je 0b
    test rax, rax
    jle 8f
    mov [rip + rd_rx_len], rax
    xor eax, eax
1:  lea rcx, [rip + rd_rx_buf]
    movzx edx, byte ptr [rcx + rax]
    inc rax
    mov [rip + rd_rx_pos], rax
    mov eax, edx
    ret
8:  mov rax, -1
    ret

rd_read_exact:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
1:  test r12, r12
    jz .Lrre_ok
    mov rax, [rip + rd_rx_len]
    sub rax, [rip + rd_rx_pos]
    jnz 2f
    mov qword ptr [rip + rd_rx_pos], 0
    mov qword ptr [rip + rd_rx_len], 0
11: mov eax, SYS_read
    mov rdi, [rip + rd_fd]
    lea rsi, [rip + rd_rx_buf]
    mov edx, RD_RX_CAP
    syscall
    cmp rax, -4
    je 11b
    test rax, rax
    jle .Lrre_err
    mov [rip + rd_rx_len], rax
2:  mov rcx, rax
    cmp r12, rcx
    cmovb rcx, r12
    mov rdi, rbx
    lea rsi, [rip + rd_rx_buf]
    add rsi, [rip + rd_rx_pos]
    mov r13, rcx
    rep movsb
    add [rip + rd_rx_pos], r13
    add rbx, r13
    sub r12, r13
    jmp 1b
.Lrre_ok:
    xor eax, eax
    jmp 9f
.Lrre_err:
    mov rax, -1
9:  pop r13
    pop r12
    pop rbx
    ret

# Read a CRLF-terminated line into arena -> (rax = ptr, rdx = len without CRLF), or (-1, 0)
rd_read_line:
    push rbx
    push r12
    sub rsp, 8
    call av_sb_reset
1:  call rd_read_byte
    test rax, rax
    js 8f
    cmp al, 10
    je 2f
    cmp al, 13
    je 1b
    mov dil, al
    call av_sb_char
    jmp 1b
2:  call av_sb_finish
    jmp 9f
8:  mov rax, -1
    xor edx, edx
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# Read one RESP2 reply -> rax = type ('+', '-', ':', '$', 'N' for nil, -1 err)
# For '+'/'-'/'$': rdx = ptr, rcx = len; for ':': rdx = int64; for 'N': rdx=0, rcx=0
rd_read_reply:
    push rbx
    push r12
    push r13
    sub rsp, 16
    call rd_read_byte
    test rax, rax
    js .Lrrr_err
    mov rbx, rax
    call rd_read_line
    cmp rax, -1
    je .Lrrr_err
    mov r12, rax
    mov r13, rdx
    cmp bl, '+'
    je .Lrrr_str
    cmp bl, '-'
    je .Lrrr_str
    cmp bl, ':'
    je .Lrrr_int
    cmp bl, '$'
    je .Lrrr_bulk
    jmp .Lrrr_err
.Lrrr_str:
    mov rax, rbx
    mov rdx, r12
    mov rcx, r13
    jmp 9f
.Lrrr_int:
    mov rdi, r12
    mov rsi, r13
    call av_atoi
    mov rdx, rax
    mov eax, ':'
    xor ecx, ecx
    jmp 9f
.Lrrr_bulk:
    mov rdi, r12
    mov rsi, r13
    call av_atoi
    test rax, rax
    js .Lrrr_nil
    mov r12, rax                      # bulk len
    lea rdi, [r12 + 1]
    call av_alloc
    mov r13, rax
    mov rdi, r13
    mov rsi, r12
    call rd_read_exact
    test rax, rax
    js .Lrrr_err
    mov byte ptr [r13 + r12], 0
    # consume trailing \r\n
    mov rdi, rsp
    mov esi, 2
    call rd_read_exact
    test rax, rax
    js .Lrrr_err
    mov eax, '$'
    mov rdx, r13
    mov rcx, r12
    jmp 9f
.Lrrr_nil:
    mov eax, 'N'
    xor edx, edx
    xor ecx, ecx
    jmp 9f
.Lrrr_err:
    mov rax, -1
    xor edx, edx
    xor ecx, ecx
9:  add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret

# Send RESP2 array command without reconnect: rdi = argc, rsi = argv {p,l}[] -> reply in (rax,rdx,rcx)
rd_send_raw:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                       # [0..31] itoa buf (16-byte aligned)
    mov rbx, rdi                      # argc
    mov r12, rsi                      # argv
    # compute exact wire size
    mov r13d, 32
    xor ecx, ecx
1:  cmp rcx, rbx
    jae 2f
    mov rax, rcx
    shl rax, 4
    mov rdx, [r12 + rax + 8]
    lea r13, [r13 + rdx + 24]
    inc rcx
    jmp 1b
2:  mov rdi, r13
    call av_alloc
    mov r14, rax                      # buf start
    mov r15, rax                      # cursor
    mov byte ptr [r15], '*'
    inc r15
    mov rdi, rbx
    mov rsi, r15
    call av_itoa
    add r15, rax
    mov word ptr [r15], 0x0a0d
    add r15, 2
    xor r13d, r13d
3:  cmp r13, rbx
    jae 4f
    mov byte ptr [r15], '$'
    inc r15
    mov rax, r13
    shl rax, 4
    mov rdi, [r12 + rax + 8]
    mov rsi, r15
    call av_itoa
    add r15, rax
    mov word ptr [r15], 0x0a0d
    add r15, 2
    mov rax, r13
    shl rax, 4
    mov rsi, [r12 + rax]
    mov rcx, [r12 + rax + 8]
    mov rdi, r15
    rep movsb
    mov r15, rdi
    mov word ptr [r15], 0x0a0d
    add r15, 2
    inc r13
    jmp 3b
4:  mov rdi, [rip + rd_fd]
    mov rsi, r14
    mov rdx, r15
    sub rdx, r14
    call av_net_write_all
    test rax, rax
    js 8f
    call rd_read_reply
    jmp 9f
8:  mov rax, -1
    xor edx, edx
    xor ecx, ecx
9:  add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

rd_connect:
    push rbx
    sub rsp, 48                       # [0..31] 2 argv slots (16-byte aligned)
    call rd_load_cfg
    call rd_close
    lea rdi, [rip + rd_host_buf]
    lea rsi, [rip + rd_port_buf]
    mov edx, 5
    call av_tcp_connect
    test rax, rax
    js 8f
    mov [rip + rd_fd], rax
    # AUTH if REDIS_PASSWORD set
    cmp byte ptr [rip + rd_pass_buf], 0
    je 1f
    strlit rax, rdx, "AUTH"
    mov [rsp], rax
    mov [rsp + 8], rdx
    lea rdi, [rip + rd_pass_buf]
    call av_strlen
    lea rcx, [rip + rd_pass_buf]
    mov [rsp + 16], rcx
    mov [rsp + 24], rax
    mov edi, 2
    mov rsi, rsp
    call rd_send_raw
    cmp rax, '+'
    jne 7f
1:  # SELECT if REDIS_DB set
    cmp byte ptr [rip + rd_db_buf], 0
    je 2f
    strlit rax, rdx, "SELECT"
    mov [rsp], rax
    mov [rsp + 8], rdx
    lea rdi, [rip + rd_db_buf]
    call av_strlen
    lea rcx, [rip + rd_db_buf]
    mov [rsp + 16], rcx
    mov [rsp + 24], rax
    mov edi, 2
    mov rsi, rsp
    call rd_send_raw
    cmp rax, '+'
    jne 7f
2:  xor eax, eax
    jmp 9f
7:  call rd_close
8:  mov rax, -1
9:  add rsp, 48
    pop rbx
    ret

# Public RESP2 command with auto-reconnect: av_redis_cmd(rdi = argc, rsi = argv) -> (rax, rdx, rcx)
.globl av_redis_cmd
av_redis_cmd:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    xor r13d, r13d
1:  cmp qword ptr [rip + rd_fd], 0
    jge 2f
    call rd_connect
    test rax, rax
    js 8f
2:  mov rdi, rbx
    mov rsi, r12
    call rd_send_raw
    cmp rax, -1
    jne 9f
    call rd_close
    test r13d, r13d
    jnz 8f
    mov r13d, 1
    jmp 1b
8:  mov rax, -1
    xor edx, edx
    xor ecx, ecx
9:  pop r13
    pop r12
    pop rbx
    ret

# Prepend REDIS_PREFIX + subprefix (rdx C string) to key (rdi, rsi) -> (rax, rdx) arena
.globl av_redis_key
av_redis_key:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call rd_load_cfg
    call av_sb_reset
    lea rdi, [rip + rd_pfx_buf]
    call av_sb_cstr
    test r13, r13
    jz 1f
    mov rdi, r13
    call av_sb_cstr
1:  mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_sb_finish
    pop r13
    pop r12
    pop rbx
    ret

# av_redis_get(rdi = key p, rsi = key l) -> (rax = val p, rdx = val l) or (0, 0)
.globl av_redis_get
av_redis_get:
    sub rsp, 40
    strlit rax, rdx, "GET"
    mov [rsp], rax
    mov [rsp + 8], rdx
    mov [rsp + 16], rdi
    mov [rsp + 24], rsi
    mov edi, 2
    mov rsi, rsp
    call av_redis_cmd
    cmp rax, '$'
    jne 8f
    mov rax, rdx
    mov rdx, rcx
    add rsp, 40
    ret
8:  xor eax, eax
    xor edx, edx
    add rsp, 40
    ret

# av_redis_set(rdi,rsi = key, rdx,rcx = val, r8 = ttl sec (0=forever), r9 = nx flag (1=NX))
# -> rax = 1 if stored, 0 otherwise
.globl av_redis_set
av_redis_set:
    push rbx
    push r12
    push r13
    sub rsp, 128                      # [0..95] up to 6 argv, [96..127] ttl str
    mov r12, r8                       # ttl
    mov r13, r9                       # nx
    strlit rax, r8, "SET"
    mov [rsp], rax
    mov [rsp + 8], r8
    mov [rsp + 16], rdi
    mov [rsp + 24], rsi
    mov [rsp + 32], rdx
    mov [rsp + 40], rcx
    mov ebx, 3
    test r12, r12
    jle 1f
    strlit rax, r8, "EX"
    mov [rsp + 48], rax
    mov [rsp + 56], r8
    mov rdi, r12
    lea rsi, [rsp + 96]
    call av_itoa
    lea rcx, [rsp + 96]
    mov [rsp + 64], rcx
    mov [rsp + 72], rax
    mov ebx, 5
1:  test r13, r13
    jz 2f
    mov rax, rbx
    shl rax, 4
    strlit r8, r9, "NX"
    mov [rsp + rax], r8
    mov [rsp + rax + 8], r9
    inc ebx
2:  mov edi, ebx
    mov rsi, rsp
    call av_redis_cmd
    xor ecx, ecx
    cmp rax, '+'
    sete cl
    mov eax, ecx
    add rsp, 128
    pop r13
    pop r12
    pop rbx
    ret

# av_redis_del(rdi,rsi = key) -> rax = deleted count
.globl av_redis_del
av_redis_del:
    sub rsp, 40
    strlit rax, rdx, "DEL"
    mov [rsp], rax
    mov [rsp + 8], rdx
    mov [rsp + 16], rdi
    mov [rsp + 24], rsi
    mov edi, 2
    mov rsi, rsp
    call av_redis_cmd
    cmp rax, ':'
    jne 8f
    mov rax, rdx
    add rsp, 40
    ret
8:  xor eax, eax
    add rsp, 40
    ret

.globl av_redis_flushdb
av_redis_flushdb:
    sub rsp, 24
    strlit rax, rdx, "FLUSHDB"
    mov [rsp], rax
    mov [rsp + 8], rdx
    mov edi, 1
    mov rsi, rsp
    call av_redis_cmd
    xor eax, eax
    add rsp, 24
    ret

# av_redis_incrby(rdi,rsi = key, rdx = amount) -> rax = new value
.globl av_redis_incrby
av_redis_incrby:
    sub rsp, 88                       # [0..47] 3 argv, [48..79] num buf
    strlit rax, rcx, "INCRBY"
    mov [rsp], rax
    mov [rsp + 8], rcx
    mov [rsp + 16], rdi
    mov [rsp + 24], rsi
    mov rdi, rdx
    lea rsi, [rsp + 48]
    call av_itoa
    lea rcx, [rsp + 48]
    mov [rsp + 32], rcx
    mov [rsp + 40], rax
    mov edi, 3
    mov rsi, rsp
    call av_redis_cmd
    cmp rax, ':'
    jne 8f
    mov rax, rdx
    add rsp, 88
    ret
8:  xor eax, eax
    add rsp, 88
    ret

# av_redis_expire(rdi,rsi = key, rdx = seconds) -> rax = 1/0
.globl av_redis_expire
av_redis_expire:
    sub rsp, 88
    strlit rax, rcx, "EXPIRE"
    mov [rsp], rax
    mov [rsp + 8], rcx
    mov [rsp + 16], rdi
    mov [rsp + 24], rsi
    mov rdi, rdx
    lea rsi, [rsp + 48]
    call av_itoa
    lea rcx, [rsp + 48]
    mov [rsp + 32], rcx
    mov [rsp + 40], rax
    mov edi, 3
    mov rsi, rsp
    call av_redis_cmd
    cmp rax, ':'
    jne 8f
    mov rax, rdx
    add rsp, 88
    ret
8:  xor eax, eax
    add rsp, 88
    ret

# av_redis_ttl(rdi,rsi = key) -> rax = seconds (-1 no ttl, -2 missing)
.globl av_redis_ttl
av_redis_ttl:
    sub rsp, 40
    strlit rax, rdx, "TTL"
    mov [rsp], rax
    mov [rsp + 8], rdx
    mov [rsp + 16], rdi
    mov [rsp + 24], rsi
    mov edi, 2
    mov rsi, rsp
    call av_redis_cmd
    cmp rax, ':'
    jne 8f
    mov rax, rdx
    add rsp, 40
    ret
8:  mov rax, -2
    add rsp, 40
    ret

# av_redis_rpush(rdi,rsi = key, rdx,rcx = val) -> rax = 0 ok / 1 err
.globl av_redis_rpush
av_redis_rpush:
    sub rsp, 56
    strlit rax, r8, "RPUSH"
    mov [rsp], rax
    mov [rsp + 8], r8
    mov [rsp + 16], rdi
    mov [rsp + 24], rsi
    mov [rsp + 32], rdx
    mov [rsp + 40], rcx
    mov edi, 3
    mov rsi, rsp
    call av_redis_cmd
    xor ecx, ecx
    cmp rax, ':'
    setne cl
    mov eax, ecx
    add rsp, 56
    ret

# av_redis_lpop(rdi,rsi = key) -> (rax = val p, rdx = val l) or (0, 0)
.globl av_redis_lpop
av_redis_lpop:
    sub rsp, 40
    strlit rax, rdx, "LPOP"
    mov [rsp], rax
    mov [rsp + 8], rdx
    mov [rsp + 16], rdi
    mov [rsp + 24], rsi
    mov edi, 2
    mov rsi, rsp
    call av_redis_cmd
    cmp rax, '$'
    jne 8f
    mov rax, rdx
    mov rdx, rcx
    add rsp, 40
    ret
8:  xor eax, eax
    xor edx, edx
    add rsp, 40
    ret
