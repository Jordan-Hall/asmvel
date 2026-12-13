# ============================================================================
#  argon2.s - BLAKE2b (RFC 7693) and Argon2i / Argon2id (RFC 9106, v1.3)
#
#  av_blake2b(out, outlen, in, inlen)
#  av_argon2(params)              raw tag, the struct below; eax = 0 on success
#  av_argon2_hash(pw p,l, type)   -> PHC string "$argon2id$v=19$m=..,t=..,p=..$salt$hash"
#                                    (ARGON_MEMORY KiB, ARGON_TIME, ARGON_THREADS;
#                                    Laravel's defaults 65536 / 4 / 1)
#  av_argon2_verify(pw p,l, phc p,l) -> 1 if it matches (constant-time compare)
#  av_argon2_params_match(phc p,l, type) -> 1 if the hash uses today's settings
#
#  Lanes are filled one after another inside each slice, which gives the same
#  result as filling them in parallel threads.
# ============================================================================
.include "asmvel.inc"

# Argon2 parameter block
.equ A_PWD,   0
.equ A_PWDL,  8
.equ A_SALT,  16
.equ A_SALTL, 24
.equ A_KEY,   32
.equ A_KEYL,  40
.equ A_AD,    48
.equ A_ADL,   56
.equ A_T,     64
.equ A_M,     72
.equ A_P,     80
.equ A_TAGL,  88
.equ A_OUT,   96
.equ A_TYPE,  104
.equ A_SIZE,  112

# BLAKE2b context
.equ B2_H,      0
.equ B2_T,      64
.equ B2_BUFLEN, 72
.equ B2_OUTLEN, 80
.equ B2_BUF,    88
.equ B2_SIZE,   224

.equ ARGON2_MAX_KIB, 4194304            # 4 GiB
.equ ARGON2_MAX_T,   1024
.equ ARGON2_MAX_P,   64

.section .rodata
.balign 8
b2_iv:
    .quad 0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1
    .quad 0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179
b2_sigma:
    .byte 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15
    .byte 14,10,4,8,9,15,13,6,1,12,0,2,11,7,5,3
    .byte 11,8,12,0,5,2,15,13,10,14,3,6,7,1,9,4
    .byte 7,9,3,1,13,12,11,14,2,6,5,10,4,0,15,8
    .byte 9,0,5,7,2,4,10,15,14,1,11,12,6,8,3,13
    .byte 2,12,6,10,0,11,8,3,4,13,7,5,15,14,1,9
    .byte 12,5,1,15,14,13,4,10,0,7,6,3,9,2,8,11
    .byte 13,11,7,14,12,1,3,9,5,0,15,4,8,6,2,10
    .byte 6,15,14,9,11,3,0,8,12,2,13,7,1,4,10,5
    .byte 10,2,8,4,7,6,1,5,15,11,9,14,3,12,13,0
    .byte 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15
    .byte 14,10,4,8,9,15,13,6,1,12,0,2,11,7,5,3
type_names:
    .quad tn_d, tn_i, tn_id
tn_d:  .asciz "argon2d"
tn_i:  .asciz "argon2i"
tn_id: .asciz "argon2id"

.bss
.balign 64
blk_r:      .skip 1024
blk_t:      .skip 1024
blk_zero:   .skip 1024
blk_input:  .skip 1024
blk_addr:   .skip 1024
blk_final:  .skip 1024
a_mem:      .skip 8
a_blocks:   .skip 8               # m' (memory blocks)
a_lanelen:  .skip 8
a_seg:      .skip 8
a_lanes:    .skip 8
a_passes:   .skip 8
a_type:     .skip 8

.text
# ================================================================ BLAKE2b ==
.macro B2G a, b, c, d, x, y
    mov rax, [rsp + 8*\a]
    mov rbx, [rsp + 8*\b]
    mov rcx, [rsp + 8*\c]
    mov rdx, [rsp + 8*\d]
    movzx r8d, byte ptr [r15 + \x]
    add rax, rbx
    add rax, [rbp + 8*r8]
    xor rdx, rax
    ror rdx, 32
    add rcx, rdx
    xor rbx, rcx
    ror rbx, 24
    movzx r8d, byte ptr [r15 + \y]
    add rax, rbx
    add rax, [rbp + 8*r8]
    xor rdx, rax
    ror rdx, 16
    add rcx, rdx
    xor rbx, rcx
    ror rbx, 63
    mov [rsp + 8*\a], rax
    mov [rsp + 8*\b], rbx
    mov [rsp + 8*\c], rcx
    mov [rsp + 8*\d], rdx
.endm

# b2_compress(rdi = ctx, esi = 1 for the last block)
b2_compress:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 136
    mov r12, rdi
    lea r9, [rip + b2_iv]
    xor eax, eax
