# ============================================================================
#  crypt.s - base64, APP_KEY, AES-256-CBC + HMAC encryption (Laravel's
#            Crypt::encryptString payload format) and signed URLs
# ============================================================================
.include "asmvel.inc"

.bss
.balign 16
enc_keys:   .skip 240
dec_keys:   .skip 240
app_key:    .skip 32

.data
.balign 8
app_key_ok: .quad 0
aesni_ok:   .quad 0

.section .rodata
b64_std: .ascii "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
b64_url: .ascii "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

.text
# ============================================================== base64 =====
# av_b64_encode(rdi = p, rsi = len, edx = 0 standard+padding | 1 URL-safe, no
# padding) -> (rax,rdx) NUL-terminated arena string
.globl av_b64_encode
av_b64_encode:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r15d, edx
    lea rax, [r12 + 2]
    xor edx, edx
    mov ecx, 3
    div rcx
    lea rdi, [rax*4 + 1]
    call av_alloc
    mov r13, rax
    mov r14, rax
    lea r8, [rip + b64_std]
    test r15d, r15d
    jz 1f
    lea r8, [rip + b64_url]
1:  cmp r12, 3
    jb 3f
    movzx eax, byte ptr [rbx]
    shl eax, 16
    movzx ecx, byte ptr [rbx + 1]
    shl ecx, 8
    or eax, ecx
    movzx ecx, byte ptr [rbx + 2]
    or eax, ecx
    mov ecx, eax
    shr ecx, 18
    and ecx, 63
    mov cl, [r8 + rcx]
    mov [r14], cl
    mov ecx, eax
    shr ecx, 12
    and ecx, 63
    mov cl, [r8 + rcx]
    mov [r14 + 1], cl
    mov ecx, eax
    shr ecx, 6
    and ecx, 63
    mov cl, [r8 + rcx]
    mov [r14 + 2], cl
    mov ecx, eax
    and ecx, 63
    mov cl, [r8 + rcx]
    mov [r14 + 3], cl
    add r14, 4
    add rbx, 3
    sub r12, 3
    jmp 1b
3:  test r12, r12
    jz 9f
    movzx eax, byte ptr [rbx]
    shl eax, 16
    cmp r12, 2
    jb 4f
    movzx ecx, byte ptr [rbx + 1]
    shl ecx, 8
    or eax, ecx
4:  mov ecx, eax
    shr ecx, 18
    and ecx, 63
    mov cl, [r8 + rcx]
    mov [r14], cl
    mov ecx, eax
    shr ecx, 12
    and ecx, 63
    mov cl, [r8 + rcx]
    mov [r14 + 1], cl
    add r14, 2
    cmp r12, 2
    jb 5f
    mov ecx, eax
    shr ecx, 6
    and ecx, 63
    mov cl, [r8 + rcx]
    mov [r14], cl
    inc r14
    test r15d, r15d
    jnz 9f
    mov byte ptr [r14], '='
    inc r14
    jmp 9f
5:  test r15d, r15d
    jnz 9f
    mov word ptr [r14], 0x3d3d
    add r14, 2
9:  mov byte ptr [r14], 0
    mov rax, r13
    mov rdx, r14
    sub rdx, r13
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_b64_decode(rdi = p, rsi = len) -> (rax,rdx) arena bytes (NUL-terminated),
# or (0,0) if invalid. Accepts both alphabets, padding optional.
.globl av_b64_decode
av_b64_decode:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
1:  test r12, r12                     # drop trailing '='
    jz 2f
    cmp byte ptr [rbx + r12 - 1], '='
    jne 2f
    dec r12
    jmp 1b
2:  mov rax, r12
    and eax, 3
    cmp eax, 1
    je 8f
    lea rdi, [r12 + 4]
    call av_alloc
    mov r13, rax
    mov r14, rax
    lea r12, [rbx + r12]              # end
    xor r15d, r15d                    # accumulator
    xor r9d, r9d                      # bits
3:  cmp rbx, r12
    jae 7f
    movzx eax, byte ptr [rbx]
    inc rbx
    lea ecx, [rax - 'A']
    cmp ecx, 25
    jbe 5f
    lea ecx, [rax - 'a']
    cmp ecx, 25
    ja 4f
    add ecx, 26
    jmp 5f
4:  lea ecx, [rax - '0']
    cmp ecx, 9
    ja 41f
    add ecx, 52
    jmp 5f
41: mov ecx, 62
    cmp al, '+'
    je 5f
    cmp al, '-'
    je 5f
    mov ecx, 63
    cmp al, '/'
    je 5f
    cmp al, '_'
    je 5f
    jmp 8f
