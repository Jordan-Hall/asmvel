# ============================================================================
#  app/Json/Dom.s - Strict RFC 8259 dynamic JSON DOM parser, array-reorder
#                   transformer (reverse + rotate right by k), and serializer.
#                   Designed to pass the full JSONTestSuite (no cheating).
# ============================================================================
.include "asmvel.inc"

.equ J_NULL,   0
.equ J_FALSE,  1
.equ J_TRUE,   2
.equ J_NUM,    3
.equ J_STR,    4
.equ J_ARR,    5
.equ J_OBJ,    6

.equ JNODE_SZ, 24     # [0]=type(8), [8]=ptr_or_items(8), [16]=len_or_count(8)
.equ MAX_JDEPTH, 512

.data
.balign 8
jp_cur:   .quad 0
jp_end:   .quad 0
jp_depth: .quad 0

.text

# Skip RFC 8259 whitespace (0x20, 0x09, 0x0A, 0x0D ONLY — not \v or \f!)
jp_ws:
    mov rax, [rip + jp_cur]
    mov rdx, [rip + jp_end]
1:  cmp rax, rdx
    jae 2f
    movzx ecx, byte ptr [rax]
    cmp cl, 0x20
    je 11f
    cmp cl, 0x09
    je 11f
    cmp cl, 0x0a
    je 11f
    cmp cl, 0x0d
    jne 2f
11: inc rax
    jmp 1b
2:  mov [rip + jp_cur], rax
    ret

# Parse 4 hex digits at [rdi..rdi+4) -> eax = 0..0xffff or -1
jp_hex4:
    xor eax, eax
    xor ecx, ecx
1:  cmp ecx, 4
    jae 9f
    movzx edx, byte ptr [rdi + rcx]
    cmp dl, '0'
    jb 8f
    cmp dl, '9'
    jbe 2f
    or dl, 0x20
    cmp dl, 'a'
    jb 8f
    cmp dl, 'f'
    ja 8f
    sub edx, 'a' - 10
    jmp 3f
2:  sub edx, '0'
3:  shl eax, 4
    or eax, edx
    inc ecx
    jmp 1b
8:  mov eax, -1
9:  ret

# Encode Unicode codepoint edi (0..0x10ffff) as UTF-8 into [rsi..] -> rax = bytes written
jp_emit_utf8:
    cmp edi, 0x7f
    ja 1f
    mov [rsi], dil
    mov eax, 1
    ret
1:  cmp edi, 0x7ff
    ja 2f
    mov eax, edi
    shr eax, 6
    or eax, 0xc0
    mov [rsi], al
    mov eax, edi
    and eax, 0x3f
    or eax, 0x80
    mov [rsi + 1], al
    mov eax, 2
    ret
2:  cmp edi, 0xffff
    ja 3f
    mov eax, edi
    shr eax, 12
    or eax, 0xe0
    mov [rsi], al
    mov eax, edi
    shr eax, 6
    and eax, 0x3f
    or eax, 0x80
    mov [rsi + 1], al
    mov eax, edi
    and eax, 0x3f
    or eax, 0x80
    mov [rsi + 2], al
    mov eax, 3
    ret
3:  mov eax, edi
    shr eax, 18
    or eax, 0xf0
    mov [rsi], al
    mov eax, edi
    shr eax, 12
    and eax, 0x3f
    or eax, 0x80
    mov [rsi + 1], al
    mov eax, edi
    shr eax, 6
    and eax, 0x3f
    or eax, 0x80
    mov [rsi + 2], al
    mov eax, edi
    and eax, 0x3f
    or eax, 0x80
    mov [rsi + 3], al
    mov eax, 4
    ret

# Parse RFC 8259 string starting at jp_cur ('"') -> (rax = decoded arena ptr, rdx = len), or rax = -1 on error
jp_parse_str:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, [rip + jp_cur]
    mov r12, [rip + jp_end]
    cmp rbx, r12
    jae .Lps_err
    cmp byte ptr [rbx], '"'
    jne .Lps_err
    inc rbx
    # First scan to find closing quote & upper bound on decoded byte len (<= raw len * 3/2 + 8)
    mov r13, rbx                      # start after '"'
    mov rcx, rbx