1:  mov rcx, [r12 + 8*rax]
    mov [rsp + 8*rax], rcx
    mov rcx, [r9 + 8*rax]
    mov [rsp + 64 + 8*rax], rcx
    inc eax
    cmp eax, 8
    jb 1b
    mov rax, [r12 + B2_T]
    xor [rsp + 96], rax
    test esi, esi
    jz 2f
    not qword ptr [rsp + 112]
2:  lea rbp, [r12 + B2_BUF]
    lea r15, [rip + b2_sigma]
    mov r14d, 12
3:  B2G 0, 4,  8, 12, 0, 1
    B2G 1, 5,  9, 13, 2, 3
    B2G 2, 6, 10, 14, 4, 5
    B2G 3, 7, 11, 15, 6, 7
    B2G 0, 5, 10, 15, 8, 9
    B2G 1, 6, 11, 12, 10, 11
    B2G 2, 7,  8, 13, 12, 13
    B2G 3, 4,  9, 14, 14, 15
    add r15, 16
    dec r14d
    jnz 3b
    xor eax, eax
4:  mov rcx, [rsp + 8*rax]
    xor rcx, [rsp + 64 + 8*rax]
    xor [r12 + 8*rax], rcx
    inc eax
    cmp eax, 8
    jb 4b
    add rsp, 136
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

# b2_init(rdi = ctx, esi = outlen 1..64)
b2_init:
    lea r9, [rip + b2_iv]
    xor eax, eax
1:  mov rcx, [r9 + 8*rax]
    mov [rdi + 8*rax], rcx
    inc eax
    cmp eax, 8
    jb 1b
    mov eax, esi
    or eax, 0x01010000
    xor [rdi], rax
    xor eax, eax
    mov [rdi + B2_T], rax
    mov [rdi + B2_BUFLEN], rax
    mov [rdi + B2_OUTLEN], rsi
    ret

# b2_update(rdi = ctx, rsi = p, rdx = len)
b2_update:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
1:  test r13, r13
    jz 9f
    mov rax, [rbx + B2_BUFLEN]
    cmp rax, 128
    jne 2f
    add qword ptr [rbx + B2_T], 128
    mov rdi, rbx
    xor esi, esi
    call b2_compress
    xor eax, eax
    mov [rbx + B2_BUFLEN], rax
2:  mov ecx, 128
    sub rcx, rax
    cmp rcx, r13
    cmova rcx, r13
    add [rbx + B2_BUFLEN], rcx
    sub r13, rcx
    lea rdi, [rbx + B2_BUF + rax]
    mov rsi, r12
    add r12, rcx
    rep movsb
    jmp 1b
9:  pop r13
    pop r12
    pop rbx
    ret

# b2_update32(rdi = ctx, esi = value): absorb a little-endian 32-bit word
b2_update32:
    sub rsp, 24
    mov [rsp], esi
    mov rsi, rsp
    mov edx, 4
    call b2_update
    add rsp, 24
    ret

# b2_final(rdi = ctx, rsi = out)
b2_final:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov rax, [rbx + B2_BUFLEN]
    add [rbx + B2_T], rax
    lea rdi, [rbx + B2_BUF + rax]
    mov ecx, 128
    sub rcx, rax
    xor eax, eax
    rep stosb
    mov rdi, rbx
    mov esi, 1
    call b2_compress
    mov rdi, r12
    mov rsi, rbx
    mov rcx, [rbx + B2_OUTLEN]
    rep movsb
    add rsp, 8
    pop r12
    pop rbx
    ret

# av_blake2b(rdi = out, rsi = outlen 1..64, rdx = in, rcx = inlen)
.globl av_blake2b
av_blake2b:
    push rbx
    push r12
    push r13
    sub rsp, B2_SIZE
    mov rbx, rdi
    mov r12, rdx
    mov r13, rcx
    mov rdi, rsp
    call b2_init
    mov rdi, rsp
    mov rsi, r12
    mov rdx, r13
    call b2_update
    mov rdi, rsp
    mov rsi, rbx
    call b2_final
    add rsp, B2_SIZE
    pop r13
    pop r12
    pop rbx
    ret

# hprime(rdi = out, rsi = outlen, rdx = in, rcx = inlen): Argon2's H'
hprime:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 368                      # ctx 224 | V 64 @224 | W 64 @288 | len @352
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov esi, 64
    cmp r12, 64
    cmovbe esi, r12d
    mov rdi, rsp
    call b2_init
    mov rdi, rsp
    mov esi, r12d
    call b2_update32
    mov rdi, rsp
    mov rsi, r13
    mov rdx, r14
    call b2_update
    cmp r12, 64
    ja 1f
    mov rdi, rsp
    mov rsi, rbx
    call b2_final
    jmp 9f
