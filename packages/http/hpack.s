# ============================================================================
#  hpack.s - Full RFC 7541 HPACK codec (61-entry Static Table + Appendix B
#            Huffman trie + callback header block decoder + encoder)
#            Shared by packages/http/http2.s, packages/tls/http3.s (Huffman),
#            and packages/rpc/grpc.s.
# ============================================================================
.include "asmvel.inc"

.section .rodata
.balign 4
huff_trie:
    .short 66, 1, 93, 2, 104, 3, 119, 4, 144, 5, 75, 6, 123, 7, 71, 8
    .short 77, 9, 73, 10, 11, 13, 12, 102, -1, -37, 127, 14, 128, 15, 98, 16
    .short -124, 17, 124, 18, 150, 19, 20, 25, 199, 21, 216, 22, 23, 162, 24, 161
    .short -2, -136, 167, 26, 41, 27, 191, 28, 211, 29, 229, 30, 31, 45, 32, 38
    .short 33, 35, -255, 34, -3, -4, 36, 37, -5, -6, -7, -8, 39, 52, 40, 51
    .short -9, -12, 208, 42, 43, 165, -240, 44, -10, -143, 55, 46, 63, 47, 147, 48
    .short -250, 49, 50, 59, -11, -14, -13, -15, 53, 54, -16, -17, -18, -19, 56, 60
    .short 57, 58, -20, -21, -22, -24, -23, 0, 61, 62, -25, -26, -27, -28, 64, 65
    .short -29, -30, -31, -32, 85, 67, 68, 82, 143, 69, 70, 81, -33, -38, 72, 79
    .short -34, -35, -125, 74, -36, -63, 76, 80, -39, -43, -64, 78, -40, -44, -41, -42
    .short -45, -60, -46, -47, 83, 90, 84, 89, -48, -52, 86, 130, 87, 88, -49, -50
    .short -51, -98, -53, -54, 91, 92, -55, -56, -57, -58, 99, 94, 138, 95, 142, 96
    .short 97, 103, -59, -67, -61, -97, 100, 132, 101, 129, -62, -66, -65, -92, -68, -69
    .short 105, 112, 106, 109, 107, 108, -70, -71, -72, -73, 110, 111, -74, -75, -76, -77
    .short 113, 116, 114, 115, -78, -79, -80, -81, 117, 118, -82, -83, -84, -85, 120, 136
    .short 121, 122, -86, -87, -88, -90, -89, -91, 125, 155, 126, 148, -93, -196, -94, -127
    .short -95, -126, -96, -99, 131, 135, -100, -102, 133, 134, -101, -103, -104, -105, -106, -112
    .short 137, 141, -107, -108, 139, 140, -109, -110, -111, -113, -114, -119, -115, -118, -116, -117
    .short 145, 146, -120, -121, -122, -123, -128, -221, -209, 149, -129, -131, 196, 151, 152, 178
    .short 153, 158, -231, 154, -130, -133, 156, 175, 157, 204, -132, -163, 159, 160, -134, -135
    .short -137, -147, -138, -139, 163, 164, -140, -141, -142, -144, 166, 171, -145, -146, 168, 185
    .short 169, 173, 170, 172, -148, -150, -149, -160, -151, -152, 174, 181, -153, -156, 241, 176
    .short 177, 188, -154, -162, 179, 183, 180, 182, -155, -157, -158, -159, -161, -164, 184, 190
    .short -165, -170, 186, 194, 187, 189, -166, -167, -168, -173, -169, -175, -171, -174, 192, 218
    .short 193, 234, -172, -207, 195, 203, -176, -181, 197, 235, 198, 202, -177, -178, 200, 206
    .short 201, 205, -179, -182, -180, -210, -183, -184, -185, -195, -186, -187, 207, 210, -188, -190
    .short 209, 215, -189, -192, -191, -197, 212, 224, 213, 222, 214, 221, -193, -194, -198, -232
    .short 217, 243, -199, -229, 245, 219, 220, 244, -200, -208, -201, -202, 223, 228, -203, -206
    .short 237, 225, 248, 226, -256, 227, -204, -205, -211, -214, 230, 249, 231, 239, 232, 233
    .short -212, -213, -215, -222, -216, -226, 236, 242, -217, -218, 238, 246, -219, -220, 240, 247
    .short -223, -224, -225, -227, -228, -230, -233, -234, -235, -236, -237, -238, -239, -241, -242, -245
    .short -243, -244, 250, 253, 251, 252, -246, -247, -248, -249, 254, 255, -251, -252, -253, -254