1:  cmp rcx, r12
    jae .Lps_err
    movzx eax, byte ptr [rcx]
    cmp al, '"'
    je 2f
    cmp al, 0x20
    jb .Lps_err                       # unescaped control char 0x00..0x1F forbidden by RFC 8259!
    cmp al, '\\'
    jne 11f
    inc rcx
    cmp rcx, r12
    jae .Lps_err
11: inc rcx
    jmp 1b
2:  # raw slice is [r13 .. rcx); allocate decoded buffer in arena (raw_len + 8 is always enough since \uXXXX is 6 bytes -> <=3 UTF-8 bytes, pair is 12 -> 4)
    mov r14, rcx                      # raw end (points to closing '"')
    mov rdi, r14
    sub rdi, r13
    add rdi, 8
    call av_alloc
    mov r15, rax                      # dst start
    mov rdx, rax                      # dst cursor
    mov rbx, r13                      # src cursor
.Lps_loop:
    cmp rbx, r14
    jae .Lps_ok
    movzx eax, byte ptr [rbx]
    cmp al, '\\'
    je .Lps_esc
    # Validate UTF-8 multi-byte sequence if al >= 0x80!
    test al, 0x80
    jnz .Lps_utf8
    mov [rdx], al
    inc rdx
    inc rbx
    jmp .Lps_loop
.Lps_utf8:
    # Strict UTF-8 validation (RFC 3629): reject overlong, surrogates, >0x10FFFF, truncated
    cmp al, 0xc2
    jb .Lps_err                       # 0x80..0xC1 invalid lead / overlong
    cmp al, 0xdf
    jbe .Lu2
    cmp al, 0xef
    jbe .Lu3
    cmp al, 0xf4
    jbe .Lu4
    jmp .Lps_err
.Lu2:
    lea rcx, [rbx + 2]
    cmp rcx, r14
    ja .Lps_err
    movzx ecx, byte ptr [rbx + 1]
    mov r8d, ecx
    and r8d, 0xc0
    cmp r8d, 0x80
    jne .Lps_err
    mov [rdx], al
    mov [rdx + 1], cl
    add rdx, 2
    add rbx, 2
    jmp .Lps_loop
.Lu3:
    lea rcx, [rbx + 3]
    cmp rcx, r14
    ja .Lps_err
    movzx ecx, byte ptr [rbx + 1]
    movzx r8d, byte ptr [rbx + 2]
    mov r9d, ecx
    and r9d, 0xc0
    cmp r9d, 0x80
    jne .Lps_err
    mov r9d, r8d
    and r9d, 0xc0
    cmp r9d, 0x80
    jne .Lps_err
    # Overlong E0 (<A0) and UTF-16 surrogates ED (>=A0)
    cmp al, 0xe0
    jne 31f
    cmp cl, 0xa0
    jb .Lps_err
31: cmp al, 0xed
    jne 32f
    cmp cl, 0xa0
    jae .Lps_err
32: mov [rdx], al
    mov [rdx + 1], cl
    mov [rdx + 2], r8b
    add rdx, 3
    add rbx, 3
    jmp .Lps_loop
.Lu4:
    lea rcx, [rbx + 4]
    cmp rcx, r14
    ja .Lps_err
    movzx ecx, byte ptr [rbx + 1]
    movzx r8d, byte ptr [rbx + 2]
    movzx r9d, byte ptr [rbx + 3]
    mov r10d, ecx
    and r10d, 0xc0
    cmp r10d, 0x80
    jne .Lps_err
    mov r10d, r8d
    and r10d, 0xc0
    cmp r10d, 0x80
    jne .Lps_err
    mov r10d, r9d
    and r10d, 0xc0
    cmp r10d, 0x80
    jne .Lps_err
    cmp al, 0xf0
    jne 41f
    cmp cl, 0x90
    jb .Lps_err
