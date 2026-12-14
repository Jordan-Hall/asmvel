# ============================================================================
#  net.s - TCP client connections, DATABASE_URL parser, SHA-1, MD5, RSA-OAEP
#  Shared by MySQL, PostgreSQL, and Redis pure-assembly drivers.
# ============================================================================
.include "asmvel.inc"

.section .rodata
.balign 4
md5_k:
    .long 0xd76aa478,0xe8c7b756,0x242070db,0xc1bdceee,0xf57c0faf,0x4787c62a,0xa8304613,0xfd469501
    .long 0x698098d8,0x8b44f7af,0xffff5bb1,0x895cd7be,0x6b901122,0xfd987193,0xa679438e,0x49b40821
    .long 0xf61e2562,0xc040b340,0x265e5a51,0xe9b6c7aa,0xd62f105d,0x02441453,0xd8a1e681,0xe7d3fbc8
    .long 0x21e1cde6,0xc33707d6,0xf4d50d87,0x455a14ed,0xa9e3e905,0xfcefa3f8,0x676f02d9,0x8d2a4c8a
    .long 0xfffa3942,0x8771f681,0x6d9d6122,0xfde5380c,0xa4beea44,0x4bdecfa9,0xf6bb4b60,0xbebfbc70
    .long 0x289b7ec6,0xeaa127fa,0xd4ef3085,0x04881d05,0xd9d4d039,0xe6db99e5,0x1fa27cf8,0xc4ac5665
    .long 0xf4292244,0x432aff97,0xab9423a7,0xfc93a039,0x655b59c3,0x8f0ccc92,0xffeff47d,0x85845dd1
    .long 0x6fa87e4f,0xfe2ce6e0,0xa3014314,0x4e0811a1,0xf7537e82,0xbd3af235,0x2ad7d2bb,0xeb86d391
md5_s:
    .byte 7,12,17,22,7,12,17,22,7,12,17,22,7,12,17,22
    .byte 5,9,14,20,5,9,14,20,5,9,14,20,5,9,14,20
    .byte 4,11,16,23,4,11,16,23,4,11,16,23,4,11,16,23
    .byte 6,10,15,21,6,10,15,21,6,10,15,21,6,10,15,21

.text

# =============================================================== TCP client ==
# av_tcp_connect(rdi = host C string, rsi = port C string, rdx = timeout sec) -> rax = fd or -1
.globl av_tcp_connect
av_tcp_connect:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 96                       # [0..47] hints, [48] res, [56..71] tv, [72] one
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    test r14, r14
    jg 0f
    mov r14d, 10
0:  mov rdi, rsp
    xor eax, eax
    mov ecx, 48
    rep stosb
    mov dword ptr [rsp + 4], 0        # AF_UNSPEC
    mov dword ptr [rsp + 8], 1        # SOCK_STREAM
    mov rdi, r12
    mov rsi, r13
    mov rdx, rsp
    lea rcx, [rsp + 48]
    call getaddrinfo@PLT
    test eax, eax
    jnz .Ltc_err
    mov r15, [rsp + 48]
    mov rbx, -1
1:  test r15, r15
    jz 5f
    mov edi, [r15 + 4]                # ai_family
    mov esi, [r15 + 8]                # ai_socktype
    or esi, 0x80000                   # SOCK_CLOEXEC
    mov edx, [r15 + 12]               # ai_protocol
    mov eax, SYS_socket
    syscall
    test rax, rax
    js 4f
    mov rbx, rax
    # set SO_RCVTIMEO / SO_SNDTIMEO / TCP_NODELAY
    mov [rsp + 56], r14
    mov qword ptr [rsp + 64], 0
    mov dword ptr [rsp + 72], 1
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 1
    mov edx, 20                       # SO_RCVTIMEO
    lea r10, [rsp + 56]
    mov r8d, 16
    syscall
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 1
    mov edx, 21                       # SO_SNDTIMEO
    lea r10, [rsp + 56]
    mov r8d, 16
    syscall
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 6                        # IPPROTO_TCP
    mov edx, 1                        # TCP_NODELAY
    lea r10, [rsp + 72]
    mov r8d, 4
    syscall
    mov eax, SYS_connect
    mov rdi, rbx
    mov rsi, [r15 + 24]               # ai_addr
    mov edx, [r15 + 16]               # ai_addrlen
    syscall
    test rax, rax
    jnz 39f
    # Enable TCP_QUICKACK to eliminate delayed-ACK latency spikes on DB/RPC round-trips
    mov eax, SYS_setsockopt
    mov rdi, rbx
    mov esi, 6                        # IPPROTO_TCP
    mov edx, 12                       # TCP_QUICKACK
    lea r10, [rsp + 72]
    mov r8d, 4
    syscall
    jmp 5f