# RFC 7541 Appendix A: Static Table (indices 1..61, entry = {name_cstr, val_cstr})
.macro hst n, v
    .pushsection .rodata.str1.1,"aMS",@progbits,1
    .Lhn\@: .asciz "\n"
    .Lhv\@: .asciz "\v"
    .popsection
    .quad .Lhn\@, .Lhv\@
.endm

.balign 8
hpack_static:
    .quad 0, 0                        # index 0 unused
    hst ":authority", ""              # 1
    hst ":method", "GET"              # 2
    hst ":method", "POST"             # 3
    hst ":path", "/"                  # 4
    hst ":path", "/index.html"        # 5
    hst ":scheme", "http"             # 6
    hst ":scheme", "https"            # 7
    hst ":status", "200"              # 8
    hst ":status", "204"              # 9
    hst ":status", "206"              # 10
    hst ":status", "304"              # 11
    hst ":status", "400"              # 12
    hst ":status", "404"              # 13
    hst ":status", "500"              # 14
    hst "accept-charset", ""          # 15
    hst "accept-encoding", "gzip, deflate" # 16
    hst "accept-language", ""         # 17
    hst "accept-ranges", ""           # 18
    hst "accept", ""                  # 19
    hst "access-control-allow-origin", "" # 20
    hst "age", ""                     # 21
    hst "allow", ""                   # 22
    hst "authorization", ""           # 23
    hst "cache-control", ""           # 24
    hst "content-disposition", ""     # 25
    hst "content-encoding", ""        # 26
    hst "content-language", ""        # 27
    hst "content-length", ""          # 28
    hst "content-location", ""        # 29
    hst "content-range", ""           # 30
    hst "content-type", ""            # 31
    hst "cookie", ""                  # 32
    hst "date", ""                    # 33
    hst "etag", ""                    # 34
    hst "expect", ""                  # 35
    hst "expires", ""                 # 36
    hst "from", ""                    # 37
    hst "host", ""                    # 38
    hst "if-match", ""                # 39
    hst "if-modified-since", ""       # 40
    hst "if-none-match", ""           # 41
    hst "if-range", ""                # 42
    hst "if-unmodified-since", ""     # 43
    hst "last-modified", ""           # 44
    hst "link", ""                    # 45
    hst "location", ""                # 46
    hst "max-forwards", ""            # 47
    hst "proxy-authenticate", ""      # 48
    hst "proxy-authorization", ""     # 49
    hst "range", ""                   # 50
    hst "referer", ""                 # 51
    hst "refresh", ""                 # 52
    hst "retry-after", ""             # 53
    hst "server", ""                  # 54
    hst "set-cookie", ""              # 55
    hst "strict-transport-security", "" # 56
    hst "transfer-encoding", ""       # 57
    hst "user-agent", ""              # 58
    hst "vary", ""                    # 59
    hst "via", ""                     # 60
    hst "www-authenticate", ""        # 61

.text

# av_huff_decode(rdi = src, rsi = src_len, rdx = dst, rcx = dst_cap) -> rax = out_len (or -1)
.globl av_huff_decode
av_huff_decode:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    lea r12, [rdi + rsi]
    mov r13, rdx
    lea r14, [rdx + rcx]
    xor r8d, r8d
    lea r9, [rip + huff_trie]
1:  cmp rbx, r12
    jae 7f
    movzx eax, byte ptr [rbx]
    inc rbx
    mov ecx, 7
2:  mov r10d, eax
    shr r10d, cl
    and r10d, 1
    lea r11d, [r8d*2 + r10d]
    movsx r8d, word ptr [r9 + r11*2]
    test r8d, r8d
    jg 3f
    jz 8f
    neg r8d
    dec r8d
    cmp r13, r14
    jae 8f
    mov [r13], r8b
    inc r13
    xor r8d, r8d
3:  dec ecx
    jns 2b
    jmp 1b