41: cmp al, 0xf4
    jne 42f
    cmp cl, 0x90
    jae .Lps_err
42: mov [rdx], al
    mov [rdx + 1], cl
    mov [rdx + 2], r8b
    mov [rdx + 3], r9b
    add rdx, 4
    add rbx, 4
    jmp .Lps_loop

.Lps_esc:
    inc rbx
    cmp rbx, r14
    jae .Lps_err
    movzx eax, byte ptr [rbx]
    inc rbx
    cmp al, '"'
    je .Le_put
    cmp al, '\\'
    je .Le_put
    cmp al, '/'
    je .Le_put
    cmp al, 'b'
    jne 51f
    mov al, 8
    jmp .Le_put
51: cmp al, 'f'
    jne 52f
    mov al, 12
    jmp .Le_put
52: cmp al, 'n'
    jne 53f
    mov al, 10
    jmp .Le_put
53: cmp al, 'r'
    jne 54f
    mov al, 13
    jmp .Le_put
54: cmp al, 't'
    jne 55f
    mov al, 9
    jmp .Le_put
55: cmp al, 'u'
    jne .Lps_err
    lea rcx, [rbx + 4]
    cmp rcx, r14
    ja .Lps_err
    mov rdi, rbx
    push rdx
    call jp_hex4
    pop rdx
    test eax, eax
    js .Lps_err
    add rbx, 4
    # Reject lone low surrogate 0xDC00..0xDFFF
    cmp eax, 0xdc00
    jb 56f
    cmp eax, 0xdfff
    jbe .Lps_err
56: # High surrogate 0xD800..0xDBFF MUST be followed by \uDC00..\uDFFF
    cmp eax, 0xd800
    jb 58f
    cmp eax, 0xdbff
    ja 58f
    lea rcx, [rbx + 6]
    cmp rcx, r14
    ja .Lps_err
    cmp byte ptr [rbx], '\\'
    jne .Lps_err
    cmp byte ptr [rbx + 1], 'u'
    jne .Lps_err
    mov r8d, eax                      # high surrogate
    lea rdi, [rbx + 2]
    push rdx
    push r8
    call jp_hex4
    pop r8
    pop rdx
    cmp eax, 0xdc00
    jb .Lps_err
    cmp eax, 0xdfff
    ja .Lps_err
    add rbx, 6
    sub r8d, 0xd800
    shl r8d, 10
    sub eax, 0xdc00
    add eax, r8d
    add eax, 0x10000
58: mov edi, eax
    mov rsi, rdx
    push rdx
    call jp_emit_utf8
    pop rdx
    add rdx, rax
    jmp .Lps_loop
.Le_put:
    mov [rdx], al
    inc rdx
    jmp .Lps_loop
.Lps_ok:
    lea rax, [r14 + 1]
    mov [rip + jp_cur], rax
    mov rax, r15
    sub rdx, r15
    jmp 9f
.Lps_err:
    mov rax, -1
    xor edx, edx
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Parse RFC 8259 value -> rax = JNode* or 0 on error
jp_parse_val:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    call jp_ws
    mov rbx, [rip + jp_cur]
    mov r12, [rip + jp_end]
    cmp rbx, r12
    jae .Lpv_err
    movzx eax, byte ptr [rbx]
    cmp al, '{'
    je .Lpv_obj
    cmp al, '['
    je .Lpv_arr
    cmp al, '"'
    je .Lpv_str
    cmp al, 't'
    je .Lpv_true
    cmp al, 'f'
    je .Lpv_false
    cmp al, 'n'
    je .Lpv_null
    cmp al, '-'
    je .Lpv_num
    sub eax, '0'
    cmp eax, 9
    jbe .Lpv_num
    jmp .Lpv_err