1:  mov rdi, rsp
    lea rsi, [rsp + 224]
    call b2_final
    mov rdi, rbx
    lea rsi, [rsp + 224]
    mov ecx, 32
    rep movsb
    add rbx, 32
    lea r15, [r12 - 32]
2:  lea rdi, [rsp + 288]
    lea rsi, [rsp + 224]
    mov ecx, 64
    rep movsb
    mov esi, 64
    cmp r15, 64
    cmovbe esi, r15d
    lea rdi, [rsp + 224]
    lea rdx, [rsp + 288]
    mov ecx, 64
    call av_blake2b
    cmp r15, 64
    jbe 3f
    mov rdi, rbx
    lea rsi, [rsp + 224]
    mov ecx, 32
    rep movsb
    add rbx, 32
    sub r15, 32
    jmp 2b
3:  mov rdi, rbx
    lea rsi, [rsp + 224]
    mov rcx, r15
    rep movsb
9:  add rsp, 368
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ========================================================= compression G ==
# BlaMka G on words a,b,c,d of a 16-word group; word k lives at
# r10 + (k >> 1) * S + (k & 1) * 8   (S = 16: a row, S = 128: a column)
.macro GB a, b, c, d, S
    mov rax, [r10 + ((\a >> 1) * \S + (\a & 1) * 8)]
    mov rcx, [r10 + ((\b >> 1) * \S + (\b & 1) * 8)]
    mov rdx, [r10 + ((\c >> 1) * \S + (\c & 1) * 8)]
    mov rsi, [r10 + ((\d >> 1) * \S + (\d & 1) * 8)]
    mov r8d, eax
    mov r9d, ecx
    imul r8, r9
    add rax, rcx
    lea rax, [rax + 2*r8]
    xor rsi, rax
    ror rsi, 32
    mov r8d, edx
    mov r9d, esi
    imul r8, r9
    add rdx, rsi
    lea rdx, [rdx + 2*r8]
    xor rcx, rdx
    ror rcx, 24
    mov r8d, eax
    mov r9d, ecx
    imul r8, r9
    add rax, rcx
    lea rax, [rax + 2*r8]
    xor rsi, rax
    ror rsi, 16
    mov r8d, edx
    mov r9d, esi
    imul r8, r9
    add rdx, rsi
    lea rdx, [rdx + 2*r8]
    xor rcx, rdx
    ror rcx, 63
    mov [r10 + ((\a >> 1) * \S + (\a & 1) * 8)], rax
    mov [r10 + ((\b >> 1) * \S + (\b & 1) * 8)], rcx
    mov [r10 + ((\c >> 1) * \S + (\c & 1) * 8)], rdx
    mov [r10 + ((\d >> 1) * \S + (\d & 1) * 8)], rsi
.endm

.macro PERM S
    GB 0, 4,  8, 12, \S
    GB 1, 5,  9, 13, \S
    GB 2, 6, 10, 14, \S
    GB 3, 7, 11, 15, \S
    GB 0, 5, 10, 15, \S
    GB 1, 6, 11, 12, \S
    GB 2, 7,  8, 13, \S
    GB 3, 4,  9, 14, \S
.endm

# fill_block(rdi = prev, rsi = ref, rdx = next, ecx = xor into next)
# next = P(prev ^ ref) ^ prev ^ ref  [^ next]
fill_block:
    lea r10, [rip + blk_r]
    lea r11, [rip + blk_t]
    xor eax, eax
1:  mov r8, [rsi + 8*rax]
    xor r8, [rdi + 8*rax]
    mov [r10 + 8*rax], r8
    test ecx, ecx
    jz 2f
    xor r8, [rdx + 8*rax]
2:  mov [r11 + 8*rax], r8
    inc eax
    cmp eax, 128
    jb 1b
    mov rdi, rdx                      # next (GB does not touch rdi)
    mov r11d, 8
3:  PERM 16
    add r10, 128
    dec r11d
    jnz 3b
    lea r10, [rip + blk_r]
    mov r11d, 8
4:  PERM 128
    add r10, 16
    dec r11d
    jnz 4b
    lea r10, [rip + blk_r]
    lea r11, [rip + blk_t]
    xor eax, eax
5:  mov r8, [r10 + 8*rax]
    xor r8, [r11 + 8*rax]
    mov [rdi + 8*rax], r8
    inc eax
    cmp eax, 128
    jb 5b
    ret

next_addresses:
    sub rsp, 8
    inc qword ptr [rip + blk_input + 48]
    lea rdi, [rip + blk_zero]
    lea rsi, [rip + blk_input]
    lea rdx, [rip + blk_addr]
    xor ecx, ecx
    call fill_block
    lea rdi, [rip + blk_zero]
    lea rsi, [rip + blk_addr]
    lea rdx, [rip + blk_addr]
    xor ecx, ecx
    call fill_block
    add rsp, 8
    ret