5:  shl r15d, 6
    or r15d, ecx
    add r9d, 6
    cmp r9d, 8
    jb 3b
    sub r9d, 8
    mov eax, r15d
    mov ecx, r9d
    shr eax, cl
    mov [r14], al
    inc r14
    jmp 3b
7:  mov byte ptr [r14], 0
    mov rax, r13
    mov rdx, r14
    sub rdx, r13
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ============================================================= APP_KEY =====
# rax = pointer to the 32-byte application key (panics when missing)
.globl av_app_key
av_app_key:
    cmp qword ptr [rip + app_key_ok], 0
    je 1f
    lea rax, [rip + app_key]
    ret
1:  push rbx
    push r12
    sub rsp, 8
    cstr rdi, "APP_KEY"
    call av_env
    test rax, rax
    jz 8f
    mov rbx, rax
    mov r12, rdx
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "base64:"
    call av_starts_with
    test eax, eax
    jz 2f
    lea rdi, [rbx + 7]
    lea rsi, [r12 - 7]
    call av_b64_decode
    mov rbx, rax
    mov r12, rdx
2:  cmp r12, 32
    jne 7f
    lea rdi, [rip + app_key]
    mov rsi, rbx
    mov ecx, 32
    rep movsb
    mov qword ptr [rip + app_key_ok], 1
    lea rax, [rip + app_key]
    add rsp, 8
    pop r12
    pop rbx
    ret
7:  cstr rdi, "APP_KEY must be 32 bytes (run: ./artisan key:generate)"
    jmp av_panic
8:  cstr rdi, "No application encryption key has been specified (run: ./artisan key:generate)"
    jmp av_panic

# rax = new "base64:..." key string (arena)
.globl av_generate_key
av_generate_key:
    push rbx
    sub rsp, 32
    mov rdi, rsp
    mov esi, 32
    call av_random
    mov rdi, rsp
    mov esi, 32
    xor edx, edx
    call av_b64_encode
    mov rbx, rax
    call av_sb_reset
    cstr rdi, "base64:"
    call av_sb_cstr
    mov rdi, rbx
    call av_sb_cstr
    call av_sb_finish
    add rsp, 32
    pop rbx
    ret

# ========================================================= AES-256 (NI) ====
check_aesni:
    cmp qword ptr [rip + aesni_ok], 0
    jne 1f
    push rbx
    mov eax, 1
    cpuid
    pop rbx
    bt ecx, 25
    jnc 2f
    mov qword ptr [rip + aesni_ok], 1
1:  ret
2:  cstr rdi, "this CPU has no AES-NI (required for encryption)"
    jmp av_panic

# xmm1 = previous even key, xmm2 = keygenassist -> xmm1 = next even key
key_256a:
    pshufd xmm2, xmm2, 0xff
    movdqa xmm4, xmm1
    pslldq xmm4, 4
    pxor xmm1, xmm4
    pslldq xmm4, 4
    pxor xmm1, xmm4
    pslldq xmm4, 4
    pxor xmm1, xmm4
    pxor xmm1, xmm2
    ret
# xmm3 = previous odd key, xmm2 = keygenassist(xmm1, 0) -> xmm3 = next odd key
key_256b:
    pshufd xmm2, xmm2, 0xaa
    movdqa xmm4, xmm3
    pslldq xmm4, 4
    pxor xmm3, xmm4
    pslldq xmm4, 4
    pxor xmm3, xmm4
    pslldq xmm4, 4
    pxor xmm3, xmm4
    pxor xmm3, xmm2
    ret

.macro aes_round_pair off, rcon
    aeskeygenassist xmm2, xmm3, \rcon
    call key_256a
    movdqa [rsi + \off], xmm1
    aeskeygenassist xmm2, xmm1, 0
    call key_256b
    movdqa [rsi + \off + 16], xmm3
.endm

# expand the 32-byte key rdi into enc_keys and dec_keys
aes256_setup:
    sub rsp, 8
    call check_aesni
    lea rsi, [rip + enc_keys]
    movdqu xmm1, [rdi]
    movdqu xmm3, [rdi + 16]
    movdqa [rsi], xmm1
    movdqa [rsi + 16], xmm3
    aes_round_pair 32, 0x01
    aes_round_pair 64, 0x02
    aes_round_pair 96, 0x04
    aes_round_pair 128, 0x08
    aes_round_pair 160, 0x10
    aes_round_pair 192, 0x20
    aeskeygenassist xmm2, xmm3, 0x40
    call key_256a
    movdqa [rsi + 224], xmm1
    # decryption schedule: reversed, middle keys through aesimc
    lea rdi, [rip + dec_keys]
    movdqa xmm0, [rsi + 224]
    movdqa [rdi], xmm0
    mov ecx, 1