39: mov eax, SYS_close
    mov rdi, rbx
    syscall
    mov rbx, -1
4:  mov r15, [r15 + 40]               # ai_next
    jmp 1b
5:  mov rdi, [rsp + 48]
    call freeaddrinfo@PLT
    mov rax, rbx
    jmp 9f
.Ltc_err:
    mov rax, -1
9:  add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_net_write_all(rdi = fd, rsi = buf, rdx = len) -> rax = 0 ok, -1 err
.globl av_net_write_all
av_net_write_all:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
1:  test r13, r13
    jz 2f
    mov eax, SYS_sendto
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov r10d, 0x4000                  # MSG_NOSIGNAL
    xor r8d, r8d
    xor r9d, r9d
    syscall
    cmp rax, -4                       # EINTR
    je 1b
    test rax, rax
    jle 8f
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

# ========================================================== DATABASE_URL ====
# av_parse_db_url(rdi = url C string, rsi = out[6] qwords: scheme, user, pass, host, port, db)
# All fields are NUL-terminated arena strings (or empty string if absent).
# Returns eax = 1 ok, 0 invalid.
.globl av_parse_db_url
av_parse_db_url:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    # default all 6 fields to empty_cstr
    lea rax, [rip + net_empty]
    mov [r12], rax
    mov [r12 + 8], rax
    mov [r12 + 16], rax
    mov [r12 + 24], rax
    mov [r12 + 32], rax
    mov [r12 + 40], rax
    mov rdi, rbx
    call av_strlen
    mov r13, rax
    # find "://"
    mov rdi, rbx
    mov rsi, r13
    strlit rdx, rcx, "://"
    call av_find
    test rax, rax
    jle .Lpu_bad
    mov r14, rax                      # scheme len
    mov rdi, rbx
    mov rsi, r14
    call av_dup
    mov [r12], rax                    # scheme
    lea rbx, [rbx + r14 + 3]          # after "://"
    sub r13, r14
    sub r13, 3
    # strip query string '?'
    mov rdi, rbx
    mov rsi, r13
    strlit rdx, rcx, "?"
    call av_find
    test rax, rax
    js 1f
    mov r13, rax
1:  # split authority and /db
    mov rdi, rbx
    mov rsi, r13
    strlit rdx, rcx, "/"
    call av_find
    test rax, rax
    js 2f
    mov r14, rax                      # authority len
    lea rdi, [rbx + rax + 1]
    mov rsi, r13
    sub rsi, rax
    dec rsi
    call av_dup
    mov [r12 + 40], rax               # db
    mov r13, r14
2:  # authority is (rbx, r13): split optional user[:pass]@host[:port]
    # scan from right for '@' so passwords containing '@' work
    mov r14, r13
3:  test r14, r14
    jz 5f
    dec r14
    cmp byte ptr [rbx + r14], '@'
    je 4f
    jmp 3b
4:  # userinfo = (rbx, r14), hostport = (rbx + r14 + 1, r13 - r14 - 1)
    mov [rsp], r14
    mov rdi, rbx
    mov rsi, r14
    strlit rdx, rcx, ":"
    call av_find
    test rax, rax
    js 41f
    mov r15, rax
    mov rdi, rbx
    mov rsi, r15
    call av_urldecode
    mov [r12 + 8], rax                # user
    lea rdi, [rbx + r15 + 1]
    mov rsi, [rsp]
    sub rsi, r15
    dec rsi
    call av_urldecode
    mov [r12 + 16], rax               # pass
    jmp 42f
41: mov rdi, rbx
    mov rsi, [rsp]
    call av_urldecode
    mov [r12 + 8], rax                # user
42: mov r14, [rsp]
    lea rbx, [rbx + r14 + 1]
    sub r13, r14
    dec r13
