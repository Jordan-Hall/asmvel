# ============================================================================
#  crypto.s - SHA-256, HMAC-SHA256, PBKDF2-HMAC-SHA256, password hashing
# ============================================================================
.include "asmvel.inc"

.equ PBKDF2_ITERATIONS, 600000     # OWASP 2023 guidance for PBKDF2-HMAC-SHA256

.section .rodata
.balign 16
K256:
    .long 0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5
    .long 0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174
    .long 0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da
    .long 0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967
    .long 0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85
    .long 0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070
    .long 0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3
    .long 0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2
H256:
    .long 0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19
hash_prefix: .asciz "pbkdf2_sha256$"
hash_current: .asciz "pbkdf2_sha256$600000$"
.balign 16
bswap_mask:  .octa 0x0c0d0e0f08090a0b0405060700010203

.bss
sha_mode:    .skip 8             # 0 = not probed, 1 = portable, 2 = SHA-NI

.text
# compress one 64-byte block rsi into state rdi (8 x u32)
sha256_compress:
    cmp qword ptr [rip + sha_mode], 2
    je sha256_compress_ni
    cmp qword ptr [rip + sha_mode], 1
    je sha256_compress_sw
    # probe once: CPUID.(EAX=7,ECX=0):EBX[29] = SHA extensions
    push rdi
    push rsi
    push rbx
    mov qword ptr [rip + sha_mode], 1
    mov eax, 7
    xor ecx, ecx
    cpuid
    bt ebx, 29
    jnc 1f
    cstr rdi, "ASMVEL_NO_SHANI"          # force the portable path (for testing)
    call av_env
    test rax, rax
    jnz 1f
    mov qword ptr [rip + sha_mode], 2
1:  pop rbx
    pop rsi
    pop rdi
    jmp sha256_compress

# rax = 1 when the SHA-NI path is in use
.globl av_sha256_uses_ni
av_sha256_uses_ni:
    sub rsp, 72
    mov rdi, rsp
    lea rsi, [rsp + 32]
    call sha256_compress
    xor eax, eax
    cmp qword ptr [rip + sha_mode], 2
    sete al
    add rsp, 72
    ret

# Intel SHA extensions (same algorithm as the Linux kernel's sha256_ni_asm.S)
.macro sha_4rounds i, m0, m1, m2, m3
.if \i < 16
    movdqu \m0, [rsi + \i * 4]
    pshufb \m0, xmm8
.endif
    movdqa xmm0, [rax + \i * 4]
    paddd xmm0, \m0
    sha256rnds2 xmm2, xmm1
.if \i >= 12 && \i < 60
    movdqa xmm7, \m0
    palignr xmm7, \m3, 4
    paddd \m1, xmm7
    sha256msg2 \m1, \m0
.endif
    punpckhqdq xmm0, xmm0
    sha256rnds2 xmm1, xmm2
.if \i >= 4 && \i < 52
    sha256msg1 \m3, \m0
.endif
.endm

sha256_compress_ni:
    movdqu xmm1, [rdi]
    movdqu xmm2, [rdi + 16]
    pshufd xmm1, xmm1, 0xB1           # CDAB
    pshufd xmm2, xmm2, 0x1B           # EFGH
    movdqa xmm7, xmm1
    palignr xmm1, xmm2, 8             # ABEF
    pblendw xmm2, xmm7, 0xF0          # CDGH
    movdqa xmm8, [rip + bswap_mask]
    lea rax, [rip + K256]
    movdqa xmm9, xmm1
    movdqa xmm10, xmm2
.irp i, 0, 16, 32, 48
    sha_4rounds (\i + 0),  xmm3, xmm4, xmm5, xmm6
    sha_4rounds (\i + 4),  xmm4, xmm5, xmm6, xmm3
    sha_4rounds (\i + 8),  xmm5, xmm6, xmm3, xmm4
    sha_4rounds (\i + 12), xmm6, xmm3, xmm4, xmm5
.endr
    paddd xmm1, xmm9
    paddd xmm2, xmm10
    pshufd xmm1, xmm1, 0x1B           # FEBA
    pshufd xmm2, xmm2, 0xB1           # DCHG
    movdqa xmm7, xmm1
    pblendw xmm1, xmm2, 0xF0          # DCBA
    palignr xmm2, xmm7, 8             # HGFE
    movdqu [rdi], xmm1
    movdqu [rdi + 16], xmm2
    ret

