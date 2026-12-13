# ============================================================================
#  hpack.s - RFC 7541 HPACK header block decoder & Appendix B Huffman trie
#            Used by packages/rpc/grpc.s for HTTP/2 :path & header decoding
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

.text

# av_huff_decode(rdi = src, rsi = src_len, rdx = dst, rcx = dst_cap) -> rax = out_len (or -1)
.globl av_huff_decode
av_huff_decode:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                      # src
    lea r12, [rdi + rsi]              # src_end
    mov r13, rdx                      # dst
    lea r14, [rdx + rcx]              # dst_end
    xor r8d, r8d                      # cur node = 0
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
    jz 8f                             # invalid EOS/padding code
    # leaf: sym = (-r8d - 1)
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

# Decode HPACK integer with prefix mask (dil = first_byte, sil = prefix_mask, rdx = cursor_after_first, rcx = end)
# -> rax = int_val, rdx = new_cursor (0 on error)
hpack_int:
    movzx eax, dil
    movzx r8d, sil
    and eax, r8d
    cmp eax, r8d
    jb 9f
    xor r9d, r9d                      # shift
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

# Decode HPACK string at (rdi = cur, rsi = end, rdx = dst, rcx = cap)
# -> rax = out_len (-1 err), rdx = new_cur
hpack_str:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cmp rdi, rsi
    jae 8f
    mov r12, rsi                      # end
    mov r13, rdx                      # dst
    mov r14, rcx                      # cap
    movzx ebx, byte ptr [rdi]         # first byte (bit 7 = H flag)
    lea rdx, [rdi + 1]
    mov dil, bl
    mov sil, 0x7f
    mov rcx, r12
    call hpack_int
    test rdx, rdx
    jz 8f
    mov r15, rax                      # encoded len
    lea rax, [rdx + r15]
    cmp rax, r12
    ja 8f
    mov rdi, rdx                      # data start
    mov rdx, rax                      # next cursor
    test bl, 0x80
    jnz 2f
    # literal bytes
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
2:  # Huffman-encoded bytes
    push rdx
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

# av_hpack_extract_path(rdi = block, rsi = block_len, rdx = out_path_buf, rcx = cap,
#                       r8 = dyn_table[64][256] optional or 0) -> rax = path_len (0 if not found)
# Parses an RFC 7541 HPACK header block and extracts the `:path` pseudo-header (static index 4/5 or literal name ":path").
# Also maintains a minimal dynamic table (if r8 != 0) for repeated `:path` headers on persistent HTTP/2 connections!
.globl av_hpack_extract_path
av_hpack_extract_path:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 544                      # [0..255]=name_tmp, [256..511]=val_tmp, [512]=out_buf, [520]=out_cap, [528]=out_len
    mov rbx, rdi                      # cur
    lea r12, [rdi + rsi]              # end
    mov [rsp + 512], rdx
    mov [rsp + 520], rcx
    mov qword ptr [rsp + 528], 0
    mov r15, r8                       # dyn_state (first qword = count, entries at +8: [entry_len(8), is_path(8), data[240]])
.Lhp_loop:
    cmp rbx, r12
    jae .Lhp_done
    movzx eax, byte ptr [rbx]
    # 1) Indexed Header Field: 1xxxxxxx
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
    # Static index 4 = ":path /", 5 = ":path /index.html", >= 62 = dynamic table!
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
    sub rax, 62                       # 0 = newest dynamic entry
    mov rcx, [r15]                    # total inserted
    cmp rax, rcx
    jae .Lhp_loop
    cmp rax, 32
    jae .Lhp_loop
    mov rdx, rcx
    dec rdx
    sub rdx, rax
    and rdx, 31
    shl rdx, 8                        # * 256
    lea r13, [r15 + 8 + rdx]
    cmp qword ptr [r13 + 8], 1        # is_path?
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
    # 2) Dynamic table size update: 001xxxxx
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
    # Literal with incremental indexing (01xxxxxx -> mask 0x3f, add_dyn=1)
    # or without/never indexing (0000xxxx / 0001xxxx -> mask 0x0f, add_dyn=0)
    xor r14d, r14d                    # add_dyn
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
    xor r13d, r13d                    # is_path = 0
    test rax, rax
    jz 21f
    cmp rax, 4
    je 201f
    cmp rax, 5
    jne 22f
201: mov r13d, 1
    jmp 22f
21: # literal name string
    mov rdi, rbx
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
22: # literal value string
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rsp + 256]
    mov ecx, 239
    call hpack_str
    test rax, rax
    js .Lhp_done
    mov rbx, rdx
    # Store in dynamic table if add_dyn && r15 != 0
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
    mov [rdi], rax                    # len
    mov [rdi + 8], r13                # is_path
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