5:  # hostport = (rbx, r13)
    test r13, r13
    jz .Lpu_ok
    mov rdi, rbx
    mov rsi, r13
    strlit rdx, rcx, ":"
    call av_find
    test rax, rax
    js 51f
    mov r15, rax
    mov rdi, rbx
    mov rsi, r15
    call av_dup
    mov [r12 + 24], rax               # host
    lea rdi, [rbx + r15 + 1]
    mov rsi, r13
    sub rsi, r15
    dec rsi
    call av_dup
    mov [r12 + 32], rax               # port
    jmp .Lpu_ok
51: mov rdi, rbx
    mov rsi, r13
    call av_dup
    mov [r12 + 24], rax               # host
.Lpu_ok:
    mov eax, 1
    jmp 9f
.Lpu_bad:
    xor eax, eax
9:  add rsp, 24
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

.section .rodata
net_empty: .byte 0
.text

# =================================================================== SHA-1 ==
# sha1_block(rdi = state[5] u32, rsi = block[64])
sha1_block:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 328                      # [0..319] W[80] u32
    xor ecx, ecx
1:  mov eax, [rsi + rcx*4]
    bswap eax
    mov [rsp + rcx*4], eax
    inc ecx
    cmp ecx, 16
    jb 1b
2:  mov eax, [rsp + rcx*4 - 12]       # W[i-3]
    xor eax, [rsp + rcx*4 - 32]       # W[i-8]
    xor eax, [rsp + rcx*4 - 56]       # W[i-14]
    xor eax, [rsp + rcx*4 - 64]       # W[i-16]
    rol eax, 1
    mov [rsp + rcx*4], eax
    inc ecx
    cmp ecx, 80
    jb 2b
    mov r8d,  [rdi]                   # a
    mov r9d,  [rdi + 4]               # b
    mov r10d, [rdi + 8]               # c
    mov r11d, [rdi + 12]              # d
    mov r12d, [rdi + 16]              # e
    xor ecx, ecx
3:  cmp ecx, 20
    jae 31f
    mov eax, r9d
    and eax, r10d
    mov edx, r9d
    not edx
    and edx, r11d
    or eax, edx
    mov ebp, 0x5A827999
    jmp 34f
31: cmp ecx, 40
    jae 32f
    mov eax, r9d
    xor eax, r10d
    xor eax, r11d
    mov ebp, 0x6ED9EBA1
    jmp 34f
32: cmp ecx, 60
    jae 33f
    mov eax, r9d
    and eax, r10d
    mov edx, r9d
    and edx, r11d
    or eax, edx
    mov edx, r10d
    and edx, r11d
    or eax, edx
    mov ebp, 0x8F1BBCDC
    jmp 34f
33: mov eax, r9d
    xor eax, r10d
    xor eax, r11d
    mov ebp, 0xCA62C1D6
34: mov ebx, r8d
    rol ebx, 5
    add eax, ebx
    add eax, r12d
    add eax, ebp
    add eax, [rsp + rcx*4]
    mov r12d, r11d
    mov r11d, r10d
    mov r10d, r9d
    rol r10d, 30
    mov r9d, r8d
    mov r8d, eax
    inc ecx
    cmp ecx, 80
    jb 3b
    add [rdi],      r8d
    add [rdi + 4],  r9d
    add [rdi + 8],  r10d
    add [rdi + 12], r11d
    add [rdi + 16], r12d
    add rsp, 328
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_sha1(rdi = data, rsi = len, rdx = out[20])
.globl av_sha1
av_sha1:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 96                       # [0..19] state, [24..87] block[64]
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rsi                      # total len
    mov dword ptr [rsp],      0x67452301
    mov dword ptr [rsp + 4],  0xEFCDAB89
    mov dword ptr [rsp + 8],  0x98BADCFE
    mov dword ptr [rsp + 12], 0x10325476
    mov dword ptr [rsp + 16], 0xC3D2E1F0
1:  cmp r12, 64
    jb 2f
    mov rdi, rsp
    mov rsi, rbx
    call sha1_block
    add rbx, 64
    sub r12, 64
    jmp 1b
2:  lea rdi, [rsp + 24]
    xor eax, eax
    mov ecx, 64
    rep stosb
    lea rdi, [rsp + 24]
    mov rsi, rbx
    mov rcx, r12
    rep movsb
    mov byte ptr [rsp + 24 + r12], 0x80
    cmp r12, 56
    jb 3f
    mov rdi, rsp
    lea rsi, [rsp + 24]
    call sha1_block
    lea rdi, [rsp + 24]
    xor eax, eax
    mov ecx, 64
    rep stosb