7:  mov rax, r13
    sub rax, rdx
    jmp 9f
8:  mov rax, -1
9:  pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Decode HPACK/QPACK prefix integer: (dil=first, sil=mask, rdx=cur_after, rcx=end) -> rax=val, rdx=new_cur (0 err)
.globl av_hpack_int
av_hpack_int:
hpack_int:
    movzx eax, dil
    movzx r8d, sil
    and eax, r8d
    cmp eax, r8d
    jb 9f
    xor r9d, r9d
1:  cmp rdx, rcx
    jae 8f
    movzx r10d, byte ptr [rdx]
    inc rdx
    mov r11d, r10d
    and r11d, 0x7f
    push rcx
    mov ecx, r9d
    shl r11, cl
    pop rcx
    add rax, r11
    test r10d, 0x80
    jz 9f
    add r9d, 7
    cmp r9d, 35
    jbe 1b
8:  xor edx, edx
9:  ret

# Decode HPACK string: (rdi=cur, rsi=end, rdx=dst, rcx=cap) -> rax=out_len (-1 err), rdx=new_cur
.globl av_hpack_str
av_hpack_str:
hpack_str:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cmp rdi, rsi
    jae 8f
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    movzx ebx, byte ptr [rdi]
    lea rdx, [rdi + 1]
    mov dil, bl
    mov sil, 0x7f
    mov rcx, r12
    call hpack_int
    test rdx, rdx
    jz 8f
    mov r15, rax
    lea rax, [rdx + r15]
    cmp rax, r12
    ja 8f
    mov rdi, rdx
    mov rdx, rax
    test bl, 0x80
    jnz 2f
    cmp r15, r14
    ja 8f
    push rdx
    mov rsi, rdi
    mov rdi, r13
    mov rcx, r15
    rep movsb
    pop rdx
    mov rax, r15
    jmp 9f
2:  push rdx
    mov rsi, r15
    mov rdx, r13
    mov rcx, r14
    call av_huff_decode
    pop rdx
    jmp 9f
8:  mov rax, -1
    xor edx, edx
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Encode HPACK integer (rdi = dst, esi = prefix_bits_mask, edx = prefix_hi_bits, rcx = val) -> rax = new_dst
.globl av_hpack_put_int
av_hpack_put_int:
    movzx r8d, sil
    cmp rcx, r8
    jae 1f
    or edx, ecx
    mov [rdi], dl
    lea rax, [rdi + 1]
    ret
1:  or edx, r8d
    mov [rdi], dl
    inc rdi
    sub rcx, r8
2:  cmp rcx, 128
    jb 3f
    mov eax, ecx
    and eax, 0x7f
    or eax, 0x80
    mov [rdi], al
    inc rdi
    shr rcx, 7
    jmp 2b
3:  mov [rdi], cl
    lea rax, [rdi + 1]
    ret

# Encode HPACK literal header without indexing (0x00 + len+name + len+val):
# av_hpack_put_hdr(rdi = dst, rsi = name_p, rdx = name_l, rcx = val_p, r8 = val_l) -> rax = new_dst
# Automatically lowercases header name per RFC 9113 §8.2!
.globl av_hpack_put_hdr
av_hpack_put_hdr:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rsi                      # name_p
    mov r12, rdx                      # name_l
    mov r13, rcx                      # val_p
    mov r14, r8                       # val_l
    mov byte ptr [rdi], 0x00          # literal without indexing, new name
    inc rdi
    mov esi, 0x7f
    xor edx, edx
    mov rcx, r12
    call av_hpack_put_int
    mov r15, rax                      # dst
    xor ecx, ecx
1:  cmp rcx, r12
    jae 2f
    movzx eax, byte ptr [rbx + rcx]
    lea edx, [eax - 'A']
    cmp edx, 25
    ja 11f
    add eax, 32
11: mov [r15 + rcx], al
    inc rcx
    jmp 1b