# ============================================================== segments ==
# fill_segment(rdi = pass, rsi = lane, rdx = slice)
fill_segment:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                       # [0] pass [8] lane [16] slice [24] ref lane
    mov [rsp], rdi
    mov [rsp + 8], rsi
    mov [rsp + 16], rdx
    xor ebx, ebx                      # data-independent addressing?
    mov rax, [rip + a_type]
    cmp rax, 1
    je 1f
    cmp rax, 2
    jne 2f
    test rdi, rdi
    jnz 2f
    cmp rdx, 2
    jae 2f
1:  mov ebx, 1
    lea rdi, [rip + blk_input]
    mov ecx, 1024
    xor eax, eax
    rep stosb
    lea rdi, [rip + blk_input]
    mov rax, [rsp]
    mov [rdi], rax
    mov rax, [rsp + 8]
    mov [rdi + 8], rax
    mov rax, [rsp + 16]
    mov [rdi + 16], rax
    mov rax, [rip + a_blocks]
    mov [rdi + 24], rax
    mov rax, [rip + a_passes]
    mov [rdi + 32], rax
    mov rax, [rip + a_type]
    mov [rdi + 40], rax
2:  xor r12d, r12d                    # i
    mov rax, [rsp]
    or rax, [rsp + 16]
    jnz 3f
    mov r12d, 2
    test ebx, ebx
    jz 3f
    call next_addresses
3:  mov rax, [rsp + 8]
    imul rax, [rip + a_lanelen]
    mov rcx, [rsp + 16]
    imul rcx, [rip + a_seg]
    add rax, rcx
    lea r14, [rax + r12]              # curr offset
    mov rax, r14
    xor edx, edx
    div qword ptr [rip + a_lanelen]
    lea r15, [r14 - 1]                # prev offset
    test rdx, rdx
    jnz 4f
    add r15, [rip + a_lanelen]
4:  cmp r12, [rip + a_seg]
    jae 9f
    mov rax, r14
    xor edx, edx
    div qword ptr [rip + a_lanelen]
    cmp rdx, 1
    jne 5f
    lea r15, [r14 - 1]
5:  test ebx, ebx
    jz 6f
    test r12d, 127
    jnz 51f
    call next_addresses
51: mov eax, r12d
    and eax, 127
    lea rcx, [rip + blk_addr]
    mov rbp, [rcx + 8*rax]
    jmp 7f
6:  mov rax, r15
    shl rax, 10
    add rax, [rip + a_mem]
    mov rbp, [rax]
7:  # ref lane
    mov rax, rbp
    shr rax, 32
    xor edx, edx
    div qword ptr [rip + a_lanes]
    mov rax, [rsp]
    or rax, [rsp + 16]
    jnz 71f
    mov rdx, [rsp + 8]
71: mov [rsp + 24], rdx
    # reference area size -> r13
    mov rax, [rsp + 16]
    imul rax, [rip + a_seg]           # slice * seg
    cmp qword ptr [rsp], 0
    je 72f
    mov rax, [rip + a_lanelen]
    sub rax, [rip + a_seg]            # lane_length - seg
    jmp 73f
72: cmp qword ptr [rsp + 16], 0
    jne 73f
    lea r13, [r12 - 1]                # pass 0, slice 0: i - 1
    jmp 75f
73: cmp rdx, [rsp + 8]
    jne 74f
    lea r13, [rax + r12 - 1]          # same lane
    jmp 75f
74: mov r13, rax                      # other lane
    test r12, r12
    jnz 75f
    dec r13
75: # relative position
    mov eax, ebp
    imul rax, rax
    shr rax, 32
    imul rax, r13
    shr rax, 32
    mov rcx, r13
    dec rcx
    sub rcx, rax
    # start position
    xor eax, eax
    cmp qword ptr [rsp], 0
    je 76f
    mov rdx, [rsp + 16]
    cmp rdx, 3
    je 76f
    lea rax, [rdx + 1]
    imul rax, [rip + a_seg]
76: add rax, rcx
    xor edx, edx
    div qword ptr [rip + a_lanelen]   # rdx = ref index
    mov rax, [rsp + 24]
    imul rax, [rip + a_lanelen]
    add rax, rdx
    shl rax, 10
    mov rsi, [rip + a_mem]
    add rsi, rax                      # ref block
    mov rdi, r15
    shl rdi, 10
    add rdi, [rip + a_mem]            # prev block
    mov rdx, r14
    shl rdx, 10
    add rdx, [rip + a_mem]            # current block
    xor ecx, ecx
    cmp qword ptr [rsp], 0
    setne cl
    call fill_block
    inc r12
    inc r14
    inc r15
    jmp 4b
9:  add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