3:  mov rax, r14
    shl rax, 3
    bswap rax
    mov [rsp + 24 + 56], rax
    mov rdi, rsp
    lea rsi, [rsp + 24]
    call sha1_block
    xor ecx, ecx
4:  mov eax, [rsp + rcx*4]
    bswap eax
    mov [r13 + rcx*4], eax
    inc ecx
    cmp ecx, 5
    jb 4b
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ===================================================================== MD5 ==
# md5_block(rdi = state[4] u32, rsi = block[64])
md5_block:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    mov r8d,  [rdi]                   # A
    mov r9d,  [rdi + 4]               # B
    mov r10d, [rdi + 8]               # C
    mov r11d, [rdi + 12]              # D
    lea r14, [rip + md5_k]
    lea r15, [rip + md5_s]
    xor ecx, ecx
1:  cmp ecx, 16
    jae 11f
    mov eax, r9d
    and eax, r10d
    mov edx, r9d
    not edx
    and edx, r11d
    or eax, edx
    mov ebx, ecx
    jmp 14f
11: cmp ecx, 32
    jae 12f
    mov eax, r11d
    and eax, r9d
    mov edx, r11d
    not edx
    and edx, r10d
    or eax, edx
    lea ebx, [rcx*4 + rcx + 1]
    and ebx, 15
    jmp 14f
12: cmp ecx, 48
    jae 13f
    mov eax, r9d
    xor eax, r10d
    xor eax, r11d
    lea ebx, [rcx*2 + rcx + 5]
    and ebx, 15
    jmp 14f
13: mov eax, r11d
    not eax
    or eax, r9d
    xor eax, r10d
    imul ebx, ecx, 7
    and ebx, 15
14: add eax, r8d
    add eax, [r14 + rcx*4]
    add eax, [rsi + rbx*4]
    mov r12d, ecx
    movzx ecx, byte ptr [r15 + r12]
    rol eax, cl
    add eax, r9d
    mov r8d, r11d
    mov r11d, r10d
    mov r10d, r9d
    mov r9d, eax
    mov ecx, r12d
    inc ecx
    cmp ecx, 64
    jb 1b
    add [rdi],      r8d
    add [rdi + 4],  r9d
    add [rdi + 8],  r10d
    add [rdi + 12], r11d
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_md5(rdi = data, rsi = len, rdx = out[16])
.globl av_md5
av_md5:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 88                       # [0..15] state, [16..79] block[64]
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rsi
    mov dword ptr [rsp],      0x67452301
    mov dword ptr [rsp + 4],  0xEFCDAB89
    mov dword ptr [rsp + 8],  0x98BADCFE
    mov dword ptr [rsp + 12], 0x10325476
1:  cmp r12, 64
    jb 2f
    mov rdi, rsp
    mov rsi, rbx
    call md5_block
    add rbx, 64
    sub r12, 64
    jmp 1b
2:  lea rdi, [rsp + 16]
    xor eax, eax
    mov ecx, 64
    rep stosb
    lea rdi, [rsp + 16]
    mov rsi, rbx
    mov rcx, r12
    rep movsb
    mov byte ptr [rsp + 16 + r12], 0x80
    cmp r12, 56
    jb 3f
    mov rdi, rsp
    lea rsi, [rsp + 16]
    call md5_block
    lea rdi, [rsp + 16]
    xor eax, eax
    mov ecx, 64
    rep stosb
3:  mov rax, r14
    shl rax, 3
    mov [rsp + 16 + 56], rax
    mov rdi, rsp
    lea rsi, [rsp + 16]
    call md5_block
    mov rax, [rsp]
    mov [r13], rax
    mov rax, [rsp + 8]
    mov [r13 + 8], rax
    add rsp, 88
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ============================================= RSA-OAEP-SHA1 (MySQL 8.4) ====
# Read ASN.1 DER length at rdi -> rax = length, rdx = ptr after length bytes
der_len:
    movzx eax, byte ptr [rdi]
    inc rdi
    test eax, 0x80
    jz 2f
    and eax, 0x7f
    mov ecx, eax
    xor eax, eax
1:  test ecx, ecx
    jz 2f
    shl rax, 8
    movzx r8d, byte ptr [rdi]
    or rax, r8
    inc rdi
    dec ecx
    jmp 1b
2:  mov rdx, rdi
    ret