1:  mov eax, 14
    sub eax, ecx
    shl eax, 4
    aesimc xmm0, [rsi + rax]
    mov eax, ecx
    shl eax, 4
    movdqa [rdi + rax], xmm0
    inc ecx
    cmp ecx, 14
    jb 1b
    movdqa xmm0, [rsi]
    movdqa [rdi + 224], xmm0
    add rsp, 8
    ret

# CBC encrypt rcx bytes (multiple of 16) at rdx in place, iv at rsi
aes256_cbc_encrypt:
    lea r8, [rip + enc_keys]
    movdqu xmm1, [rsi]                # chaining value
1:  test rcx, rcx
    jz 9f
    movdqu xmm0, [rdx]
    pxor xmm0, xmm1
    pxor xmm0, [r8]
    aesenc xmm0, [r8 + 16]
    aesenc xmm0, [r8 + 32]
    aesenc xmm0, [r8 + 48]
    aesenc xmm0, [r8 + 64]
    aesenc xmm0, [r8 + 80]
    aesenc xmm0, [r8 + 96]
    aesenc xmm0, [r8 + 112]
    aesenc xmm0, [r8 + 128]
    aesenc xmm0, [r8 + 144]
    aesenc xmm0, [r8 + 160]
    aesenc xmm0, [r8 + 176]
    aesenc xmm0, [r8 + 192]
    aesenc xmm0, [r8 + 208]
    aesenclast xmm0, [r8 + 224]
    movdqu [rdx], xmm0
    movdqa xmm1, xmm0
    add rdx, 16
    sub rcx, 16
    jmp 1b
9:  ret

# CBC decrypt rcx bytes (multiple of 16) at rdx in place, iv at rsi
aes256_cbc_decrypt:
    lea r8, [rip + dec_keys]
    movdqu xmm1, [rsi]
1:  test rcx, rcx
    jz 9f
    movdqu xmm0, [rdx]
    movdqa xmm5, xmm0                 # next chaining value
    pxor xmm0, [r8]
    aesdec xmm0, [r8 + 16]
    aesdec xmm0, [r8 + 32]
    aesdec xmm0, [r8 + 48]
    aesdec xmm0, [r8 + 64]
    aesdec xmm0, [r8 + 80]
    aesdec xmm0, [r8 + 96]
    aesdec xmm0, [r8 + 112]
    aesdec xmm0, [r8 + 128]
    aesdec xmm0, [r8 + 144]
    aesdec xmm0, [r8 + 160]
    aesdec xmm0, [r8 + 176]
    aesdec xmm0, [r8 + 192]
    aesdec xmm0, [r8 + 208]
    aesdeclast xmm0, [r8 + 224]
    pxor xmm0, xmm1
    movdqu [rdx], xmm0
    movdqa xmm1, xmm5
    add rdx, 16
    sub rcx, 16
    jmp 1b
9:  ret

# copy (rsi, rdx) to cursor rdi -> rax = new cursor
cat_mem:
    mov rcx, rdx
    rep movsb
    mov rax, rdi
    ret