sha256_compress_sw:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 264
    xor ecx, ecx
1:  mov eax, [rsi + rcx*4]
    bswap eax
    mov [rsp + rcx*4], eax
    inc ecx
    cmp ecx, 16
    jb 1b
2:  mov eax, [rsp + rcx*4 - 60]
    mov edx, eax
    ror edx, 7
    mov ebx, eax
    ror ebx, 18
    xor edx, ebx
    shr eax, 3
    xor edx, eax
    mov eax, [rsp + rcx*4 - 8]
    mov ebx, eax
    ror ebx, 17
    mov ebp, eax
    ror ebp, 19
    xor ebx, ebp
    shr eax, 10
    xor ebx, eax
    add edx, ebx
    add edx, [rsp + rcx*4 - 64]
    add edx, [rsp + rcx*4 - 28]
    mov [rsp + rcx*4], edx
    inc ecx
    cmp ecx, 64
    jb 2b
    mov r8d,  [rdi]
    mov r9d,  [rdi + 4]
    mov r10d, [rdi + 8]
    mov r11d, [rdi + 12]
    mov r12d, [rdi + 16]
    mov r13d, [rdi + 20]
    mov r14d, [rdi + 24]
    mov r15d, [rdi + 28]
    xor esi, esi
3:  mov eax, r12d
    ror eax, 6
    mov ebx, r12d
    ror ebx, 11
    xor eax, ebx
    mov ebx, r12d
    ror ebx, 25
    xor eax, ebx                      # S1
    mov ebx, r12d
    and ebx, r13d
    mov ecx, r12d
    not ecx
    and ecx, r14d
    xor ebx, ecx                      # ch
    add eax, ebx
    add eax, r15d
    lea rcx, [rip + K256]
    add eax, [rcx + rsi*4]
    add eax, [rsp + rsi*4]            # t1
    mov ebx, r8d
    ror ebx, 2
    mov ecx, r8d
    ror ecx, 13
    xor ebx, ecx
    mov ecx, r8d
    ror ecx, 22
    xor ebx, ecx                      # S0
    mov ecx, r8d
    and ecx, r9d
    mov edx, r8d
    and edx, r10d
    xor ecx, edx
    mov edx, r9d
    and edx, r10d
    xor ecx, edx                      # maj
    add ebx, ecx                      # t2
    mov r15d, r14d
    mov r14d, r13d
    mov r13d, r12d
    lea r12d, [r11 + rax]
    mov r11d, r10d
    mov r10d, r9d
    mov r9d, r8d
    lea r8d, [rax + rbx]
    inc esi
    cmp esi, 64
    jb 3b
    add [rdi], r8d
    add [rdi + 4], r9d
    add [rdi + 8], r10d
    add [rdi + 12], r11d
    add [rdi + 16], r12d
    add [rdi + 20], r13d
    add [rdi + 24], r14d
    add [rdi + 28], r15d
    add rsp, 264
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

# av_sha256(rdi = data, rsi = len, rdx = out[32])
.globl av_sha256
av_sha256:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 176                      # state(32) + tail(128) + pad
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rsi                      # original length
    lea rsi, [rip + H256]
    mov rdi, rsp
    mov ecx, 32
    rep movsb
1:  cmp r12, 64
    jb 2f
    mov rdi, rsp
    mov rsi, rbx
    call sha256_compress
    add rbx, 64
    sub r12, 64
    jmp 1b
2:  lea rdi, [rsp + 32]               # zero tail
    xor eax, eax
    mov ecx, 128
    rep stosb
    lea rdi, [rsp + 32]
    mov rsi, rbx
    mov rcx, r12
    rep movsb
    mov byte ptr [rsp + 32 + r12], 0x80
    mov r15d, 64
    cmp r12, 56
    jb 3f
    mov r15d, 128
3:  mov rax, r14
    shl rax, 3
    bswap rax
    mov [rsp + 32 + r15 - 8], rax
    mov rdi, rsp
    lea rsi, [rsp + 32]
    call sha256_compress
    cmp r15d, 128
    jne 4f
    mov rdi, rsp
    lea rsi, [rsp + 96]
    call sha256_compress