# ================================================================= Argon2 ==
# av_argon2(rdi = params) -> eax = 0 ok, 1 bad parameters, 2 out of memory
.globl av_argon2
av_argon2:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 312                      # ctx 224 | H0 buffer 72 @224
    mov rbx, rdi
    mov eax, 1
    mov rcx, [rbx + A_T]
    test rcx, rcx
    jz 99f
    cmp rcx, ARGON2_MAX_T
    ja 99f
    mov rcx, [rbx + A_P]
    test rcx, rcx
    jz 99f
    cmp rcx, ARGON2_MAX_P
    ja 99f
    shl rcx, 3
    cmp [rbx + A_M], rcx
    jb 99f
    cmp qword ptr [rbx + A_M], ARGON2_MAX_KIB
    ja 99f
    mov rcx, [rbx + A_TAGL]
    cmp rcx, 4
    jb 99f
    cmp rcx, 1024
    ja 99f
    cmp qword ptr [rbx + A_TYPE], 2
    ja 99f
    # ---- H0
    mov rdi, rsp
    mov esi, 64
    call b2_init
    mov rdi, rsp
    mov esi, [rbx + A_P]
    call b2_update32
    mov rdi, rsp
    mov esi, [rbx + A_TAGL]
    call b2_update32
    mov rdi, rsp
    mov esi, [rbx + A_M]
    call b2_update32
    mov rdi, rsp
    mov esi, [rbx + A_T]
    call b2_update32
    mov rdi, rsp
    mov esi, 0x13
    call b2_update32
    mov rdi, rsp
    mov esi, [rbx + A_TYPE]
    call b2_update32
    xor r12d, r12d
1:  mov rdi, rsp
    mov esi, [rbx + A_PWDL + r12]
    call b2_update32
    mov rdi, rsp
    mov rsi, [rbx + A_PWD + r12]
    mov rdx, [rbx + A_PWDL + r12]
    call b2_update
    add r12, 16
    cmp r12, 64
    jb 1b
    mov rdi, rsp
    lea rsi, [rsp + 224]
    call b2_final
    # ---- geometry
    mov rax, [rbx + A_M]
    mov rcx, [rbx + A_P]
    shl rcx, 2
    xor edx, edx
    div rcx
    mov [rip + a_seg], rax
    shl rax, 2
    mov [rip + a_lanelen], rax
    imul rax, [rbx + A_P]
    mov [rip + a_blocks], rax
    mov rax, [rbx + A_P]
    mov [rip + a_lanes], rax
    mov rax, [rbx + A_T]
    mov [rip + a_passes], rax
    mov rax, [rbx + A_TYPE]
    mov [rip + a_type], rax
    # ---- memory
    mov eax, SYS_mmap
    xor edi, edi
    mov rsi, [rip + a_blocks]
    shl rsi, 10
    mov edx, 3                        # PROT_READ | PROT_WRITE
    mov r10d, 0x22                    # MAP_PRIVATE | MAP_ANONYMOUS
    mov r8, -1
    xor r9d, r9d
    syscall
    cmp rax, -4096
    ja 98f
    mov [rip + a_mem], rax
    # ---- first two blocks of every lane
    xor r12d, r12d                    # lane
2:  cmp r12, [rip + a_lanes]
    jae 3f
    mov [rsp + 228 + 64], r12d        # LE32(lane) at H0 buffer + 68
    xor r13d, r13d
21: mov [rsp + 224 + 64], r13d        # LE32(0 | 1) at H0 buffer + 64
    mov rdi, r12
    imul rdi, [rip + a_lanelen]
    add rdi, r13
    shl rdi, 10
    add rdi, [rip + a_mem]
    mov esi, 1024
    lea rdx, [rsp + 224]
    mov ecx, 72
    call hprime
    inc r13
    cmp r13, 2
    jb 21b
    inc r12
    jmp 2b
    # ---- passes
3:  xor r12d, r12d                    # pass
4:  cmp r12, [rip + a_passes]
    jae 7f
    xor r13d, r13d                    # slice
5:  xor r14d, r14d                    # lane
6:  mov rdi, r12
    mov rsi, r14
    mov rdx, r13
    call fill_segment
    inc r14
    cmp r14, [rip + a_lanes]
    jb 6b
    inc r13
    cmp r13, 4
    jb 5b
    inc r12
    jmp 4b
    # ---- final block = XOR of every lane's last block
7:  lea rdi, [rip + blk_final]
    mov rsi, [rip + a_lanelen]
    dec rsi
    shl rsi, 10
    add rsi, [rip + a_mem]
    mov ecx, 1024
    rep movsb
    mov r12d, 1
8:  cmp r12, [rip + a_lanes]
    jae 81f
    mov rsi, r12
    inc rsi
    imul rsi, [rip + a_lanelen]
    dec rsi
    shl rsi, 10
    add rsi, [rip + a_mem]
    lea rdi, [rip + blk_final]
    xor eax, eax