2:  add r15, r12
    mov rdi, r15
    mov esi, 0x7f
    xor edx, edx
    mov rcx, r14
    call av_hpack_put_int
    mov rdi, rax
    mov rsi, r13
    mov rcx, r14
    rep movsb
    mov rax, rdi
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Full RFC 7541 HPACK header block decoder:
# av_hpack_decode_block(rdi = block, rsi = len, rdx = cb(name_p, name_l, val_p, val_l, user), rcx = user)
# -> eax = 0 ok, -1 error (copies decoded strings to arena so callback can store pointers directly!)
.globl av_hpack_decode_block
av_hpack_decode_block:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 2080                     # [0..511]=name, [512..2047]=val, [2048]=cb, [2056]=user
    mov rbx, rdi                      # cur
    lea r12, [rdi + rsi]              # end
    mov [rsp + 2048], rdx
    mov [rsp + 2056], rcx
.Ldb_loop:
    cmp rbx, r12
    jae .Ldb_ok
    movzx eax, byte ptr [rbx]
    # 1) Indexed Header Field: 1xxxxxxx
    test al, 0x80
    jz .Ldb_szupd
    mov dil, al
    mov sil, 0x7f
    lea rdx, [rbx + 1]
    mov rcx, r12
    call hpack_int
    test rdx, rdx
    jz .Ldb_err
    mov rbx, rdx
    test rax, rax
    jz .Ldb_err
    cmp rax, 61
    ja .Ldb_loop                      # dynamic table disabled (HEADER_TABLE_SIZE=0)
    shl rax, 4
    lea r13, [rip + hpack_static]
    mov r14, [r13 + rax]              # name_cstr
    mov r15, [r13 + rax + 8]          # val_cstr
    mov rdi, r14
    call av_strlen
    push rax
    mov rdi, r15
    call av_strlen
    mov rcx, rax                      # val_l
    pop rsi                           # name_l
    mov rdi, r14
    mov rdx, r15
    mov r8, [rsp + 2056]
    call qword ptr [rsp + 2048]
    jmp .Ldb_loop

.Ldb_szupd:
    # 2) Dynamic table size update: 001xxxxx
    mov cl, al
    and cl, 0xe0
    cmp cl, 0x20
    jne .Ldb_lit
    mov dil, al
    mov sil, 0x1f
    lea rdx, [rbx + 1]
    mov rcx, r12
    call hpack_int
    test rdx, rdx
    jz .Ldb_err
    mov rbx, rdx
    jmp .Ldb_loop

.Ldb_lit:
    # 3) Literal Header Field (01xxxxxx or 0000xxxx / 0001xxxx)
    mov sil, 0x0f
    test al, 0x40
    jz 1f
    mov sil, 0x3f
1:  mov dil, al
    lea rdx, [rbx + 1]
    mov rcx, r12
    call hpack_int
    test rdx, rdx
    jz .Ldb_err
    mov rbx, rdx
    test rax, rax
    jz 2f
    # Indexed name (static table 1..61)
    cmp rax, 61
    ja .Ldb_skip_val
    shl rax, 4
    lea r13, [rip + hpack_static]
    mov r14, [r13 + rax]              # name_cstr
    mov rdi, r14
    call av_strlen
    mov r15, rax                      # name_l
    jmp 3f
2:  # Literal name
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rsp]
    mov ecx, 511
    call hpack_str
    test rax, rax
    js .Ldb_err
    mov rbx, rdx
    mov rdi, rsp
    mov rsi, rax
    call av_dup
    mov r14, rax                      # arena name_p
    mov r15, rdx                      # name_l
3:  # Literal value
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rsp + 512]
    mov ecx, 1535
    call hpack_str
    test rax, rax
    js .Ldb_err
    mov rbx, rdx
    lea rdi, [rsp + 512]
    mov rsi, rax
    call av_dup                       # rax=val_p, rdx=val_l
    mov rdi, r14
    mov rsi, r15
    mov rcx, rdx                      # val_l
    mov rdx, rax                      # val_p
    mov r8, [rsp + 2056]
    call qword ptr [rsp + 2048]
    jmp .Ldb_loop

.Ldb_skip_val:
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rsp + 512]
    mov ecx, 1535
    call hpack_str
    test rax, rax
    js .Ldb_err
    mov rbx, rdx
    jmp .Ldb_loop

.Ldb_ok:
    xor eax, eax
    jmp 9f
.Ldb_err:
    mov eax, -1