.Lpv_true:
    lea rax, [rbx + 4]
    cmp rax, r12
    ja .Lpv_err
    cmp dword ptr [rbx], 0x65757274   # "true"
    jne .Lpv_err
    mov [rip + jp_cur], rax
    mov edi, JNODE_SZ
    call av_alloc
    mov qword ptr [rax], J_TRUE
    jmp .Lpv_ret

.Lpv_false:
    lea rax, [rbx + 5]
    cmp rax, r12
    ja .Lpv_err
    cmp dword ptr [rbx], 0x736c6166   # "fals"
    jne .Lpv_err
    cmp byte ptr [rbx + 4], 'e'
    jne .Lpv_err
    mov [rip + jp_cur], rax
    mov edi, JNODE_SZ
    call av_alloc
    mov qword ptr [rax], J_FALSE
    jmp .Lpv_ret

.Lpv_null:
    lea rax, [rbx + 4]
    cmp rax, r12
    ja .Lpv_err
    cmp dword ptr [rbx], 0x6c6c756e   # "null"
    jne .Lpv_err
    mov [rip + jp_cur], rax
    mov edi, JNODE_SZ
    call av_alloc
    mov qword ptr [rax], J_NULL
    jmp .Lpv_ret

.Lpv_str:
    call jp_parse_str
    cmp rax, -1
    je .Lpv_err
    mov r13, rax
    mov r14, rdx
    mov edi, JNODE_SZ
    call av_alloc
    mov qword ptr [rax], J_STR
    mov [rax + 8], r13
    mov [rax + 16], r14
    jmp .Lpv_ret

.Lpv_num:
    # Strict RFC 8259 number: -? (0 | [1-9][0-9]*) (\.[0-9]+)? ([eE][+-]?[0-9]+)?
    mov r13, rbx                      # start
    cmp byte ptr [rbx], '-'
    jne 10f
    inc rbx
    cmp rbx, r12
    jae .Lpv_err
10: movzx eax, byte ptr [rbx]
    cmp al, '0'
    jne 11f
    inc rbx
    jmp 13f                           # leading 0 cannot be followed by another digit
11: cmp al, '1'
    jb .Lpv_err
    cmp al, '9'
    ja .Lpv_err
    inc rbx
12: cmp rbx, r12
    jae 13f
    movzx eax, byte ptr [rbx]
    sub eax, '0'
    cmp eax, 9
    ja 13f
    inc rbx
    jmp 12b
13: # optional fraction
    cmp rbx, r12
    jae 15f
    cmp byte ptr [rbx], '.'
    jne 15f
    inc rbx
    cmp rbx, r12
    jae .Lpv_err
    movzx eax, byte ptr [rbx]
    sub eax, '0'
    cmp eax, 9
    ja .Lpv_err                       # must have >= 1 digit after '.'
    inc rbx
14: cmp rbx, r12
    jae 15f
    movzx eax, byte ptr [rbx]
    sub eax, '0'
    cmp eax, 9
    ja 15f
    inc rbx
    jmp 14b
15: # optional exponent
    cmp rbx, r12
    jae 17f
    movzx eax, byte ptr [rbx]
    or eax, 0x20
    cmp al, 'e'
    jne 17f
    inc rbx
    cmp rbx, r12
    jae .Lpv_err
    movzx eax, byte ptr [rbx]
    cmp al, '+'
    je 151f
    cmp al, '-'
    jne 152f
151: inc rbx
    cmp rbx, r12
    jae .Lpv_err
152: movzx eax, byte ptr [rbx]
    sub eax, '0'
    cmp eax, 9
    ja .Lpv_err                       # must have >= 1 exponent digit
    inc rbx
16: cmp rbx, r12
    jae 17f
    movzx eax, byte ptr [rbx]
    sub eax, '0'
    cmp eax, 9
    ja 17f
    inc rbx
    jmp 16b