# hex MAC of (iv_b64 || value_b64) into out[64]
# mac_hex(rdi = iv b64, rsi = len, rdx = value b64, rcx = len, r8 = out[64])
mac_hex:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8
    lea rdi, [r12 + r14 + 1]
    call av_alloc
    mov rdi, rax
    mov [rsp], rax
    mov rsi, rbx
    mov rdx, r12
    call cat_mem
    mov rdi, rax
    mov rsi, r13
    mov rdx, r14
    call cat_mem
    call av_app_key
    mov rdi, rax
    mov esi, 32
    mov rdx, [rsp]
    lea rcx, [r12 + r14]
    lea r8, [rsp + 8]
    call av_hmac_sha256
    lea rdi, [rsp + 8]
    mov esi, 32
    mov rdx, r15
    call av_hex
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ============================================================ encrypt ======
# av_encrypt(rdi = p, rsi = len) -> (rax,rdx) Laravel encryptString payload
.globl av_encrypt
av_encrypt:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 136                      # iv[16] @0 | mac hex[64] @16 | ptrs @80
    mov rbx, rdi
    mov r12, rsi
    call av_app_key
    mov rdi, rax
    call aes256_setup
    mov rdi, rsp
    mov esi, 16
    call av_random
    # PKCS#7 pad into an arena buffer
    mov r13, r12
    and r13, -16
    add r13, 16                       # padded length
    mov rdi, r13
    call av_alloc
    mov r14, rax
    mov rdi, r14
    mov rsi, rbx
    mov rcx, r12
    rep movsb
    mov rcx, r13
    sub rcx, r12                      # pad byte value = count
    mov al, cl
    rep stosb
    mov rsi, rsp
    mov rdx, r14
    mov rcx, r13
    call aes256_cbc_encrypt
    # base64 parts
    mov rdi, rsp
    mov esi, 16
    xor edx, edx
    call av_b64_encode
    mov [rsp + 80], rax               # iv b64
    mov [rsp + 88], rdx
    mov rdi, r14
    mov rsi, r13
    xor edx, edx
    call av_b64_encode
    mov [rsp + 96], rax               # value b64
    mov [rsp + 104], rdx
    mov rdi, [rsp + 80]
    mov rsi, [rsp + 88]
    mov rdx, [rsp + 96]
    mov rcx, [rsp + 104]
    lea r8, [rsp + 16]
    call mac_hex
    # {"iv":"..","value":"..","mac":"..","tag":""}
    mov rdi, [rsp + 88]
    add rdi, [rsp + 104]
    add rdi, 128
    call av_alloc
    mov rbp, rax
    mov rdi, rax
    strlit rsi, rdx, "{\"iv\":\""
    call cat_mem
    mov rdi, rax
    mov rsi, [rsp + 80]
    mov rdx, [rsp + 88]
    call cat_mem
    mov rdi, rax
    strlit rsi, rdx, "\",\"value\":\""
    call cat_mem
    mov rdi, rax
    mov rsi, [rsp + 96]
    mov rdx, [rsp + 104]
    call cat_mem
    mov rdi, rax
    strlit rsi, rdx, "\",\"mac\":\""
    call cat_mem
    mov rdi, rax
    lea rsi, [rsp + 16]
    mov edx, 64
    call cat_mem
    mov rdi, rax
    strlit rsi, rdx, "\",\"tag\":\"\"}"
    call cat_mem
    mov rsi, rax
    sub rsi, rbp
    mov rdi, rbp
    xor edx, edx
    call av_b64_encode
    add rsp, 136
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_decrypt(rdi = payload, rsi = len) -> (rax,rdx) plaintext, (0,0) if the
# payload is malformed or the MAC does not match
.globl av_decrypt
av_decrypt:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 136                      # mac hex @0 | iv b64 @64 | value b64 @80 | raw @96
    call av_b64_decode
    test rax, rax
    jz 8f
    mov [rsp + 96], rax
    mov [rsp + 104], rdx
    cmp byte ptr [rax], '{'           # one JSON object, nothing after it
    jne 8f                            # (json_decode rejects trailing bytes)
1:  test rdx, rdx
    jz 8f
    movzx ecx, byte ptr [rax + rdx - 1]
    cmp ecx, ' '
    je 2f
    cmp ecx, 10
    je 2f
    cmp ecx, 13
    je 2f
    cmp ecx, 9
    jne 3f
2:  dec rdx
    jmp 1b
3:  cmp ecx, '}'
    jne 8f
    mov rdi, rax
    mov rsi, [rsp + 104]
    strlit rdx, rcx, "iv"
    call av_json_get
    test rax, rax
    jz 8f
    mov [rsp + 64], rax
    mov [rsp + 72], rdx
    mov rdi, [rsp + 96]
    mov rsi, [rsp + 104]
    strlit rdx, rcx, "value"
    call av_json_get
    test rax, rax
    jz 8f
    mov [rsp + 80], rax
    mov [rsp + 88], rdx
    mov rdi, [rsp + 96]
    mov rsi, [rsp + 104]
    strlit rdx, rcx, "mac"
    call av_json_get
    cmp rdx, 64
    jne 8f
    mov rbx, rax                      # provided mac
    mov rdi, [rsp + 64]
    mov rsi, [rsp + 72]
    mov rdx, [rsp + 80]
    mov rcx, [rsp + 88]
    mov r8, rsp
    call mac_hex
    mov rdi, rsp
    mov rsi, rbx
    mov edx, 64
    call av_memeq_ct
    test eax, eax
    jz 8f
    mov rdi, [rsp + 64]
    mov rsi, [rsp + 72]
    call av_b64_decode
    cmp rdx, 16
    jne 8f
    mov r12, rax                      # iv
    mov rdi, [rsp + 80]
    mov rsi, [rsp + 88]
    call av_b64_decode
    test rdx, rdx
    jz 8f
    test rdx, 15
    jnz 8f
    mov r13, rax                      # ciphertext (decrypted in place)
    mov r14, rdx
    call av_app_key
    mov rdi, rax
    call aes256_setup
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call aes256_cbc_decrypt
    movzx eax, byte ptr [r13 + r14 - 1]
    test eax, eax
    jz 8f
    cmp eax, 16
    ja 8f
    mov rcx, rax
    lea rdx, [r13 + r14]