9:  add rsp, 2080
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Keep av_hpack_extract_path for packages/rpc/grpc.s compatibility
.globl av_hpack_extract_path
av_hpack_extract_path:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 544
    mov rbx, rdi
    lea r12, [rdi + rsi]
    mov [rsp + 512], rdx
    mov [rsp + 520], rcx
    mov qword ptr [rsp + 528], 0
    mov r15, r8
.Lhp_loop:
    cmp rbx, r12
    jae .Lhp_done
    movzx eax, byte ptr [rbx]
    test al, 0x80
    jz .Lhp_lit_inc
    mov dil, al
    mov sil, 0x7f
    lea rdx, [rbx + 1]
    mov rcx, r12
    call hpack_int
    test rdx, rdx
    jz .Lhp_done
    mov rbx, rdx
    cmp rax, 4
    jne 11f
    mov rdi, [rsp + 512]
    mov byte ptr [rdi], '/'
    mov qword ptr [rsp + 528], 1
    jmp .Lhp_loop
11: cmp rax, 62
    jb .Lhp_loop
    test r15, r15
    jz .Lhp_loop
    sub rax, 62
    mov rcx, [r15]
    cmp rax, rcx
    jae .Lhp_loop
    cmp rax, 32
    jae .Lhp_loop
    mov rdx, rcx
    dec rdx
    sub rdx, rax
    and rdx, 31
    shl rdx, 8
    lea r13, [r15 + 8 + rdx]
    cmp qword ptr [r13 + 8], 1
    jne .Lhp_loop
    mov rcx, [r13]
    cmp rcx, [rsp + 520]
    ja .Lhp_loop
    mov [rsp + 528], rcx
    mov rdi, [rsp + 512]
    lea rsi, [r13 + 16]
    rep movsb
    jmp .Lhp_loop
.Lhp_lit_inc:
    mov cl, al
    and cl, 0xe0
    cmp cl, 0x20
    jne .Lhp_literal
    mov dil, al
    mov sil, 0x1f
    lea rdx, [rbx + 1]
    mov rcx, r12
    call hpack_int
    test rdx, rdx
    jz .Lhp_done
    mov rbx, rdx
    jmp .Lhp_loop
.Lhp_literal:
    xor r14d, r14d
    mov sil, 0x0f
    test al, 0x40
    jz 20f
    mov r14d, 1
    mov sil, 0x3f
20: mov dil, al
    lea rdx, [rbx + 1]
    mov rcx, r12
    call hpack_int
    test rdx, rdx
    jz .Lhp_done
    mov rbx, rdx
    xor r13d, r13d
    test rax, rax
    jz 21f
    cmp rax, 4
    je 201f
    cmp rax, 5
    jne 22f
201: mov r13d, 1
    jmp 22f
21: mov rdi, rbx
    mov rsi, r12
    lea rdx, [rsp]
    mov ecx, 255
    call hpack_str
    test rax, rax
    js .Lhp_done
    mov rbx, rdx
    cmp rax, 5
    jne 22f
    lea rdi, [rsp]
    mov rsi, rax
    cstr rdx, ":path"
    call av_streq_cstr
    mov r13d, eax
22: mov rdi, rbx
    mov rsi, r12
    lea rdx, [rsp + 256]
    mov ecx, 239
    call hpack_str
    test rax, rax
    js .Lhp_done
    mov rbx, rdx
    test r14d, r14d
    jz 23f
    test r15, r15
    jz 23f
    mov rcx, [r15]
    mov rdx, rcx
    and rdx, 31
    inc rcx
    mov [r15], rcx
    shl rdx, 8
    lea rdi, [r15 + 8 + rdx]
    mov [rdi], rax
    mov [rdi + 8], r13
    add rdi, 16
    lea rsi, [rsp + 256]
    mov rcx, rax
    rep movsb
23: test r13d, r13d
    jz .Lhp_loop
    cmp rax, [rsp + 520]
    ja .Lhp_loop
    mov [rsp + 528], rax
    mov rdi, [rsp + 512]
    lea rsi, [rsp + 256]
    mov rcx, rax
    rep movsb
    jmp .Lhp_loop
.Lhp_done:
    mov rax, [rsp + 528]
    add rsp, 544
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