82: mov rcx, [rsi + 8*rax]
    xor [rdi + 8*rax], rcx
    inc eax
    cmp eax, 128
    jb 82b
    inc r12
    jmp 8b
81: mov rdi, [rbx + A_OUT]
    mov rsi, [rbx + A_TAGL]
    lea rdx, [rip + blk_final]
    mov ecx, 1024
    call hprime
    # wipe and release
    lea rdi, [rip + blk_r]
    mov ecx, 1024 * 6
    xor eax, eax
    rep stosb
    lea rdi, [rsp + 224]
    mov ecx, 72
    rep stosb
    mov eax, SYS_munmap
    mov rdi, [rip + a_mem]
    mov rsi, [rip + a_blocks]
    shl rsi, 10
    syscall
    xor eax, eax
    jmp 99f
98: mov eax, 2
99: add rsp, 312
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

# ============================================================ PHC strings ==
# current settings -> r8 = m, r9 = t, r10 = p (clobbers caller-saved)
argon_settings:
    push rbx
    push r12
    push r13
    cstr rdi, "ARGON_MEMORY"
    mov esi, 65536
    call av_env_int
    mov rbx, rax
    cstr rdi, "ARGON_TIME"
    mov esi, 4
    call av_env_int
    mov r12, rax
    cstr rdi, "ARGON_THREADS"
    mov esi, 1
    call av_env_int
    mov r10, rax
    mov r8, rbx
    mov r9, r12
    pop r13
    pop r12
    pop rbx
    ret

# sb_phc_prefix(rdi = type, rsi = m, rdx = t, rcx = p): "$argon2id$v=19$m=M,t=T,p=P$"
sb_phc_prefix:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov dil, '$'
    call av_sb_char
    lea rax, [rip + type_names]
    mov rdi, [rax + 8*rbx]
    call av_sb_cstr
    cstr rdi, "$v=19$m="
    call av_sb_cstr
    mov rdi, r12
    call av_sb_int
    cstr rdi, ",t="
    call av_sb_cstr
    mov rdi, r13
    call av_sb_int
    cstr rdi, ",p="
    call av_sb_cstr
    mov rdi, r14
    call av_sb_int
    mov dil, '$'
    call av_sb_char
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_argon2_hash(rdi = pw, rsi = len, edx = type 1 argon2i | 2 argon2id)
# -> (rax, rdx) PHC string (arena)
.globl av_argon2_hash
av_argon2_hash:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, A_SIZE + 64              # params | salt 16 @A_SIZE | tag 32 @A_SIZE+16
    mov rbx, rdi
    mov r12, rsi
    mov r13d, edx
    call argon_settings
    mov [rsp + A_M], r8
    mov [rsp + A_T], r9
    mov [rsp + A_P], r10
    lea rdi, [rsp + A_SIZE]
    mov esi, 16
    call av_random
    mov [rsp + A_PWD], rbx
    mov [rsp + A_PWDL], r12
    lea rax, [rsp + A_SIZE]
    mov [rsp + A_SALT], rax
    mov qword ptr [rsp + A_SALTL], 16
    xor eax, eax
    mov [rsp + A_KEY], rax
    mov [rsp + A_KEYL], rax
    mov [rsp + A_AD], rax
    mov [rsp + A_ADL], rax
    mov qword ptr [rsp + A_TAGL], 32
    lea rax, [rsp + A_SIZE + 16]
    mov [rsp + A_OUT], rax
    mov [rsp + A_TYPE], r13
    mov rdi, rsp
    call av_argon2
    test eax, eax
    jnz 9f
    # base64 first (av_b64_encode uses the arena, not the string builder)
    lea rdi, [rsp + A_SIZE]
    mov esi, 16
    xor edx, edx
    call av_b64_encode
    mov r14, rax
    mov r15, rdx
    lea rdi, [rsp + A_SIZE + 16]
    mov esi, 32
    xor edx, edx
    call av_b64_encode
    mov rbx, rax
    mov r12, rdx
    call av_sb_reset
    mov rdi, r13
    mov rsi, [rsp + A_M]
    mov rdx, [rsp + A_T]
    mov rcx, [rsp + A_P]
    call sb_phc_prefix
    mov rdi, r14
    mov rsi, r15
    call strip_pad
    call av_sb_mem
    mov dil, '$'
    call av_sb_char
    mov rdi, rbx
    mov rsi, r12
    call strip_pad
    call av_sb_mem
    call av_sb_finish
    add rsp, A_SIZE + 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
9:  cstr rdi, "argon2: invalid ARGON_MEMORY / ARGON_TIME / ARGON_THREADS"
    jmp av_panic