# MGF1-SHA1 XOR: xor out[0..rdx-1] with MGF1(seed rdi, seed_len rsi)
mgf1_xor:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                       # [0..19] hash, [24] counter, [32] out_p, [40] out_rem
    mov rbx, rdi                      # seed
    mov r12, rsi                      # seed_len
    mov [rsp + 32], rdx               # out ptr
    mov [rsp + 40], rcx               # out len
    lea rdi, [r12 + 4]
    call av_alloc
    mov r13, rax                      # seed || counter
    mov rdi, r13
    mov rsi, rbx
    mov rcx, r12
    rep movsb
    xor r14d, r14d                    # counter
1:  mov r15, [rsp + 40]
    test r15, r15
    jz 9f
    mov eax, r14d
    bswap eax
    mov [r13 + r12], eax
    mov rdi, r13
    lea rsi, [r12 + 4]
    mov rdx, rsp
    call av_sha1
    mov rcx, 20
    cmp r15, rcx
    cmovb rcx, r15
    mov rdi, [rsp + 32]
    xor edx, edx
2:  mov al, [rsp + rdx]
    xor [rdi + rdx], al
    inc rdx
    cmp rdx, rcx
    jb 2b
    add qword ptr [rsp + 32], rcx
    sub qword ptr [rsp + 40], rcx
    inc r14d
    jmp 1b
9:  add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Big-integer multiply-modulo for RSA (little-endian u64 limbs, W <= 64):
# bigint_mulmod(rdi = dst[W], rsi = a[W], rdx = b[W], rcx = mod[W], r8 = W)
# Uses schoolbook 2W-limb multiply + restoring binary reduction mod `mod`.
bigint_mulmod:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 1560                     # [0..1023] prod[128], [1024..1535] rem[64], [1536] dst, [1544] mod, [1552] W
    mov [rsp + 1536], rdi
    mov [rsp + 1544], rcx
    mov [rsp + 1552], r8
    mov r12, rsi                      # a
    mov r13, rdx                      # b
    mov r14, r8                       # W
    # zero prod[2*W] and rem[W]
    mov rdi, rsp
    xor eax, eax
    mov rcx, r14
    shl rcx, 1
    rep stosq
    lea rdi, [rsp + 1024]
    mov rcx, r14
    rep stosq
    # schoolbook multiply: prod = a * b
    xor r15d, r15d                    # i
.Lbm_i:
    cmp r15, r14
    jae .Lbm_red
    xor rbx, rbx                      # carry
    xor rbp, rbp                      # j
.Lbm_j:
    cmp rbp, r14
    jae .Lbm_ic
    mov rax, [r12 + r15*8]
    mul qword ptr [r13 + rbp*8]       # rdx:rax = a[i] * b[j]
    lea rcx, [r15 + rbp]
    add rax, [rsp + rcx*8]
    adc rdx, 0
    add rax, rbx
    adc rdx, 0
    mov [rsp + rcx*8], rax
    mov rbx, rdx
    inc rbp
    jmp .Lbm_j
.Lbm_ic:
    lea rcx, [r15 + r14]
    mov [rsp + rcx*8], rbx
    inc r15
    jmp .Lbm_i
.Lbm_red:
    # bit-by-bit restoring reduction: for bit = 2*W*64 - 1 down to 0
    mov r15, r14
    shl r15, 7                        # 2 * W * 64
    mov rbp, [rsp + 1544]             # mod
.Lbm_bit:
    test r15, r15
    jz .Lbm_copy
    dec r15
    # extract bit r15 of prod -> carry in bl (0/1)
    mov rax, r15
    shr rax, 6
    mov rcx, r15
    and ecx, 63
    mov rdx, [rsp + rax*8]
    bt rdx, rcx
    setc bl
    movzx ebx, bl
    # shift rem[0..W-1] left by 1, bringing in bl; track overflow bit in r8b
    xor r8d, r8d
    xor rcx, rcx
.Lbm_shl:
    mov rax, [rsp + 1024 + rcx*8]
    mov r9, rax
    shr r9, 63
    shl rax, 1
    or rax, rbx
    mov [rsp + 1024 + rcx*8], rax
    mov rbx, r9
    inc rcx
    cmp rcx, r14
    jb .Lbm_shl
    mov r8, rbx                       # overflow out of top limb
    test r8, r8
    jnz .Lbm_sub
    # compare rem >= mod (from limb W-1 down to 0)
    mov rcx, r14