4:  xor ecx, ecx
5:  mov eax, [rsp + rcx*4]
    bswap eax
    mov [r13 + rcx*4], eax
    inc ecx
    cmp ecx, 8
    jb 5b
    add rsp, 176
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = 64-char hex SHA-256 of (rdi,rsi) in the arena, rdx = 64
.globl av_sha256_hex
av_sha256_hex:
    push rbx
    sub rsp, 32
    mov rdx, rsp
    call av_sha256
    mov edi, 65
    call av_alloc
    mov rbx, rax
    mov rdi, rsp
    mov esi, 32
    mov rdx, rbx
    call av_hex
    mov byte ptr [rbx + 64], 0
    mov rax, rbx
    mov edx, 64
    add rsp, 32
    pop rbx
    ret

# av_hmac_sha256(rdi = key, rsi = keylen, rdx = msg, rcx = msglen, r8 = out[32])
# (messages over 192 bytes are hashed from an arena copy)
.globl av_hmac_sha256
av_hmac_sha256:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 352                      # k0[64] | buf[64+192] | inner[32]
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8
    mov rdi, rsp                      # k0 = 0
    xor eax, eax
    mov ecx, 64
    rep stosb
    cmp r12, 64
    jbe 1f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, rsp
    call av_sha256
    jmp 2f
1:  mov rdi, rsp
    mov rsi, rbx
    mov rcx, r12
    rep movsb
2:  # inner = sha256((k0 ^ ipad) || msg)
    cmp r14, 192
    ja 20f
    xor ecx, ecx
3:  mov al, [rsp + rcx]
    xor al, 0x36
    mov [rsp + 64 + rcx], al
    inc ecx
    cmp ecx, 64
    jb 3b
    lea rdi, [rsp + 128]
    mov rsi, r13
    mov rcx, r14
    rep movsb
    lea rdi, [rsp + 64]
    lea rsi, [r14 + 64]
    lea rdx, [rsp + 320]
    call av_sha256
21: # outer = sha256((k0 ^ opad) || inner)
    xor ecx, ecx
4:  mov al, [rsp + rcx]
    xor al, 0x5c
    mov [rsp + 64 + rcx], al
    inc ecx
    cmp ecx, 64
    jb 4b
    lea rdi, [rsp + 128]
    lea rsi, [rsp + 320]
    mov ecx, 32
    rep movsb
    lea rdi, [rsp + 64]
    mov esi, 96
    mov rdx, r15
    call av_sha256
    add rsp, 352
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
20: lea rdi, [r14 + 64]              # long message: arena buffer
    call av_alloc
    mov rbx, rax
    xor ecx, ecx
22: mov al, [rsp + rcx]
    xor al, 0x36
    mov [rbx + rcx], al
    inc ecx
    cmp ecx, 64
    jb 22b
    lea rdi, [rbx + 64]
    mov rsi, r13
    mov rcx, r14
    rep movsb
    mov rdi, rbx
    lea rsi, [r14 + 64]
    lea rdx, [rsp + 320]
    call av_sha256
    jmp 21b

# HMAC key schedule: istate/ostate = SHA-256 state after (k0^ipad) / (k0^opad)
# hmac_states(rdi = key, rsi = len, rdx = istate[32], rcx = ostate[32])
hmac_states:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 136                      # k0[64] | block[64]
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov rdi, rsp
    xor eax, eax
    mov ecx, 64
    rep stosb
    cmp r12, 64
    jbe 1f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, rsp
    call av_sha256
    jmp 2f
1:  mov rdi, rsp
    mov rsi, rbx
    mov rcx, r12
    rep movsb
2:  mov rbx, 0x3636363636363636
    mov rdi, r13
    call 3f
    mov rbx, 0x5c5c5c5c5c5c5c5c
    mov rdi, r14
    call 3f
    add rsp, 136
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
3:  # state rdi = H0 ; compress(k0 ^ pad rbx)      (stack: +8 for this call)
    xor ecx, ecx
4:  mov rax, [rsp + 8 + rcx]
    xor rax, rbx
    mov [rsp + 72 + rcx], rax
    add ecx, 8
    cmp ecx, 64
    jb 4b
    push rdi
    lea rsi, [rip + H256]
    mov ecx, 32
    rep movsb
    pop rdi
    lea rsi, [rsp + 72]
    jmp sha256_compress