# strip_pad(rdi = p, rsi = len) -> rdi, rsi without trailing '='
strip_pad:
1:  test rsi, rsi
    jz 2f
    cmp byte ptr [rdi + rsi - 1], '='
    jne 2f
    dec rsi
    jmp 1b
2:  ret

# parse_num(rdi = cursor, rsi = end, edx = expected letter) -> rax = value,
# rdi = cursor after the digits; rax = -1 on error. Expects "<letter>=<digits>".
parse_num:
    lea rax, [rdi + 2]
    cmp rax, rsi
    ja 8f
    movzx eax, byte ptr [rdi]
    cmp eax, edx
    jne 8f
    cmp byte ptr [rdi + 1], '='
    jne 8f
    add rdi, 2
    xor eax, eax
    xor ecx, ecx                      # digit count
1:  cmp rdi, rsi
    jae 2f
    movzx edx, byte ptr [rdi]
    sub edx, '0'
    cmp edx, 9
    ja 2f
    imul rax, rax, 10
    add rax, rdx
    inc rdi
    inc ecx
    cmp ecx, 10
    ja 8f
    jmp 1b
2:  test ecx, ecx
    jz 8f
    ret
8:  mov rax, -1
    ret

# parse_phc(rdi = p, rsi = len, rdx = params) -> eax = 1 ok; fills type, m, t,
# p, salt, and stores the expected hash at [params + A_KEY] / [A_KEYL]
# (the caller moves it out before computing)
parse_phc:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    lea r12, [rdi + rsi]              # end
    mov r13, rdx
    # type
    cstr rdx, "$argon2id$"
    mov r14d, 2
    mov rdi, rbx
    mov rsi, r12
    sub rsi, rbx
    call av_starts_with
    test eax, eax
    jnz 1f
    cstr rdx, "$argon2i$"
    mov r14d, 1
    mov rdi, rbx
    mov rsi, r12
    sub rsi, rbx
    call av_starts_with
    test eax, eax
    jz 8f
    lea rbx, [rbx - 1]                # "$argon2i$" is one byte shorter
1:  add rbx, 10
    mov [r13 + A_TYPE], r14
    # "v=19$" (version 1.3 only)
    mov rdi, rbx
    mov rsi, r12
    mov edx, 'v'
    call parse_num
    cmp rax, 19
    jne 8f
    cmp rdi, r12
    jae 8f
    cmp byte ptr [rdi], '$'
    jne 8f
    lea rbx, [rdi + 1]
    mov rdi, rbx
    mov rsi, r12
    mov edx, 'm'
    call parse_num
    test rax, rax
    js 8f
    mov [r13 + A_M], rax
    cmp rdi, r12
    jae 8f
    cmp byte ptr [rdi], ','
    jne 8f
    inc rdi
    mov rsi, r12
    mov edx, 't'
    call parse_num
    test rax, rax
    js 8f
    mov [r13 + A_T], rax
    cmp rdi, r12
    jae 8f
    cmp byte ptr [rdi], ','
    jne 8f
    inc rdi
    mov rsi, r12
    mov edx, 'p'
    call parse_num
    test rax, rax
    js 8f
    mov [r13 + A_P], rax
    cmp rdi, r12
    jae 8f
    cmp byte ptr [rdi], '$'
    jne 8f
    lea rbx, [rdi + 1]
    # salt up to the next '$'
    mov rcx, rbx
3:  cmp rcx, r12
    jae 8f
    cmp byte ptr [rcx], '$'
    je 4f
    inc rcx
    jmp 3b
4:  mov r15, rcx
    mov rdi, rbx
    mov rsi, rcx
    sub rsi, rbx
    jz 8f
    call av_b64_decode
    test rax, rax
    jz 8f
    cmp rdx, 8
    jb 8f
    mov [r13 + A_SALT], rax
    mov [r13 + A_SALTL], rdx
    lea rdi, [r15 + 1]
    mov rsi, r12
    sub rsi, rdi
    jz 8f
    call av_b64_decode
    test rax, rax
    jz 8f
    cmp rdx, 4
    jb 8f
    cmp rdx, 1024
    ja 8f
    mov [r13 + A_KEY], rax
    mov [r13 + A_KEYL], rdx
    mov eax, 1
    jmp 9f