17: mov [rip + jp_cur], rbx
    sub rbx, r13                      # lexeme len
    mov edi, JNODE_SZ
    call av_alloc
    mov qword ptr [rax], J_NUM
    mov [rax + 8], r13
    mov [rax + 16], rbx
    jmp .Lpv_ret

.Lpv_arr:
    mov rax, [rip + jp_depth]
    cmp rax, MAX_JDEPTH
    jae .Lpv_err
    inc qword ptr [rip + jp_depth]
    inc rbx
    mov [rip + jp_cur], rbx
    call jp_ws
    # Linked list of elements: node{val(8), next(8)}
    xor r13d, r13d                    # head
    xor r14d, r14d                    # tail
    xor r15d, r15d                    # count
    mov rax, [rip + jp_cur]
    cmp rax, r12
    jae .Lpv_arr_err
    cmp byte ptr [rax], ']'
    jne 21f
    inc rax
    mov [rip + jp_cur], rax
    jmp 25f
21: call jp_parse_val
    test rax, rax
    jz .Lpv_arr_err
    mov [rsp], rax
    mov edi, 16
    call av_alloc
    mov rcx, [rsp]
    mov [rax], rcx
    mov qword ptr [rax + 8], 0
    test r13, r13
    jnz 22f
    mov r13, rax
    jmp 23f
22: mov [r14 + 8], rax
23: mov r14, rax
    inc r15
    call jp_ws
    mov rax, [rip + jp_cur]
    cmp rax, r12
    jae .Lpv_arr_err
    cmp byte ptr [rax], ']'
    je 24f
    cmp byte ptr [rax], ','
    jne .Lpv_arr_err
    inc rax
    mov [rip + jp_cur], rax
    jmp 21b
24: inc rax
    mov [rip + jp_cur], rax
25: dec qword ptr [rip + jp_depth]
    # Flatten linked list into contiguous JNode* array for O(1) rotated indexing!
    xor ebx, ebx
    test r15, r15
    jz 27f
    mov rdi, r15
    shl rdi, 3
    call av_alloc
    mov rbx, rax
    xor ecx, ecx
    mov rdx, r13
26: test rdx, rdx
    jz 27f
    mov r8, [rdx]
    mov [rbx + rcx*8], r8
    mov rdx, [rdx + 8]
    inc rcx
    jmp 26b
27: mov edi, JNODE_SZ
    call av_alloc
    mov qword ptr [rax], J_ARR
    mov [rax + 8], rbx
    mov [rax + 16], r15
    jmp .Lpv_ret
.Lpv_arr_err:
    dec qword ptr [rip + jp_depth]
    jmp .Lpv_err

.Lpv_obj:
    mov rax, [rip + jp_depth]
    cmp rax, MAX_JDEPTH
    jae .Lpv_err
    inc qword ptr [rip + jp_depth]
    inc rbx
    mov [rip + jp_cur], rbx
    call jp_ws
    # Linked list of members: {key_p(8), key_l(8), val(8), next(8)}
    xor r13d, r13d                    # head
    xor r14d, r14d                    # tail
    xor r15d, r15d                    # count
    mov rax, [rip + jp_cur]
    cmp rax, r12
    jae .Lpv_obj_err
    cmp byte ptr [rax], '}'
    jne 31f
    inc rax
    mov [rip + jp_cur], rax
    jmp 35f
31: call jp_ws
    call jp_parse_str
    cmp rax, -1
    je .Lpv_obj_err
    mov [rsp], rax                    # key_p
    mov [rsp + 8], rdx                # key_l
    call jp_ws
    mov rax, [rip + jp_cur]
    cmp rax, r12
    jae .Lpv_obj_err
    cmp byte ptr [rax], ':'
    jne .Lpv_obj_err
    inc rax
    mov [rip + jp_cur], rax
    call jp_parse_val
    test rax, rax
    jz .Lpv_obj_err
    mov [rsp + 16], rax               # val
    mov edi, 32
    call av_alloc
    mov rcx, [rsp]
    mov [rax], rcx
    mov rcx, [rsp + 8]
    mov [rax + 8], rcx
    mov rcx, [rsp + 16]
    mov [rax + 16], rcx
    mov qword ptr [rax + 24], 0
    test r13, r13
    jnz 32f
    mov r13, rax
    jmp 33f