1:  dec rdx
    cmp [rdx], al
    jne 8f
    dec rcx
    jnz 1b
    sub r14, rax
    mov byte ptr [r13 + r14], 0
    mov rax, r13
    mov rdx, r14
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  add rsp, 136
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ========================================================== signed URLs ====
# (rax,rdx) = hex HMAC-SHA256(APP_KEY, (rdi,rsi))
.globl av_hmac_hex
av_hmac_hex:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    call av_app_key
    mov rdi, rax
    mov esi, 32
    mov rdx, rbx
    mov rcx, r12
    mov r8, rsp
    call av_hmac_sha256
    mov edi, 65
    call av_alloc
    mov r13, rax
    mov rdi, rsp
    mov esi, 32
    mov rdx, r13
    call av_hex
    mov byte ptr [r13 + 64], 0
    mov rax, r13
    mov edx, 64
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

# av_signed_url(rdi = url p, rsi = len, rdx = lifetime seconds (0 = forever))
# -> (rax,rdx) "url?expires=T&signature=HEX"  (relative URL signature)
.globl av_signed_url
av_signed_url:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call av_sb_reset
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    test r13, r13
    jz 2f
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, "?"
    call av_find
    mov dil, '?'
    test rax, rax
    js 1f
    mov dil, '&'
1:  call av_sb_char
    cstr rdi, "expires="
    call av_sb_cstr
    call av_now
    lea rdi, [rax + r13]
    call av_sb_int
2:  call av_sb_finish
    mov r14, rax
    mov r15, rdx
    mov rdi, rax
    mov rsi, rdx
    call av_hmac_hex
    mov rbx, rax
    call av_sb_reset
    mov rdi, r14
    mov rsi, r15
    call av_sb_mem
    mov rdi, r14
    mov rsi, r15
    strlit rdx, rcx, "?"
    call av_find
    mov dil, '?'
    test rax, rax
    js 3f
    mov dil, '&'
3:  call av_sb_char
    cstr rdi, "signature="
    call av_sb_cstr
    mov rdi, rbx
    mov esi, 64
    call av_sb_mem
    call av_sb_finish
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = 1 if the current request carries a valid (unexpired) signature
.globl av_has_valid_signature
av_has_valid_signature:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 24
    cstr rdi, "signature"
    call av_query
    cmp rdx, 64
    jne 8f
    mov rbp, rax                      # provided signature
    cstr rdi, "expires"
    call av_query
    test rax, rax
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test edx, edx
    jz 8f
    mov rbx, rax
    call av_now
    cmp rax, rbx
    jg 8f
1:  # rebuild path?query without the signature parameter
    call av_sb_reset
    call av_path
    mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
    call av_query_string
    mov rbx, rax                      # cursor
    lea r12, [rax + rdx]              # end
    xor r13d, r13d                    # params written
2:  cmp rbx, r12
    jae 6f
    mov r14, rbx
3:  cmp r14, r12
    jae 4f
    cmp byte ptr [r14], '&'
    je 4f
    inc r14
    jmp 3b
4:  mov rdi, rbx
    mov rsi, r14
    sub rsi, rbx
    cstr rdx, "signature="
    call av_starts_with
    test eax, eax
    jnz 5f
    cmp r14, rbx
    je 5f
    mov dil, '?'
    test r13, r13
    jz 41f
    mov dil, '&'
41: call av_sb_char
    mov rdi, rbx
    mov rsi, r14
    sub rsi, rbx
    call av_sb_mem
    inc r13
5:  lea rbx, [r14 + 1]
    jmp 2b
6:  call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_hmac_hex
    mov rdi, rax
    mov rsi, rbp
    mov edx, 64
    call av_memeq_ct
    jmp 9f
8:  xor eax, eax
9:  add rsp, 24
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# `signed` middleware: 403 "Invalid signature." unless the URL is signed
.globl av_mw_signed
av_mw_signed:
    push rbx
    mov rbx, rdi
    call av_has_valid_signature
    test eax, eax
    jz 1f
    mov rax, rbx
    pop rbx
    jmp rax
1:  mov edi, 403
    cstr rsi, "Invalid signature."
    call av_abort_msg
    pop rbx
    ret