# PBKDF2-HMAC-SHA256, 32-byte output
# av_pbkdf2(rdi = pw, rsi = pwlen, rdx = salt, rcx = saltlen (<= 64), r8 = iterations, r9 = out[32])
#   frame: msg[68] @0 | U @72 | T @104 | istate @136 | ostate @168 | block @200 | st @264
.globl av_pbkdf2
av_pbkdf2:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 312
    mov rbx, rdi
    mov r12, rsi
    mov r13, r8
    mov rbp, r9
    mov r14, rcx
    cmp r14, 64
    ja 9f
    mov rdi, rsp
    mov rsi, rdx
    rep movsb
    mov dword ptr [rsp + r14], 0x01000000   # INT(1) big-endian
    # U1 = HMAC(pw, salt || INT(1))
    mov rdi, rbx
    mov rsi, r12
    mov rdx, rsp
    lea rcx, [r14 + 4]
    lea r8, [rsp + 72]
    call av_hmac_sha256
    lea rdi, [rsp + 104]              # T = U1
    lea rsi, [rsp + 72]
    mov ecx, 32
    rep movsb
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rsp + 136]
    lea rcx, [rsp + 168]
    call hmac_states
    # fixed padding for a 32-byte message after one 64-byte key block (768 bits)
    lea rdi, [rsp + 232]
    xor eax, eax
    mov ecx, 32
    rep stosb
    mov byte ptr [rsp + 232], 0x80
    mov word ptr [rsp + 262], 0x0003
    lea rdi, [rsp + 200]
    lea rsi, [rsp + 72]
    mov ecx, 32
    rep movsb
    mov r15, 1
1:  cmp r15, r13
    jae 3f
    # inner: st = istate; compress(st, U || pad); block[0..32] = st (big-endian)
    lea rdi, [rsp + 264]
    lea rsi, [rsp + 136]
    mov ecx, 32
    rep movsb
    lea rdi, [rsp + 264]
    lea rsi, [rsp + 200]
    call sha256_compress
    call .Lst_to_block
    lea rdi, [rsp + 264]
    lea rsi, [rsp + 168]
    mov ecx, 32
    rep movsb
    lea rdi, [rsp + 264]
    lea rsi, [rsp + 200]
    call sha256_compress
    call .Lst_to_block                # block[0..32] = U_i, ready for the next round
    xor ecx, ecx
2:  mov rax, [rsp + 200 + rcx]
    xor [rsp + 104 + rcx], rax
    add ecx, 8
    cmp ecx, 32
    jb 2b
    inc r15
    jmp 1b
3:  mov rdi, rbp
    lea rsi, [rsp + 104]
    mov ecx, 32
    rep movsb
    add rsp, 312
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.Lst_to_block:                        # (return address on stack: +8)
    xor ecx, ecx
4:  mov eax, [rsp + 8 + 264 + rcx*4]
    bswap eax
    mov [rsp + 8 + 200 + rcx*4], eax
    inc ecx
    cmp ecx, 8
    jb 4b
    ret
9:  cstr rdi, "pbkdf2 salt too long"
    jmp av_panic

# ================================================================ Hash:: ==
# HASH_DRIVER: argon2id (default) | argon (argon2i) | bcrypt | pbkdf2
# -> eax = 0 pbkdf2, 1 argon2i, 2 argon2id, 3 bcrypt
hash_driver:
    sub rsp, 8
    cstr rdi, "HASH_DRIVER"
    call av_env
    mov ecx, 2
    test rax, rax
    jz 9f
    mov rdi, rax
    mov rsi, rdx
    push rdi
    push rsi
    cstr rdx, "pbkdf2"
    call av_streq_cstr
    pop rsi
    pop rdi
    xor ecx, ecx
    test eax, eax
    jnz 9f
    push rdi
    push rsi
    cstr rdx, "argon"
    call av_streq_cstr
    pop rsi
    pop rdi
    mov ecx, 1
    test eax, eax
    jnz 9f
    cstr rdx, "bcrypt"
    call av_streq_cstr
    mov ecx, 3
    test eax, eax
    jnz 9f
    mov ecx, 2
9:  mov eax, ecx
    add rsp, 8
    ret

# Hash::make - av_hash_password(rdi = pw, rsi = len) -> (rax, rdx) arena string
.globl av_hash_password
av_hash_password:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call hash_driver
    mov rdi, rbx
    mov rsi, r12
    add rsp, 8
    pop r12
    pop rbx
    test eax, eax
    jz pbkdf2_hash_password
    cmp eax, 3
    je av_bcrypt_hash
    mov edx, eax
    jmp av_argon2_hash