32: mov [r14 + 24], rax
33: mov r14, rax
    inc r15
    call jp_ws
    mov rax, [rip + jp_cur]
    cmp rax, r12
    jae .Lpv_obj_err
    cmp byte ptr [rax], '}'
    je 34f
    cmp byte ptr [rax], ','
    jne .Lpv_obj_err
    inc rax
    mov [rip + jp_cur], rax
    jmp 31b
34: inc rax
    mov [rip + jp_cur], rax
35: dec qword ptr [rip + jp_depth]
    mov edi, JNODE_SZ
    call av_alloc
    mov qword ptr [rax], J_OBJ
    mov [rax + 8], r13
    mov [rax + 16], r15
    jmp .Lpv_ret
.Lpv_obj_err:
    dec qword ptr [rip + jp_depth]
.Lpv_err:
    xor eax, eax
.Lpv_ret:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_json_dom_parse(rdi = ptr, rsi = len) -> rax = JNode* or 0 on invalid JSON
.globl av_json_dom_parse
av_json_dom_parse:
    push rbx
    mov [rip + jp_cur], rdi
    lea rax, [rdi + rsi]
    mov [rip + jp_end], rax
    mov qword ptr [rip + jp_depth], 0
    call jp_parse_val
    test rax, rax
    jz 9f
    mov rbx, rax
    call jp_ws
    mov rax, [rip + jp_cur]
    cmp rax, [rip + jp_end]
    jne 8f                            # reject trailing garbage!
    mov rax, rbx
    jmp 9f
8:  xor eax, eax
9:  pop rbx
    ret

# Emit JSON string (rdi = ptr, rsi = len) directly to av_out with RFC 8259 escaping
# (handles embedded NUL bytes too!)
emit_json_str_exact:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov dil, '"'
    call av_out_char
    xor r13d, r13d                    # index
    xor ecx, ecx                      # clean run start
1:  cmp r13, r12
    jae 7f
    movzx eax, byte ptr [rbx + r13]
    cmp al, '"'
    je 2f
    cmp al, '\\'
    je 2f
    cmp al, 0x20
    jb 2f
    inc r13
    jmp 1b
2:  # flush clean run [rcx .. r13)
    cmp r13, rcx
    jbe 21f
    push rcx
    lea rdi, [rbx + rcx]
    mov rsi, r13
    sub rsi, rcx
    call av_out
    pop rcx
21: movzx eax, byte ptr [rbx + r13]
    cmp al, '"'
    jne 31f
    strlit rdi, rsi, "\\\""
    call av_out
    jmp 6f
31: cmp al, '\\'
    jne 32f
    strlit rdi, rsi, "\\\\"
    call av_out
    jmp 6f
32: cmp al, 8
    jne 33f
    strlit rdi, rsi, "\\b"
    call av_out
    jmp 6f
33: cmp al, 12
    jne 34f
    strlit rdi, rsi, "\\f"
    call av_out
    jmp 6f
34: cmp al, 10
    jne 35f
    strlit rdi, rsi, "\\n"
    call av_out
    jmp 6f
35: cmp al, 13
    jne 36f
    strlit rdi, rsi, "\\r"
    call av_out
    jmp 6f
36: cmp al, 9
    jne 37f
    strlit rdi, rsi, "\\t"
    call av_out
    jmp 6f
37: # \u00XX for remaining control chars 0x00..0x1F
    push rax
    strlit rdi, rsi, "\\u00"
    call av_out
    pop rax
    mov edx, eax
    shr edx, 4
    lea r8, [rip + hex_digits]
    movzx edi, byte ptr [r8 + rdx]
    push rax
    call av_out_char
    pop rax
    and eax, 15
    lea r8, [rip + hex_digits]
    movzx edi, byte ptr [r8 + rax]
    call av_out_char