8:  xor eax, eax
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_argon2_verify(rdi = pw, rsi = len, rdx = phc, rcx = len) -> eax = 1 on match
.globl av_argon2_verify
av_argon2_verify:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, A_SIZE + 16
    mov rbx, rdi
    mov r12, rsi
    mov rdi, rdx
    mov rsi, rcx
    mov rdx, rsp
    call parse_phc
    test eax, eax
    jz 8f
    mov r13, [rsp + A_KEY]            # expected tag
    mov r14, [rsp + A_KEYL]
    mov rdi, r14
    call av_alloc
    mov r15, rax
    mov [rsp + A_PWD], rbx
    mov [rsp + A_PWDL], r12
    xor eax, eax
    mov [rsp + A_KEY], rax
    mov [rsp + A_KEYL], rax
    mov [rsp + A_AD], rax
    mov [rsp + A_ADL], rax
    mov [rsp + A_TAGL], r14
    mov [rsp + A_OUT], r15
    mov rdi, rsp
    call av_argon2
    test eax, eax
    jnz 8f
    mov rdi, r13
    mov rsi, r15
    mov rdx, r14
    call av_memeq_ct
    jmp 9f
8:  xor eax, eax
9:  add rsp, A_SIZE + 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_argon2_params_match(rdi = phc, rsi = len, edx = type) -> eax = 1 when the
# hash was made with the current type and ARGON_* settings (else: rehash)
.globl av_argon2_params_match
av_argon2_params_match:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13d, edx
    call argon_settings
    mov rdi, r13
    mov rsi, r8
    mov rdx, r9
    mov rcx, r10
    push rcx
    push rdx
    push rsi
    push rdi
    call av_sb_reset
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    call sb_phc_prefix
    call av_sb_finish
    mov rdx, rax
    mov rdi, rbx
    mov rsi, r12
    call av_starts_with
    pop r13
    pop r12
    pop rbx
    ret

# ================================================================ console ==
# unhex_arg(edi = argv index) -> (rax, rdx) decoded bytes (arena); (0,0) if absent
unhex_arg:
    push rbx
    push r12
    push r13
    call av_arg_n
    test rax, rax
    jz 9f
    mov rbx, rax
    mov r12, rdx
    shr rdx, 1
    lea rdi, [rdx + 1]
    call av_alloc
    mov r13, rax
    xor ecx, ecx
1:  lea rdx, [rcx*2 + 1]
    cmp rdx, r12
    jae 8f
    movzx eax, byte ptr [rbx + rcx*2]
    call hexval
    mov r8d, eax
    shl r8d, 4
    movzx eax, byte ptr [rbx + rcx*2 + 1]
    call hexval
    or eax, r8d
    mov [r13 + rcx], al
    inc rcx
    jmp 1b
8:  mov rax, r13
    mov rdx, rcx
9:  pop r13
    pop r12
    pop rbx
    ret
hexval:
    sub eax, '0'
    cmp eax, 9
    jbe 1f
    or eax, 0x20
    sub eax, 'a' - '0' - 10
1:  and eax, 15
    ret

command "argon2", cmd_argon2, "Raw Argon2 tag: argon2 <d|i|id> <t> <m KiB> <p> <taglen> <pw hex> <salt hex> [secret hex] [ad hex]"
cmd_argon2:
    push rbx
    push r12
    push r13
    sub rsp, A_SIZE
    mov edi, 8
    call av_arg_n
    test rax, rax
    jz 8f
    mov ebx, 2
    mov edi, 2
    call av_arg_n
    cmp rdx, 2
    je 1f
    mov ebx, 0
    cmp byte ptr [rax], 'd'
    je 1f
    mov ebx, 1
1:  mov [rsp + A_TYPE], rbx
    mov r12d, 3
2:  mov edi, r12d
    call av_arg_n
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    lea rcx, [r12 - 3]
    mov [rsp + A_T + rcx*8], rax      # t, m, p, taglen are consecutive
    inc r12d
    cmp r12d, 7
    jb 2b
    mov r12d, 7
3:  mov edi, r12d
    call hex_slot
    inc r12d
    cmp r12d, 11
    jb 3b
    mov rdi, [rsp + A_TAGL]
    call av_alloc
    mov [rsp + A_OUT], rax
    mov rdi, rsp
    call av_argon2
    test eax, eax
    jnz 8f
    mov rbx, [rsp + A_TAGL]
    lea rdi, [rbx*2]
    call av_alloc
    mov r13, rax
    mov rdi, [rsp + A_OUT]
    mov rsi, rbx
    mov rdx, r13
    call av_hex
    mov rdi, r13
    lea rsi, [rbx*2]
    call av_print
    cstr rdi, "\n"
    call av_print_cstr
    xor eax, eax
    jmp 9f
8:  cstr rdi, "  Invalid arguments. Run `list`.\n"
    call av_eprint_cstr
    mov eax, 1
9:  add rsp, A_SIZE
    pop r13
    pop r12
    pop rbx
    ret
# argv[7..10] -> pwd, salt, key, ad slots of the params at caller's rsp + 8
hex_slot:
    push rbx
    mov ebx, edi
    call unhex_arg
    lea ecx, [rbx - 7]
    shl ecx, 4
    mov [rsp + 16 + rcx], rax
    mov [rsp + 24 + rcx], rdx
    pop rbx
    ret