# Hash::check - rax = 1 if password (rdi,rsi) matches stored hash (rdx,rcx);
# accepts every supported format whatever HASH_DRIVER says
.globl av_verify_password
av_verify_password:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov rdi, rdx
    mov rsi, rcx
    cstr rdx, "$argon2"
    call av_starts_with
    mov [rsp], eax
    mov rdi, r13
    mov rsi, r14
    cstr rdx, "$2"
    call av_starts_with
    add eax, eax
    add eax, [rsp]                    # 1 argon2, 2 bcrypt, 0 pbkdf2
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    cmp eax, 1
    je av_argon2_verify
    cmp eax, 2
    je av_bcrypt_verify
    jmp pbkdf2_verify

# Hash::needsRehash - rax = 1 if hash (rdi,rsi) was made with another driver
# or other settings than today's
.globl av_needs_rehash
av_needs_rehash:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call hash_driver
    mov rdi, rbx
    mov rsi, r12
    test eax, eax
    jz 1f
    cmp eax, 3
    je 2f
    mov edx, eax
    call av_argon2_params_match
    jmp 9f
2:  call av_bcrypt_rounds_match
    jmp 9f
1:  lea rdx, [rip + hash_current]
    call av_starts_with
9:  xor eax, 1
    add rsp, 8
    pop r12
    pop rbx
    ret

# Hash a password: rax = "pbkdf2_sha256$<iter>$<salt>$<hex>" (arena), rdx = len
pbkdf2_hash_password:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov edi, 16
    call av_random_hex
    mov r13, rax                      # salt (32 hex chars, used as ASCII)
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, 32
    mov r8d, PBKDF2_ITERATIONS
    mov r9, rsp
    call av_pbkdf2
    mov edi, 128
    call av_alloc
    mov r14, rax
    call av_sb_reset
    lea rdi, [rip + hash_prefix]
    call av_sb_cstr
    mov edi, PBKDF2_ITERATIONS
    call av_sb_int
    mov dil, '$'
    call av_sb_char
    mov rdi, r13
    mov esi, 32
    call av_sb_mem
    mov dil, '$'
    call av_sb_char
    mov rdi, rsp
    mov esi, 32
    mov rdx, r14
    call av_hex
    mov rdi, r14
    mov esi, 64
    call av_sb_mem
    call av_sb_finish
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = 1 if password (rdi,rsi) matches PBKDF2 hash (rdx,rcx)
pbkdf2_verify:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 120
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx                      # cursor
    lea r14, [rdx + rcx]              # end
    mov rdi, r13
    mov rsi, rcx
    lea rdx, [rip + hash_prefix]
    call av_starts_with
    test eax, eax
    jz 8f
    add r13, 14
    mov rcx, r13                      # iterations
1:  cmp rcx, r14
    jae 8f
    cmp byte ptr [rcx], '$'
    je 2f
    inc rcx
    jmp 1b
2:  mov [rsp + 96], rcx
    mov rdi, r13
    mov rsi, rcx
    sub rsi, r13
    call av_atoi
    test edx, edx
    jz 8f
    test rax, rax
    jle 8f
    cmp rax, 10000000
    ja 8f
    mov r15, rax
    mov rcx, [rsp + 96]
    lea r13, [rcx + 1]                # salt
    mov rcx, r13
3:  cmp rcx, r14
    jae 8f
    cmp byte ptr [rcx], '$'
    je 4f
    inc rcx
    jmp 3b
4:  mov rbp, rcx
    sub rbp, r13                      # salt len
    cmp rbp, 64
    ja 8f
    lea rax, [rcx + 1]                # stored hex
    mov [rsp + 104], rax
    mov rdx, r14
    sub rdx, rax
    cmp rdx, 64
    jne 8f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, rbp
    mov r8, r15
    mov r9, rsp
    call av_pbkdf2
    mov rdi, rsp
    mov esi, 32
    lea rdx, [rsp + 32]
    call av_hex
    lea rdi, [rsp + 32]
    mov rsi, [rsp + 104]
    mov edx, 64
    call av_memeq_ct
    jmp 9f
8:  xor eax, eax
9:  add rsp, 120
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