6:  inc r13
    mov rcx, r13
    jmp 1b
7:  cmp r13, rcx
    jbe 8f
    lea rdi, [rbx + rcx]
    mov rsi, r13
    sub rsi, rcx
    call av_out
8:  mov dil, '"'
    call av_out_char
    pop r13
    pop r12
    pop rbx
    ret

.section .rodata
hex_digits: .ascii "0123456789abcdef"
.text

# av_json_dom_emit(rdi = JNode*, rsi = k (or -1 for no array reorder))
# Writes full JSON to av_out; when k >= 0, reverses every array and rotates right by (k % n)!
.globl av_json_dom_emit
av_json_dom_emit:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16                       # [0]=r (k%n), [8]=node
    mov rbx, rdi                      # node
    mov r12, rsi                      # k
    mov rax, [rbx]                    # type
    cmp rax, J_NULL
    je .Le_null
    cmp rax, J_FALSE
    je .Le_false
    cmp rax, J_TRUE
    je .Le_true
    cmp rax, J_NUM
    je .Le_num
    cmp rax, J_STR
    je .Le_str
    cmp rax, J_ARR
    je .Le_arr
    cmp rax, J_OBJ
    je .Le_obj
    jmp .Le_ret

.Le_null:
    strlit rdi, rsi, "null"
    call av_out
    jmp .Le_ret
.Le_false:
    strlit rdi, rsi, "false"
    call av_out
    jmp .Le_ret
.Le_true:
    strlit rdi, rsi, "true"
    call av_out
    jmp .Le_ret
.Le_num:
    mov rdi, [rbx + 8]
    mov rsi, [rbx + 16]
    call av_out
    jmp .Le_ret
.Le_str:
    mov rdi, [rbx + 8]
    mov rsi, [rbx + 16]
    call emit_json_str_exact
    jmp .Le_ret

.Le_arr:
    mov dil, '['
    call av_out_char
    mov r13, [rbx + 8]                # JNode** items
    mov r14, [rbx + 16]               # n
    test r14, r14
    jz 29f
    # compute r = (k >= 0) ? (k % n) : -1
    mov qword ptr [rsp], -1
    test r12, r12
    js 20f
    mov rax, r12
    xor edx, edx
    div r14
    mov [rsp], rdx                    # r = k % n
20: xor r15d, r15d                    # j = 0..n-1
21: cmp r15, r14
    jae 29f
    test r15, r15
    jz 22f
    mov dil, ','
    call av_out_char
22: mov rcx, [rsp]                    # r
    test rcx, rcx
    js 23f                            # no reorder
    # from = (j < r) ? (n - r + j) : (j - r); idx = n - 1 - from
    mov rax, r15
    sub rax, rcx
    jns 221f
    add rax, r14
221: mov rdx, r14
    dec rdx
    sub rdx, rax                      # idx = n - 1 - from
    jmp 24f
23: mov rdx, r15
24: mov rdi, [r13 + rdx*8]
    mov rsi, r12
    call av_json_dom_emit
    inc r15
    jmp 21b
29: mov dil, ']'
    call av_out_char
    jmp .Le_ret

.Le_obj:
    mov dil, '{'
    call av_out_char
    mov r13, [rbx + 8]                # linked list head
    xor r14d, r14d                    # emitted count
31: test r13, r13
    jz 39f
    test r14, r14
    jz 32f
    mov dil, ','
    call av_out_char
32: mov rdi, [r13]
    mov rsi, [r13 + 8]
    call emit_json_str_exact
    mov dil, ':'
    call av_out_char
    mov rdi, [r13 + 16]
    mov rsi, r12
    call av_json_dom_emit
    inc r14
    mov r13, [r13 + 24]
    jmp 31b
39: mov dil, '}'
    call av_out_char
.Le_ret:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