.Lbm_cmp:
    dec rcx
    mov rax, [rsp + 1024 + rcx*8]
    cmp rax, [rbp + rcx*8]
    ja .Lbm_sub
    jb .Lbm_bit
    test rcx, rcx
    jnz .Lbm_cmp
    # equal -> subtract
.Lbm_sub:
    clc
    xor rcx, rcx
.Lbm_slp:
    mov rax, [rsp + 1024 + rcx*8]
    sbb rax, [rbp + rcx*8]
    mov [rsp + 1024 + rcx*8], rax
    inc rcx
    cmp rcx, r14
    jb .Lbm_slp
    jmp .Lbm_bit
.Lbm_copy:
    mov rdi, [rsp + 1536]
    lea rsi, [rsp + 1024]
    mov rcx, r14
    rep movsq
    add rsp, 1560
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_rsa_oaep_encrypt(rdi = pem_p, rsi = pem_l, rdx = msg_p, rcx = msg_l, r8 = out_buf)
# -> rax = ciphertext len (k), or -1 on error.
.globl av_rsa_oaep_encrypt
av_rsa_oaep_encrypt:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 2120
    # stack layout:
    # [0..511]     em[512]
    # [512..1023]  base[64 limbs]
    # [1024..1535] res[64 limbs]
    # [1536..2047] mod[64 limbs]
    # [2048] msg_p, [2056] msg_l, [2064] out_buf, [2072] k, [2080] e, [2088] W, [2096] n_ptr
    mov [rsp + 2048], rdx
    mov [rsp + 2056], rcx
    mov [rsp + 2064], r8
    # 1) Strip PEM headers/footers and whitespace into arena
    mov rbx, rdi
    lea r12, [rdi + rsi]
    mov rdi, rsi
    inc rdi
    call av_alloc
    mov r13, rax                      # clean base64
    xor r14d, r14d                    # clean len
1:  cmp rbx, r12
    jae 2f
    cmp byte ptr [rbx], '-'
    jne 12f
    # skip header/footer line
11: cmp rbx, r12
    jae 2f
    mov al, [rbx]
    inc rbx
    cmp al, 10
    jne 11b
    jmp 1b
12: mov al, [rbx]
    inc rbx
    cmp al, 32
    jbe 1b
    mov [r13 + r14], al
    inc r14
    jmp 1b
2:  mov rdi, r13
    mov rsi, r14
    call av_b64_decode
    test rax, rax
    jz .Lrsa_err
    mov rbx, rax                      # DER cursor
    # 2) Parse SubjectPublicKeyInfo:
    # SEQUENCE -> SEQUENCE (algid, skip) -> BIT STRING (0x00 + SEQUENCE(INT n, INT e))
    cmp byte ptr [rbx], 0x30
    jne .Lrsa_err
    lea rdi, [rbx + 1]
    call der_len
    mov rbx, rdx
    # skip AlgId SEQUENCE (0x30) if present (else already PKCS#1 RSAPublicKey)
    cmp byte ptr [rbx], 0x30
    jne 25f
    lea rdi, [rbx + 1]
    call der_len
    lea rbx, [rdx + rax]
    # BIT STRING (0x03)
    cmp byte ptr [rbx], 0x03
    jne .Lrsa_err
    lea rdi, [rbx + 1]
    call der_len
    mov rbx, rdx
    inc rbx                           # skip unused-bits byte (0x00)
    cmp byte ptr [rbx], 0x30
    jne .Lrsa_err
    lea rdi, [rbx + 1]
    call der_len
    mov rbx, rdx
25: # INTEGER n (0x02)
    cmp byte ptr [rbx], 0x02
    jne .Lrsa_err
    lea rdi, [rbx + 1]
    call der_len
    mov rbx, rdx                      # n bytes
    mov r12, rax                      # n len
    # strip leading 0x00 sign byte(s)
26: test r12, r12
    jz .Lrsa_err
    cmp byte ptr [rbx], 0
    jne 27f
    inc rbx
    dec r12
    jmp 26b
27: cmp r12, 512
    ja .Lrsa_err
    cmp r12, 64
    jb .Lrsa_err
    mov [rsp + 2096], rbx             # n_ptr
    mov [rsp + 2072], r12             # k
    add rbx, r12
    # INTEGER e (0x02)
    cmp byte ptr [rbx], 0x02
    jne .Lrsa_err
    lea rdi, [rbx + 1]
    call der_len
    mov rbx, rdx
    mov rcx, rax
    xor r13d, r13d
28: test rcx, rcx
    jz 29f
    shl r13, 8
    movzx eax, byte ptr [rbx]
    or r13, rax
    inc rbx
    dec rcx
    jmp 28b
29: test r13, r13
    jz .Lrsa_err
    mov [rsp + 2080], r13             # e

    # 3) OAEP-SHA1 padding into em[0..k-1] at [rsp]
    # k = [rsp+2072], hLen = 20, need msg_l <= k - 42
    mov r12, [rsp + 2072]             # k
    mov r14, [rsp + 2056]             # msg_l
    lea rax, [r14 + 42]
    cmp rax, r12
    ja .Lrsa_err
    # zero em[0..k-1]
    mov rdi, rsp
    xor eax, eax
    mov rcx, r12
    rep stosb
    # em[1..20] = random seed (20 bytes)
    lea rdi, [rsp + 1]
    mov esi, 20
    call av_random
    # em[21..40] = lHash = SHA1("")
    lea rdi, [rip + net_empty]
    xor esi, esi
    lea rdx, [rsp + 21]
    call av_sha1
    # em[k - msg_l - 1] = 0x01; em[k - msg_l .. k-1] = msg
    mov rax, r12
    sub rax, r14
    mov byte ptr [rsp + rax - 1], 1
    lea rdi, [rsp + rax]
    mov rsi, [rsp + 2048]
    mov rcx, r14
    rep movsb
    # maskedDB = DB XOR MGF1(seed, k - 21)
    lea rdi, [rsp + 1]
    mov esi, 20
    lea rdx, [rsp + 21]
    lea rcx, [r12 - 21]
    call mgf1_xor
    # maskedSeed = seed XOR MGF1(maskedDB, 20)
    lea rdi, [rsp + 21]
    lea rsi, [r12 - 21]
    lea rdx, [rsp + 1]
    mov ecx, 20
    call mgf1_xor

    # 4) Convert EM and n to little-endian limbs (W = (k + 7) / 8)
    lea r15, [r12 + 7]
    shr r15, 3
    mov [rsp + 2088], r15             # W
    lea rdi, [rsp + 512]
    xor eax, eax
    mov rcx, 192                      # zero base, res, mod (3 * 64 qwords)
    rep stosq
    # load base = EM (big-endian k bytes at [rsp] -> LE bytes at [rsp + 512])
    xor ecx, ecx
31: cmp rcx, r12
    jae 32f
    mov rax, r12
    dec rax
    sub rax, rcx
    mov dl, [rsp + rax]
    mov [rsp + 512 + rcx], dl
    inc rcx
    jmp 31b
32: # load mod = n (big-endian k bytes at [rsp+2096] -> LE bytes at [rsp + 1536])
    mov rbx, [rsp + 2096]
    xor ecx, ecx
33: cmp rcx, r12
    jae 34f
    mov rax, r12
    dec rax
    sub rax, rcx
    mov dl, [rbx + rax]
    mov [rsp + 1536 + rcx], dl
    inc rcx
    jmp 33b
34: # res = 1
    mov qword ptr [rsp + 1024], 1
    # binary exponentiation: while e > 0: if e&1: res = res*base mod n; base = base*base mod n; e >>= 1
    mov rbx, [rsp + 2080]
35: test rbx, rbx
    jz 37f
    test bl, 1
    jz 36f
    lea rdi, [rsp + 1024]
    lea rsi, [rsp + 1024]
    lea rdx, [rsp + 512]
    lea rcx, [rsp + 1536]
    mov r8, r15
    call bigint_mulmod
36: shr rbx, 1
    jz 37f
    lea rdi, [rsp + 512]
    lea rsi, [rsp + 512]
    lea rdx, [rsp + 512]
    lea rcx, [rsp + 1536]
    mov r8, r15
    call bigint_mulmod
    jmp 35b
37: # store res (LE) -> out_buf (big-endian k bytes)
    mov rdi, [rsp + 2064]
    xor ecx, ecx
38: cmp rcx, r12
    jae 39f
    mov rax, r12
    dec rax
    sub rax, rcx
    mov dl, [rsp + 1024 + rax]
    mov [rdi + rcx], dl
    inc rcx
    jmp 38b
39: mov rax, r12
    jmp 9f
.Lrsa_err:
    mov rax, -1
9:  add rsp, 2120
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
