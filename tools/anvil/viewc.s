# ============================================================================
#  tools/anvil/viewc.s - Pure x86-64 Assembly AOT Template Compiler
#  Compiles resources/views/**/*.html directly into x86-64 assembly
#  (storage/framework/views/compiled_views.s) with zero external interpreters.
# ============================================================================
.include "common.inc"

.equ SEP_SIZE,  40                    # [0]=pos, [8]=kind, [16]=arg_s, [24]=arg_l, [32]=after
.equ MAX_SEPS,  32

.bss
.balign 16
vc_ro_fp:   .skip 8
vc_ro_ptr:  .skip 8
vc_ro_len:  .skip 8
vc_tx_fp:   .skip 8
vc_tx_ptr:  .skip 8
vc_tx_len:  .skip 8
vc_rg_fp:   .skip 8
vc_rg_ptr:  .skip 8
vc_rg_len:  .skip 8
vc_id:      .skip 8
vc_lbl:     .skip 8
vc_count:   .skip 8

.section .rodata
.balign 8
vc_openers:
    .quad .Lo_if, .Lo_unless, .Lo_isset, .Lo_empty, .Lo_auth, .Lo_guest
    .quad .Lo_can, .Lo_cannot, .Lo_error, .Lo_foreach, .Lo_forelse, 0
vc_closers:
    .quad .Lc_if, .Lc_unless, .Lc_isset, .Lc_empty, .Lc_auth, .Lc_guest
    .quad .Lc_can, .Lc_cannot, .Lc_error, .Lc_foreach, .Lc_forelse, 0
vc_conds:
    .quad .Lo_if, .Lo_unless, .Lo_isset, .Lo_empty, .Lo_auth, .Lo_guest
    .quad .Lo_can, .Lo_cannot, .Lo_error, 0
vc_attrs_kw:
    .quad .La_chk, .La_sel, .La_dis, .La_ro, .La_req, 0
vc_attrs_val:
    .quad .Lv_chk, .Lv_sel, .Lv_dis, .Lv_ro, .Lv_req, 0

.Lo_if:      .asciz "@if("
.Lo_unless:  .asciz "@unless("
.Lo_isset:   .asciz "@isset("
.Lo_empty:   .asciz "@empty("
.Lo_auth:    .asciz "@auth"
.Lo_guest:   .asciz "@guest"
.Lo_can:     .asciz "@can("
.Lo_cannot:  .asciz "@cannot("
.Lo_error:   .asciz "@error("
.Lo_foreach: .asciz "@foreach("
.Lo_forelse: .asciz "@forelse("

.Lc_if:      .asciz "@endif"
.Lc_unless:  .asciz "@endunless"
.Lc_isset:   .asciz "@endisset"
.Lc_empty:   .asciz "@endempty"
.Lc_auth:    .asciz "@endauth"
.Lc_guest:   .asciz "@endguest"
.Lc_can:     .asciz "@endcan"
.Lc_cannot:  .asciz "@endcannot"
.Lc_error:   .asciz "@enderror"
.Lc_foreach: .asciz "@endforeach"
.Lc_forelse: .asciz "@endforelse"

.La_chk:     .asciz "@checked("
.La_sel:     .asciz "@selected("
.La_dis:     .asciz "@disabled("
.La_ro:      .asciz "@readonly("
.La_req:     .asciz "@required("
.Lv_chk:     .asciz " checked"
.Lv_sel:     .asciz " selected"
.Lv_dis:     .asciz " disabled"
.Lv_ro:      .asciz " readonly"
.Lv_req:     .asciz " required"

.text

# vc_is_word(dil = byte) -> eax = 1 if [A-Za-z0-9_]
vc_is_word:
    cmp dil, '_'
    je 1f
    cmp dil, '0'
    jb 0f
    cmp dil, '9'
    jbe 1f
    cmp dil, 'A'
    jb 0f
    cmp dil, 'Z'
    jbe 1f
    cmp dil, 'a'
    jb 0f
    cmp dil, 'z'
    jbe 1f
0:  xor eax, eax
    ret
1:  mov eax, 1
    ret

# vc_at_kw(rdi=src, rsi=pos, rdx=end, rcx=kw_cstr) -> rax = kw_len if matched, else 0
afn vc_at_kw
    mov rbx, rdi                      # src
    mov r12, rsi                      # pos
    mov r13, rdx                      # end
    mov r14, rcx                      # kw
    mov rdi, r14
    call strlen@PLT
    mov r15, rax                      # kw_len
    mov rax, r12
    add rax, r15
    cmp rax, r13
    ja 8f
    lea rdi, [rbx + r12]
    mov rsi, r14
    mov rdx, r15
    call memcmp@PLT
    test eax, eax
    jnz 8f
    # If kw ends with '(', match immediately
    cmp byte ptr [r14 + r15 - 1], '('
    je 7f
    mov rax, r12
    add rax, r15
    cmp rax, r13
    jae 7f
    movzx edi, byte ptr [rbx + rax]
    call vc_is_word
    test eax, eax
    jnz 8f
7:  mov rax, r15
    aret
8:  xor eax, eax
    aret

# vc_find_sub(rdi=src, rsi=start, rdx=end, rcx=needle_cstr) -> rax = pos or -1
afn vc_find_sub
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov rdi, r14
    call strlen@PLT
    mov r15, rax
    test r15, r15
    jz 8f
    mov rax, r13
    sub rax, r12
    cmp rax, r15
    jb 8f
    mov rbp, r13
    sub rbp, r15
1:  cmp r12, rbp
    ja 8f
    mov al, [r14]
    cmp [rbx + r12], al
    jne 2f
    lea rdi, [rbx + r12]
    mov rsi, r14
    mov rdx, r15
    call memcmp@PLT
    test eax, eax
    jz 7f
2:  inc r12
    jmp 1b
7:  mov rax, r12
    aret
8:  mov rax, -1
    aret

# vc_parse_paren(rdi=src, rsi=pos, rdx=end, rcx=&arg_end) -> rax = after_pos
afn vc_parse_paren
    mov rbx, rdi                      # src
    mov r12, rsi                      # i
    mov r13, rdx                      # end
    mov r14, rcx                      # &arg_end
    mov r15d, 1                       # depth
1:  cmp r12, r13
    jae 8f
    movzx eax, byte ptr [rbx + r12]
    cmp al, 39                        # '\''
    je 2f
    cmp al, '"'
    je 2f
    cmp al, '('
    jne 3f
    inc r15d
    inc r12
    jmp 1b
3:  cmp al, ')'
    jne 4f
    dec r15d
    jz 7f
    inc r12
    jmp 1b
4:  inc r12
    jmp 1b
2:  mov cl, al                        # quote char
    inc r12
21: cmp r12, r13
    jae 8f
    mov al, [rbx + r12]
    cmp al, '\\'
    jne 22f
    add r12, 2
    jmp 21b
22: cmp al, cl
    jne 23f
    inc r12
    jmp 1b
23: inc r12
    jmp 21b
7:  test r14, r14
    jz 71f
    mov [r14], r12
71: lea rax, [r12 + 1]
    aret
8:  test r14, r14
    jz 81f
    mov [r14], r13
81: mov rax, r13
    aret

# vc_split_comma(rdi=p, rsi=len) -> rax = offset of top-level ',' or -1
afn vc_split_comma
    mov rbx, rdi
    mov r12, rsi
    xor r13d, r13d                    # i
    xor r14d, r14d                    # depth
1:  cmp r13, r12
    jae 8f
    movzx eax, byte ptr [rbx + r13]
    cmp al, 39
    je 2f
    cmp al, '"'
    je 2f
    cmp al, '('
    jne 3f
    inc r14d
    inc r13
    jmp 1b
3:  cmp al, ')'
    jne 4f
    test r14d, r14d
    jz 31f
    dec r14d
31: inc r13
    jmp 1b
4:  cmp al, ','
    jne 5f
    test r14d, r14d
    jz 7f
5:  inc r13
    jmp 1b
2:  mov cl, al
    inc r13
21: cmp r13, r12
    jae 8f
    mov al, [rbx + r13]
    cmp al, '\\'
    jne 22f
    add r13, 2
    jmp 21b
22: cmp al, cl
    jne 23f
    inc r13
    jmp 1b
23: inc r13
    jmp 21b
7:  mov rax, r13
    aret
8:  mov rax, -1
    aret

# vc_trim(rdi=p, rsi=len) -> rax=trimmed_p, rdx=trimmed_len
vc_trim:
    mov rax, rdi
    mov rdx, rsi
1:  test rdx, rdx
    jz 3f
    movzx ecx, byte ptr [rax]
    cmp cl, ' '
    je 11f
    cmp cl, 9
    je 11f
    cmp cl, 10
    je 11f
    cmp cl, 13
    je 11f
    jmp 2f
11: inc rax
    dec rdx
    jmp 1b
2:  test rdx, rdx
    jz 3f
    movzx ecx, byte ptr [rax + rdx - 1]
    cmp cl, ' '
    je 21f
    cmp cl, 9
    je 21f
    cmp cl, 10
    je 21f
    cmp cl, 13
    je 21f
    jmp 3f
21: dec rdx
    jmp 2b
3:  ret

# vc_unquote(rdi=p, rsi=len) -> rax=p, rdx=len
vc_unquote:
    call vc_trim
    cmp rdx, 2
    jb 9f
    mov cl, [rax]
    cmp cl, 39
    je 1f
    cmp cl, '"'
    jne 9f
1:  cmp byte ptr [rax + rdx - 1], cl
    jne 9f
    inc rax
    sub rdx, 2
9:  ret

# vc_add_bytes(rdi=data, rsi=len) -> rax = id (writes .Lcvd_<id> into vc_ro_fp)
afn vc_add_bytes
    mov rbx, rdi                      # data
    mov r12, rsi                      # len
    inc qword ptr [rip + vc_id]
    mov r13, [rip + vc_id]            # id
    mov r14, [rip + vc_ro_fp]
    mov rdi, r14
    lit rsi, ".Lcvd_%ld:\n"
    mov rdx, r13
    xor eax, eax
    call fprintf@PLT
    xor r15d, r15d                    # off
1:  cmp r15, r12
    jae 3f
    mov rdi, r14
    lit rsi, "    .byte "
    xor eax, eax
    call fprintf@PLT
    xor ebp, ebp                      # col (0..15)
2:  cmp r15, r12
    jae 29f
    cmp ebp, 16
    jae 29f
    test ebp, ebp
    jz 21f
    mov edi, ','
    mov rsi, r14
    call fputc@PLT
21: mov rdi, r14
    lit rsi, "%u"
    movzx edx, byte ptr [rbx + r15]
    xor eax, eax
    call fprintf@PLT
    inc r15
    inc ebp
    jmp 2b
29: mov edi, 10
    mov rsi, r14
    call fputc@PLT
    jmp 1b
3:  mov rdi, r14
    lit rsi, "    .byte 0\n"
    xor eax, eax
    call fprintf@PLT
    mov rax, r13
    aret

# vc_emit_lit(rdi=out_fp, rsi=p, rdx=len)
afn vc_emit_lit
    test rdx, rdx
    jz 9f
    mov rbx, rdi
    mov r12, rdx
    mov rdi, rsi
    mov rsi, rdx
    call vc_add_bytes
    mov rdi, rbx
    lit rsi, "    lea rdi, [rip + .Lcvd_%ld]\n    mov esi, %ld\n    call av_out\n"
    mov rdx, rax
    mov rcx, r12
    xor eax, eax
    call fprintf@PLT
9:  aret

# vc_emit_call(rdi=out_fp, rsi=fn_cstr, rdx=p, rcx=len)
afn vc_emit_call
    mov rbx, rdi
    mov r12, rsi
    mov r13, rcx
    mov rdi, rdx
    mov rsi, rcx
    call vc_add_bytes
    mov rdi, rbx
    lit rsi, "    lea rdi, [rip + .Lcvd_%ld]\n    mov esi, %ld\n    call %s\n"
    mov rdx, rax
    mov rcx, r13
    mov r8, r12
    xor eax, eax
    call fprintf@PLT
    aret

# vc_scan_block(rdi=src, rsi=start, rdx=end, rcx=seps_buf, r8=&sep_cnt, r9=&close_len) -> rax=close_pos
afn vc_scan_block, 64
    # [0]=seps_buf, [8]=&sep_cnt, [16]=&close_len, [24]=arg_end, [32]=depth
    mov rbx, rdi                      # src
    mov r12, rsi                      # i
    mov r13, rdx                      # end
    mov [rsp + 0], rcx
    mov [rsp + 8], r8
    mov [rsp + 16], r9
    mov qword ptr [r8], 0
    mov qword ptr [r9], 0
    mov qword ptr [rsp + 32], 0       # depth = 0
1:  cmp r12, r13
    jae 9f
    movzx eax, byte ptr [rbx + r12]
    cmp al, '{'
    jne 2f
    # Skip {{-- ... --}}
    mov rax, r13
    sub rax, r12
    cmp rax, 4
    jb 19f
    cmp dword ptr [rbx + r12], 0x2d2d7b7b  # "{{--" little-endian
    jne 19f
    mov rdi, rbx
    lea rsi, [r12 + 4]
    mov rdx, r13
    lit rcx, "--}}"
    call vc_find_sub
    test rax, rax
    js 9f
    lea r12, [rax + 4]
    jmp 1b
19: inc r12
    jmp 1b
2:  cmp al, '@'
    jne 19b
    # Skip @@ and @{{
    lea rax, [r12 + 1]
    cmp rax, r13
    jae 19b
    cmp byte ptr [rbx + r12 + 1], '@'
    je 20f
    lea rax, [r12 + 2]
    cmp rax, r13
    jae 21f
    cmp word ptr [rbx + r12 + 1], 0x7b7b   # "{{"
    jne 21f
20: add r12, 2
    jmp 1b
21: # Check closers
    lea r14, [rip + vc_closers]
22: mov rcx, [r14]
    test rcx, rcx
    jz 3f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vc_at_kw
    test rax, rax
    jnz 23f
    add r14, 8
    jmp 22b
23: cmp qword ptr [rsp + 32], 0
    jne 24f
    mov rcx, [rsp + 16]
    mov [rcx], rax                    # *close_len = kw_len
    mov rax, r12                      # return close_pos
    aret
24: dec qword ptr [rsp + 32]
    add r12, rax
    jmp 1b
3:  # If depth == 0, check @elseif(, @else, @empty (not @empty()
    cmp qword ptr [rsp + 32], 0
    jne 4f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@elseif("
    call vc_at_kw
    test rax, rax
    jz 31f
    mov rdi, rbx
    lea rsi, [r12 + 8]
    mov rdx, r13
    lea rcx, [rsp + 24]
    call vc_parse_paren               # rax = after
    mov r15, rax
    mov rcx, [rsp + 8]
    mov rdx, [rcx]
    cmp rdx, MAX_SEPS
    jae 301f
    imul rdi, rdx, SEP_SIZE
    add rdi, [rsp + 0]
    mov [rdi + 0], r12                # pos
    mov qword ptr [rdi + 8], 1        # kind = elseif
    lea rsi, [r12 + 8]
    mov [rdi + 16], rsi               # arg_start
    mov r8, [rsp + 24]
    sub r8, rsi
    mov [rdi + 24], r8                # arg_len
    mov [rdi + 32], r15               # after
    inc qword ptr [rcx]
301: mov r12, r15
    jmp 1b
31: mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@else"
    call vc_at_kw
    test rax, rax
    jz 32f
    mov rcx, [rsp + 8]
    mov rdx, [rcx]
    cmp rdx, MAX_SEPS
    jae 311f
    imul rdi, rdx, SEP_SIZE
    add rdi, [rsp + 0]
    mov [rdi + 0], r12
    mov qword ptr [rdi + 8], 2        # kind = else
    mov qword ptr [rdi + 16], 0
    mov qword ptr [rdi + 24], 0
    lea rax, [r12 + 5]
    mov [rdi + 32], rax
    inc qword ptr [rcx]
311: add r12, 5
    jmp 1b
32: mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@empty"
    call vc_at_kw
    test rax, rax
    jz 4f
    lea rcx, [r12 + 6]
    cmp rcx, r13
    jae 321f
    cmp byte ptr [rbx + rcx], '('
    je 4f                             # @empty(...) is an opener, not @forelse separator
321: mov rcx, [rsp + 8]
    mov rdx, [rcx]
    cmp rdx, MAX_SEPS
    jae 322f
    imul rdi, rdx, SEP_SIZE
    add rdi, [rsp + 0]
    mov [rdi + 0], r12
    mov qword ptr [rdi + 8], 3        # kind = empty
    mov qword ptr [rdi + 16], 0
    mov qword ptr [rdi + 24], 0
    lea rax, [r12 + 6]
    mov [rdi + 32], rax
    inc qword ptr [rcx]
322: add r12, 6
    jmp 1b
4:  # Check openers
    lea r14, [rip + vc_openers]
41: mov rcx, [r14]
    test rcx, rcx
    jz 19b
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vc_at_kw
    test rax, rax
    jnz 42f
    add r14, 8
    jmp 41b
42: inc qword ptr [rsp + 32]
    mov rcx, [r14]
    cmp byte ptr [rcx + rax - 1], '('
    jne 43f
    mov rdi, rbx
    lea rsi, [r12 + rax]
    mov rdx, r13
    xor ecx, ecx
    call vc_parse_paren
    mov r12, rax
    jmp 1b
43: add r12, rax
    cmp r12, r13
    jae 1b
    cmp byte ptr [rbx + r12], '('
    jne 1b
    mov rdi, rbx
    lea rsi, [r12 + 1]
    mov rdx, r13
    xor ecx, ecx
    call vc_parse_paren
    mov r12, rax
    jmp 1b
9:  mov rax, r13
    aret

# vc_compile_span(rdi=out_fp, rsi=src, rdx=start, rcx=end)
afn vc_compile_span, 1440
    # [0..1279] seps[32*40], [1280]=sep_cnt, [1288]=close_len, [1296]=arg_end
    # [1304]=out_fp, [1312]=lit_start, [1320]=cond_idx, [1328]=l_end, [1336]=l_next
    # [1344]=close_pos, [1352]=body_start, [1360]=arg_start, [1368]=arg_len
    # [1376]=l_loop, [1384]=l_done, [1392]=l_after, [1400]=empty_sep_ptr
    mov [rsp + 1304], rdi             # out_fp
    mov rbx, rsi                      # src
    mov r12, rdx                      # pos
    mov r13, rcx                      # end
    mov [rsp + 1312], rdx             # lit_start

.Lsp_loop:
    cmp r12, r13
    jae .Lsp_done
    movzx eax, byte ptr [rbx + r12]
    cmp al, '{'
    jne .Lsp_chk_at

    # {{-- ... --}}
    mov rax, r13
    sub rax, r12
    cmp rax, 4
    jb 10f
    cmp dword ptr [rbx + r12], 0x2d2d7b7b
    jne 10f
    # flush lit
    mov rdx, r12
    sub rdx, [rsp + 1312]
    mov rsi, [rsp + 1312]
    add rsi, rbx
    mov rdi, [rsp + 1304]
    call vc_emit_lit
    mov rdi, rbx
    lea rsi, [r12 + 4]
    mov rdx, r13
    lit rcx, "--}}"
    call vc_find_sub
    test rax, rax
    js 101f
    lea r12, [rax + 4]
    jmp 102f
101: mov r12, r13
102: mov [rsp + 1312], r12
    jmp .Lsp_loop

10: # {{ ... }}
    mov rax, r13
    sub rax, r12
    cmp rax, 2
    jb 11f
    cmp word ptr [rbx + r12], 0x7b7b
    jne 11f
    mov rdi, rbx
    lea rsi, [r12 + 2]
    mov rdx, r13
    lit rcx, "}}"
    call vc_find_sub
    test rax, rax
    js 11f
    mov r14, rax                      # close }}
    mov rdx, r12
    sub rdx, [rsp + 1312]
    mov rsi, [rsp + 1312]
    add rsi, rbx
    mov rdi, [rsp + 1304]
    call vc_emit_lit
    mov rdi, [rsp + 1304]
    lit rsi, "av_cv_echo"
    lea rdx, [rbx + r12 + 2]
    mov rcx, r14
    sub rcx, r12
    sub rcx, 2
    call vc_emit_call
    lea r12, [r14 + 2]
    mov [rsp + 1312], r12
    jmp .Lsp_loop

11: # {!! ... !!}
    mov rax, r13
    sub rax, r12
    cmp rax, 3
    jb 12f
    cmp byte ptr [rbx + r12 + 1], '!'
    jne 12f
    cmp byte ptr [rbx + r12 + 2], '!'
    jne 12f
    mov rdi, rbx
    lea rsi, [r12 + 3]
    mov rdx, r13
    lit rcx, "!!}"
    call vc_find_sub
    test rax, rax
    js 12f
    mov r14, rax
    mov rdx, r12
    sub rdx, [rsp + 1312]
    mov rsi, [rsp + 1312]
    add rsi, rbx
    mov rdi, [rsp + 1304]
    call vc_emit_lit
    mov rdi, [rsp + 1304]
    lit rsi, "av_cv_raw"
    lea rdx, [rbx + r12 + 3]
    mov rcx, r14
    sub rcx, r12
    sub rcx, 3
    call vc_emit_call
    lea r12, [r14 + 3]
    mov [rsp + 1312], r12
    jmp .Lsp_loop
12: inc r12
    jmp .Lsp_loop

.Lsp_chk_at:
    cmp al, '@'
    jne 12b

    # @@ -> '@'
    lea rax, [r12 + 1]
    cmp rax, r13
    jae 12b
    cmp byte ptr [rbx + r12 + 1], '@'
    jne 13f
    mov rdx, r12
    sub rdx, [rsp + 1312]
    mov rsi, [rsp + 1312]
    add rsi, rbx
    mov rdi, [rsp + 1304]
    call vc_emit_lit
    mov rdi, [rsp + 1304]
    lit rsi, "@"
    mov edx, 1
    call vc_emit_lit
    add r12, 2
    mov [rsp + 1312], r12
    jmp .Lsp_loop

13: # @{{ -> '{{'
    lea rax, [r12 + 2]
    cmp rax, r13
    jae 14f
    cmp word ptr [rbx + r12 + 1], 0x7b7b
    jne 14f
    mov rdx, r12
    sub rdx, [rsp + 1312]
    mov rsi, [rsp + 1312]
    add rsi, rbx
    mov rdi, [rsp + 1304]
    call vc_emit_lit
    mov rdi, [rsp + 1304]
    lit rsi, "{{"
    mov edx, 2
    call vc_emit_lit
    add r12, 3
    mov [rsp + 1312], r12
    jmp .Lsp_loop

14: # Check conditionals: @if(0), @unless(1), @isset(2), @empty(3), @auth(4), @guest(5), @can(6), @cannot(7), @error(8)
    xor r14d, r14d
    lea r15, [rip + vc_conds]
141: mov rcx, [r15 + r14*8]
    test rcx, rcx
    jz 20f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vc_at_kw
    test rax, rax
    jnz 142f
    inc r14
    jmp 141b
142: mov [rsp + 1320], r14            # cond_idx
    mov r15, rax                      # kw_len
    # Flush lit
    mov rdx, r12
    sub rdx, [rsp + 1312]
    mov rsi, [rsp + 1312]
    add rsi, rbx
    mov rdi, [rsp + 1304]
    call vc_emit_lit
    # Parse paren if kw ends with '(' or next char is '('
    lea rcx, [rip + vc_conds]
    mov rcx, [rcx + r14*8]
    cmp byte ptr [rcx + r15 - 1], '('
    je 143f
    mov qword ptr [rsp + 1360], 0
    mov qword ptr [rsp + 1368], 0
    lea rax, [r12 + r15]
    mov [rsp + 1352], rax
    cmp rax, r13
    jae 144f
    cmp byte ptr [rbx + rax], '('
    jne 144f
    lea rdi, [rax + 1]
    mov [rsp + 1360], rdi
    mov rsi, rdi
    mov rdi, rbx
    mov rdx, r13
    lea rcx, [rsp + 1296]
    call vc_parse_paren
    mov [rsp + 1352], rax
    mov rax, [rsp + 1296]
    sub rax, [rsp + 1360]
    mov [rsp + 1368], rax
    jmp 144f
143: lea rax, [r12 + r15]
    mov [rsp + 1360], rax
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r13
    lea rcx, [rsp + 1296]
    call vc_parse_paren
    mov [rsp + 1352], rax
    mov rax, [rsp + 1296]
    sub rax, [rsp + 1360]
    mov [rsp + 1368], rax
144: # Scan block for close & seps
    mov rdi, rbx
    mov rsi, [rsp + 1352]
    mov rdx, r13
    mov rcx, rsp
    lea r8, [rsp + 1280]
    lea r9, [rsp + 1288]
    call vc_scan_block
    mov [rsp + 1344], rax             # close_pos
    inc qword ptr [rip + vc_lbl]
    mov rax, [rip + vc_lbl]
    mov [rsp + 1328], rax             # l_end
    inc qword ptr [rip + vc_lbl]
    mov rax, [rip + vc_lbl]
    mov [rsp + 1336], rax             # l_next

    # Emit test + branch based on cond_idx
    mov r14, [rsp + 1320]
    cmp r14, 0                        # @if
    je .Lc_emit_if
    cmp r14, 1                        # @unless
    je .Lc_emit_unless
    cmp r14, 2                        # @isset
    je .Lc_emit_isset
    cmp r14, 3                        # @empty
    je .Lc_emit_unless
    cmp r14, 4                        # @auth
    je .Lc_emit_auth
    cmp r14, 5                        # @guest
    je .Lc_emit_guest
    cmp r14, 6                        # @can
    je .Lc_emit_can
    cmp r14, 7                        # @cannot
    je .Lc_emit_cannot
    # 8 = @error
    mov rdi, [rsp + 1304]
    lit rsi, "av_cv_error"
    mov rdx, [rsp + 1360]
    add rdx, rbx
    mov rcx, [rsp + 1368]
    call vc_emit_call
    jmp .Lc_jz
.Lc_emit_if:
    mov rdi, [rsp + 1304]
    lit rsi, "av_cv_truthy"
    mov rdx, [rsp + 1360]
    add rdx, rbx
    mov rcx, [rsp + 1368]
    call vc_emit_call
    jmp .Lc_jz
.Lc_emit_unless:
    mov rdi, [rsp + 1304]
    lit rsi, "av_cv_truthy"
    mov rdx, [rsp + 1360]
    add rdx, rbx
    mov rcx, [rsp + 1368]
    call vc_emit_call
    jmp .Lc_jnz
.Lc_emit_isset:
    mov rdi, [rsp + 1304]
    lit rsi, "av_cv_isset"
    mov rdx, [rsp + 1360]
    add rdx, rbx
    mov rcx, [rsp + 1368]
    call vc_emit_call
    jmp .Lc_jz
.Lc_emit_can:
    mov rdi, [rsp + 1304]
    lit rsi, "av_cv_can"
    mov rdx, [rsp + 1360]
    add rdx, rbx
    mov rcx, [rsp + 1368]
    call vc_emit_call
    jmp .Lc_jz
.Lc_emit_cannot:
    mov rdi, [rsp + 1304]
    lit rsi, "av_cv_can"
    mov rdx, [rsp + 1360]
    add rdx, rbx
    mov rcx, [rsp + 1368]
    call vc_emit_call
    jmp .Lc_jnz
.Lc_emit_auth:
    mov rdi, [rsp + 1304]
    lit rsi, "    call av_auth_id\n    test rax, rax\n    jz .Lcv_%ld\n"
    mov rdx, [rsp + 1336]
    xor eax, eax
    call fprintf@PLT
    jmp .Lc_body
.Lc_emit_guest:
    mov rdi, [rsp + 1304]
    lit rsi, "    call av_auth_id\n    test rax, rax\n    jnz .Lcv_%ld\n"
    mov rdx, [rsp + 1336]
    xor eax, eax
    call fprintf@PLT
    jmp .Lc_body
.Lc_jz:
    mov rdi, [rsp + 1304]
    lit rsi, "    test eax, eax\n    jz .Lcv_%ld\n"
    mov rdx, [rsp + 1336]
    xor eax, eax
    call fprintf@PLT
    jmp .Lc_body
.Lc_jnz:
    mov rdi, [rsp + 1304]
    lit rsi, "    test eax, eax\n    jnz .Lcv_%ld\n"
    mov rdx, [rsp + 1336]
    xor eax, eax
    call fprintf@PLT

.Lc_body:
    # first_end = seps[0].pos if sep_cnt > 0 else close_pos
    mov rcx, [rsp + 1344]
    cmp qword ptr [rsp + 1280], 0
    je 145f
    mov rcx, [rsp + 0]
145: mov rdi, [rsp + 1304]
    mov rsi, rbx
    mov rdx, [rsp + 1352]
    call vc_compile_span
    cmp qword ptr [rsp + 1280], 0
    je 146f
    mov rdi, [rsp + 1304]
    lit rsi, "    jmp .Lcv_%ld\n"
    mov rdx, [rsp + 1328]
    xor eax, eax
    call fprintf@PLT
146: mov rdi, [rsp + 1304]
    lit rsi, ".Lcv_%ld:\n"
    mov rdx, [rsp + 1336]
    xor eax, eax
    call fprintf@PLT

    # Process seps (@elseif / @else)
    xor r14d, r14d
147: cmp r14, [rsp + 1280]
    jae 149f
    imul r15, r14, SEP_SIZE
    add r15, rsp
    # branch_end = seps[idx+1].pos if idx+1 < sep_cnt else close_pos
    lea rax, [r14 + 1]
    cmp rax, [rsp + 1280]
    jae 1471f
    imul rcx, rax, SEP_SIZE
    mov rcx, [rsp + rcx]
    jmp 1472f
1471: mov rcx, [rsp + 1344]
1472: mov [rsp + 1368], rcx           # save branch_end
    mov rax, [r15 + 8]                # kind
    cmp rax, 1                        # elseif
    jne 148f
    inc qword ptr [rip + vc_lbl]
    mov rbp, [rip + vc_lbl]           # l_next2
    mov rdi, [rsp + 1304]
    lit rsi, "av_cv_truthy"
    mov rdx, [r15 + 16]
    add rdx, rbx
    mov rcx, [r15 + 24]
    call vc_emit_call
    mov rdi, [rsp + 1304]
    lit rsi, "    test eax, eax\n    jz .Lcv_%ld\n"
    mov rdx, rbp
    xor eax, eax
    call fprintf@PLT
    mov rdi, [rsp + 1304]
    mov rsi, rbx
    mov rdx, [r15 + 32]
    mov rcx, [rsp + 1368]
    call vc_compile_span
    mov rdi, [rsp + 1304]
    lit rsi, "    jmp .Lcv_%ld\n.Lcv_%ld:\n"
    mov rdx, [rsp + 1328]
    mov rcx, rbp
    xor eax, eax
    call fprintf@PLT
    inc r14
    jmp 147b
148: cmp rax, 2                       # else
    jne 1481f
    mov rdi, [rsp + 1304]
    mov rsi, rbx
    mov rdx, [r15 + 32]
    mov rcx, [rsp + 1368]
    call vc_compile_span
1481: inc r14
    jmp 147b
149: cmp qword ptr [rsp + 1280], 0
    je 1491f
    mov rdi, [rsp + 1304]
    lit rsi, ".Lcv_%ld:\n"
    mov rdx, [rsp + 1328]
    xor eax, eax
    call fprintf@PLT
1491: mov r12, [rsp + 1344]
    add r12, [rsp + 1288]
    mov [rsp + 1312], r12
    jmp .Lsp_loop

20: # @foreach( / @forelse(
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@foreach("
    call vc_at_kw
    test rax, rax
    jnz 201f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@forelse("
    call vc_at_kw
    test rax, rax
    jz 30f
    mov qword ptr [rsp + 1320], 1     # is_forelse = 1
    jmp 202f
201: mov qword ptr [rsp + 1320], 0    # is_forelse = 0
202: # Flush lit
    mov rdx, r12
    sub rdx, [rsp + 1312]
    mov rsi, [rsp + 1312]
    add rsi, rbx
    mov rdi, [rsp + 1304]
    call vc_emit_lit
    lea rax, [r12 + 9]
    mov [rsp + 1360], rax
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r13
    lea rcx, [rsp + 1296]
    call vc_parse_paren
    mov [rsp + 1352], rax             # body_start
    # Scan block
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r13
    mov rcx, rsp
    lea r8, [rsp + 1280]
    lea r9, [rsp + 1288]
    call vc_scan_block
    mov [rsp + 1344], rax             # close_pos
    # Extract collection name: skip whitespace & leading '$', take [A-Za-z0-9_]+
    mov r14, [rsp + 1360]
    mov r15, [rsp + 1296]
203: cmp r14, r15
    jae 204f
    mov al, [rbx + r14]
    cmp al, ' '
    je 2031f
    cmp al, 9
    je 2031f
    jmp 204f
2031: inc r14
    jmp 203b
204: cmp r14, r15
    jae 205f
    cmp byte ptr [rbx + r14], '$'
    jne 205f
    inc r14
205: mov [rsp + 1360], r14            # coll start
    mov rbp, r14
206: cmp rbp, r15
    jae 207f
    movzx edi, byte ptr [rbx + rbp]
    call vc_is_word
    test eax, eax
    jz 207f
    inc rbp
    jmp 206b
207: sub rbp, r14
    mov [rsp + 1368], rbp             # coll len

    # Find @empty sep if forelse
    mov qword ptr [rsp + 1400], 0
    cmp qword ptr [rsp + 1320], 0
    je 209f
    xor r14d, r14d
208: cmp r14, [rsp + 1280]
    jae 209f
    imul r15, r14, SEP_SIZE
    add r15, rsp
    cmp qword ptr [r15 + 8], 3
    jne 2081f
    mov [rsp + 1400], r15
    jmp 209f
2081: inc r14
    jmp 208b
209: inc qword ptr [rip + vc_lbl]
    mov rax, [rip + vc_lbl]
    mov [rsp + 1376], rax             # l_loop
    inc qword ptr [rip + vc_lbl]
    mov rax, [rip + vc_lbl]
    mov [rsp + 1384], rax             # l_done
    inc qword ptr [rip + vc_lbl]
    mov rax, [rip + vc_lbl]
    mov [rsp + 1392], rax             # l_after
    inc qword ptr [rip + vc_lbl]
    mov rax, [rip + vc_lbl]
    mov [rsp + 1328], rax             # l_end

    mov rdi, [rsp + 1304]
    lit rsi, "    push r12\n    push r13\n    xor r13d, r13d\n"
    xor eax, eax
    call fprintf@PLT
    mov rdi, [rsp + 1304]
    lit rsi, "av_cv_loop_begin"
    mov rdx, [rsp + 1360]
    add rdx, rbx
    mov rcx, [rsp + 1368]
    call vc_emit_call
    mov rdi, [rsp + 1304]
    lit rsi, "    mov r12, rax\n    test r12, r12\n    jz .Lcv_%ld\n.Lcv_%ld:\n    mov rdi, r12\n    call av_cv_loop_next\n    test eax, eax\n    jz .Lcv_%ld\n    inc r13\n"
    mov rdx, [rsp + 1392]
    mov rcx, [rsp + 1376]
    mov r8, [rsp + 1384]
    xor eax, eax
    call fprintf@PLT

    mov rcx, [rsp + 1344]
    mov rax, [rsp + 1400]
    test rax, rax
    jz 210f
    mov rcx, [rax + 0]
210: mov rdi, [rsp + 1304]
    mov rsi, rbx
    mov rdx, [rsp + 1352]
    call vc_compile_span

    mov rdi, [rsp + 1304]
    lit rsi, "    jmp .Lcv_%ld\n.Lcv_%ld:\n    mov rdi, r12\n    call av_cv_loop_end\n.Lcv_%ld:\n"
    mov rdx, [rsp + 1376]
    mov rcx, [rsp + 1384]
    mov r8, [rsp + 1392]
    xor eax, eax
    call fprintf@PLT

    mov r15, [rsp + 1400]
    test r15, r15
    jz 211f
    mov rdi, [rsp + 1304]
    lit rsi, "    test r13, r13\n    jnz .Lcv_%ld\n"
    mov rdx, [rsp + 1328]
    xor eax, eax
    call fprintf@PLT
    mov rdi, [rsp + 1304]
    mov rsi, rbx
    mov rdx, [r15 + 32]
    mov rcx, [rsp + 1344]
    call vc_compile_span
    mov rdi, [rsp + 1304]
    lit rsi, ".Lcv_%ld:\n"
    mov rdx, [rsp + 1328]
    xor eax, eax
    call fprintf@PLT
211: mov rdi, [rsp + 1304]
    lit rsi, "    pop r13\n    pop r12\n"
    xor eax, eax
    call fprintf@PLT
    mov r12, [rsp + 1344]
    add r12, [rsp + 1288]
    mov [rsp + 1312], r12
    jmp .Lsp_loop

30: # Simple directives: @yield(, @include(, @csrf, @method(, @lang(, @json(
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@yield("
    call vc_at_kw
    test rax, rax
    jz 31f
    lit r15, "av_cv_yield"
    jmp 39f
31: mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@include("
    call vc_at_kw
    test rax, rax
    jz 32f
    lit r15, "av_cv_include"
    jmp 39f
32: mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@csrf"
    call vc_at_kw
    test rax, rax
    jz 33f
    mov rdx, r12
    sub rdx, [rsp + 1312]
    mov rsi, [rsp + 1312]
    add rsi, rbx
    mov rdi, [rsp + 1304]
    call vc_emit_lit
    mov rdi, [rsp + 1304]
    lit rsi, "    call av_cv_csrf\n"
    xor eax, eax
    call fprintf@PLT
    add r12, 5
    mov [rsp + 1312], r12
    jmp .Lsp_loop
33: mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@method("
    call vc_at_kw
    test rax, rax
    jz 34f
    lit r15, "av_cv_method"
    jmp 39f
34: mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@lang("
    call vc_at_kw
    test rax, rax
    jz 35f
    lit r15, "av_cv_lang"
    jmp 39f
35: mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@json("
    call vc_at_kw
    test rax, rax
    jz 40f
    lit r15, "av_cv_json"
39: # Common 1-arg directive emitter: rax=kw_len, r15=fn_cstr
    mov r14, rax
    mov rdx, r12
    sub rdx, [rsp + 1312]
    mov rsi, [rsp + 1312]
    add rsi, rbx
    mov rdi, [rsp + 1304]
    call vc_emit_lit
    lea rbp, [r12 + r14]
    mov rdi, rbx
    mov rsi, rbp
    mov rdx, r13
    lea rcx, [rsp + 1296]
    call vc_parse_paren
    mov r12, rax
    mov rdi, [rsp + 1304]
    mov rsi, r15
    lea rdx, [rbx + rbp]
    mov rcx, [rsp + 1296]
    sub rcx, rbp
    call vc_emit_call
    mov [rsp + 1312], r12
    jmp .Lsp_loop

40: # Boolean attribute helpers: @checked(, @selected(, @disabled(, @readonly(, @required(
    xor r14d, r14d
    lea r15, [rip + vc_attrs_kw]
401: mov rcx, [r15 + r14*8]
    test rcx, rcx
    jz 45f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vc_at_kw
    test rax, rax
    jnz 402f
    inc r14
    jmp 401b
402: mov rbp, rax
    mov rdx, r12
    sub rdx, [rsp + 1312]
    mov rsi, [rsp + 1312]
    add rsi, rbx
    mov rdi, [rsp + 1304]
    call vc_emit_lit
    lea rax, [r12 + rbp]
    mov [rsp + 1360], rax
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r13
    lea rcx, [rsp + 1296]
    call vc_parse_paren
    mov r12, rax
    mov rdx, [rsp + 1360]
    lea rdi, [rbx + rdx]
    mov rsi, [rsp + 1296]
    sub rsi, rdx
    mov [rsp + 1368], rsi
    call vc_add_bytes
    mov rbp, rax                      # arg id
    lea rcx, [rip + vc_attrs_val]
    mov rdi, [rcx + r14*8]
    mov r15, rdi
    call strlen@PLT
    mov rdi, r15
    mov rsi, rax
    call vc_add_bytes
    mov rdi, [rsp + 1304]
    lit rsi, "    lea rdi, [rip + .Lcvd_%ld]\n    mov esi, %ld\n    lea rdx, [rip + .Lcvd_%ld]\n    call av_cv_attr\n"
    mov rdx, rbp
    mov rcx, [rsp + 1368]
    mov r8, rax
    xor eax, eax
    call fprintf@PLT
    mov [rsp + 1312], r12
    jmp .Lsp_loop

45: # Skip inline @extends( / @section( inside non-layout span
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@extends("
    call vc_at_kw
    test rax, rax
    jz 46f
    mov rdx, r12
    sub rdx, [rsp + 1312]
    mov rsi, [rsp + 1312]
    add rsi, rbx
    mov rdi, [rsp + 1304]
    call vc_emit_lit
    mov rdi, rbx
    lea rsi, [r12 + 9]
    mov rdx, r13
    xor ecx, ecx
    call vc_parse_paren
    mov r12, rax
    mov [rsp + 1312], r12
    jmp .Lsp_loop
46: mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@section("
    call vc_at_kw
    test rax, rax
    jz 49f
    mov rdx, r12
    sub rdx, [rsp + 1312]
    mov rsi, [rsp + 1312]
    add rsi, rbx
    mov rdi, [rsp + 1304]
    call vc_emit_lit
    lea rbp, [r12 + 9]
    mov rdi, rbx
    mov rsi, rbp
    mov rdx, r13
    lea rcx, [rsp + 1296]
    call vc_parse_paren
    mov r12, rax
    lea rdi, [rbx + rbp]
    mov rsi, [rsp + 1296]
    sub rsi, rbp
    call vc_split_comma
    test rax, rax
    jns 461f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    lit rcx, "@endsection"
    call vc_find_sub
    test rax, rax
    js 462f
    lea r12, [rax + 11]
    jmp 461f
462: mov r12, r13
461: mov [rsp + 1312], r12
    jmp .Lsp_loop

49: inc r12
    jmp .Lsp_loop

.Lsp_done:
    mov rdx, r13
    sub rdx, [rsp + 1312]
    mov rsi, [rsp + 1312]
    add rsi, rbx
    mov rdi, [rsp + 1304]
    call vc_emit_lit
    aret

# vc_compile_view(rdi=dot_name, rsi=src, rdx=src_len)
afn vc_compile_view, 320
    # [0..159] sym, [160]=body_fp, [168]=body_ptr, [176]=body_len
    # [184]=arg_end, [192]=layout_s, [200]=layout_l, [208]=sec_idx
    # [216]=sec_fp, [224]=sec_ptr, [232]=sec_len, [240]=dot_name, [248]=comma
    mov [rsp + 240], rdi
    mov rbx, rsi                      # src
    mov r12, rdx                      # src_len
    # Build sym = "av_cv_v_" + sanitized dot_name
    mov rdi, rsp
    lit rsi, "av_cv_v_"
    call safe_strcpy
    lea r13, [rsp + 8]
    mov r14, [rsp + 240]
1:  movzx edi, byte ptr [r14]
    test dil, dil
    jz 2f
    call vc_is_word
    test eax, eax
    jnz 11f
    mov byte ptr [r13], '_'
    jmp 12f
11: mov al, [r14]
    mov [r13], al
12: inc r14
    inc r13
    jmp 1b
2:  mov byte ptr [r13], 0

    lea rdi, [rsp + 168]
    lea rsi, [rsp + 176]
    call open_memstream@PLT
    mov [rsp + 160], rax              # body_fp

    # Skip leading whitespace to check @extends(
    mov r13, rbx
    mov r14, r12
    mov rdi, r13
    mov rsi, r14
    call vc_trim
    mov r13, rax
    mov r14, rdx
    mov rdi, r13
    xor esi, esi
    mov rdx, r14
    lit rcx, "@extends("
    call vc_at_kw
    test rax, rax
    jz .Lcv_plain

    # @extends(layout)
    mov rdi, r13
    mov esi, 9
    mov rdx, r14
    lea rcx, [rsp + 184]
    call vc_parse_paren
    lea rdi, [r13 + 9]
    mov [rsp + 192], rdi
    mov rax, [rsp + 184]
    sub rax, 9
    mov [rsp + 200], rax

    # Scan src for @section(...)
    xor r13d, r13d                    # pos
    mov qword ptr [rsp + 208], 0      # sec_idx
3:  cmp r13, r12
    jae 4f
    cmp byte ptr [rbx + r13], '@'
    jne 39f
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    lit rcx, "@section("
    call vc_at_kw
    test rax, rax
    jz 39f
    lea r14, [r13 + 9]                # arg_start
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r12
    lea rcx, [rsp + 184]
    call vc_parse_paren
    mov r15, rax                      # after
    lea rdi, [rbx + r14]
    mov rsi, [rsp + 184]
    sub rsi, r14
    call vc_split_comma
    mov [rsp + 248], rax
    test rax, rax
    js 35f

    # Inline @section('name', expr)
    lea rdi, [rbx + r14]
    mov rsi, rax
    call vc_unquote                   # rax=name_p, rdx=name_l
    mov rbp, rdx
    mov rdi, rax
    mov rsi, rdx
    call vc_add_bytes
    mov r13, rax                      # n_id
    mov rax, [rsp + 248]
    lea rdi, [rbx + r14 + 1]
    add rdi, rax
    mov rsi, [rsp + 184]
    sub rsi, r14
    sub rsi, rax
    dec rsi
    call vc_trim                      # rax=expr_p, rdx=expr_l
    mov [rsp + 224], rdx
    mov rdi, rax
    mov rsi, rdx
    call vc_add_bytes                 # rax = e_id
    mov rdi, [rsp + 160]
    lit rsi, "    lea rdi, [rip + .Lcvd_%ld]\n    mov esi, %ld\n    lea rdx, [rip + .Lcvd_%ld]\n    mov ecx, %ld\n    call av_cv_section_expr\n"
    mov rdx, r13
    mov rcx, rbp
    mov r8, rax
    mov r9, [rsp + 224]
    xor eax, eax
    call fprintf@PLT
    mov r13, r15
    jmp 3b

35: # Block @section('name') ... @endsection
    mov rdi, rbx
    mov rsi, r15
    mov rdx, r12
    lit rcx, "@endsection"
    call vc_find_sub
    test rax, rax
    js 4f
    mov rbp, rax                      # end_sec
    inc qword ptr [rsp + 208]
    lea rdi, [rsp + 224]
    lea rsi, [rsp + 232]
    call open_memstream@PLT
    mov [rsp + 216], rax              # sec_fp
    mov rdi, rax
    mov rsi, rbx
    mov rdx, r15
    mov rcx, rbp
    call vc_compile_span
    mov rdi, [rsp + 216]
    call fclose@PLT
    mov rdi, [rip + vc_tx_fp]
    lit rsi, "%s_sec_%ld:\n    sub rsp, 8\n%s    add rsp, 8\n    ret\n\n"
    mov rdx, rsp
    mov rcx, [rsp + 208]
    mov r8, [rsp + 224]
    xor eax, eax
    call fprintf@PLT
    mov rdi, [rsp + 224]
    call free@PLT

    # Unquote section name & emit av_cv_section_fn
    lea rdi, [rbx + r14]
    mov rsi, [rsp + 184]
    sub rsi, r14
    call vc_unquote
    mov r14, rdx
    mov rdi, rax
    mov rsi, rdx
    call vc_add_bytes
    mov rdi, [rsp + 160]
    lit rsi, "    lea rdi, [rip + .Lcvd_%ld]\n    mov esi, %ld\n    lea rdx, [rip + %s_sec_%ld]\n    call av_cv_section_fn\n"
    mov rdx, rax
    mov rcx, r14
    mov r8, rsp
    mov r9, [rsp + 208]
    xor eax, eax
    call fprintf@PLT
    lea r13, [rbp + 11]
    jmp 3b
39: inc r13
    jmp 3b
4:  mov rdi, [rsp + 160]
    lit rsi, "av_cv_extends"
    mov rdx, [rsp + 192]
    mov rcx, [rsp + 200]
    call vc_emit_call
    jmp .Lcv_emit

.Lcv_plain:
    mov rdi, [rsp + 160]
    mov rsi, rbx
    xor edx, edx
    mov rcx, r12
    call vc_compile_span

.Lcv_emit:
    mov rdi, [rsp + 160]
    call fclose@PLT
    mov rdi, [rip + vc_tx_fp]
    lit rsi, ".globl %s\n%s:\n    sub rsp, 8\n%s    add rsp, 8\n    ret\n\n"
    mov rdx, rsp
    mov rcx, rsp
    mov r8, [rsp + 168]
    xor eax, eax
    call fprintf@PLT
    mov rdi, [rsp + 168]
    call free@PLT
    mov rdi, [rip + vc_rg_fp]
    lit rsi, "compiled_view \"%s\", %s\n"
    mov rdx, [rsp + 240]
    mov rcx, rsp
    xor eax, eax
    call fprintf@PLT
    inc qword ptr [rip + vc_count]
    aret

# vc_walk_views(rdi=dir_path, rsi=dot_prefix)
afn vc_walk_views, 1568
    # [0..511] full_path, [512..1023] next_dot, [1024..1535] unused
    mov rbx, rdi                      # dir
    mov r14, rsi                      # dot_prefix ("" or "layouts")
    call opendir@PLT
    test rax, rax
    jz 9f
    mov r12, rax                      # DIR*
1:  mov rdi, r12
    call readdir@PLT
    test rax, rax
    jz 8f
    lea r13, [rax + 19]               # d_name
    cmp byte ptr [r13], '.'
    je 1b
    mov rdi, rsp
    mov esi, PATH_MAX
    lit rdx, "%s/%s"
    mov rcx, rbx
    mov r8, r13
    xor eax, eax
    call snprintf@PLT
    mov rdi, rsp
    call is_dir
    test eax, eax
    jz 2f
    # Recurse into subdir
    cmp byte ptr [r14], 0
    je 11f
    lea rdi, [rsp + 512]
    mov esi, PATH_MAX
    lit rdx, "%s.%s"
    mov rcx, r14
    mov r8, r13
    xor eax, eax
    call snprintf@PLT
    jmp 12f
11: lea rdi, [rsp + 512]
    mov rsi, r13
    call safe_strcpy
12: mov rdi, rsp
    lea rsi, [rsp + 512]
    call vc_walk_views
    jmp 1b
2:  # Check .html suffix
    mov rdi, r13
    call strlen@PLT
    cmp rax, 5
    jbe 1b
    mov r15, rax
    lea rdi, [r13 + r15 - 5]
    lit rsi, ".html"
    call strcmp@PLT
    test eax, eax
    jnz 1b
    # Build dot_name (strip .html)
    sub r15, 5
    cmp byte ptr [r14], 0
    je 21f
    lea rdi, [rsp + 512]
    mov esi, PATH_MAX
    lit rdx, "%s.%.*s"
    mov rcx, r14
    mov r8d, r15d
    mov r9, r13
    xor eax, eax
    call snprintf@PLT
    jmp 22f
21: lea rdi, [rsp + 512]
    mov esi, PATH_MAX
    lit rdx, "%.*s"
    mov ecx, r15d
    mov r8, r13
    xor eax, eax
    call snprintf@PLT
22: # Read entire file into heap buffer
    mov rdi, rsp
    lit rsi, "rb"
    call fopen@PLT
    test rax, rax
    jz 1b
    mov r15, rax                      # FILE*
    mov rdi, r15
    xor esi, esi
    mov edx, 2                        # SEEK_END
    call fseek@PLT
    mov rdi, r15
    call ftell@PLT
    mov rbp, rax                      # fsize
    mov rdi, r15
    xor esi, esi
    xor edx, edx                      # SEEK_SET
    call fseek@PLT
    lea rdi, [rbp + 1]
    call malloc@PLT
    test rax, rax
    jz 23f
    mov [rsp + 1024], rax
    mov rdi, rax
    mov esi, 1
    mov rdx, rbp
    mov rcx, r15
    call fread@PLT
    mov rax, [rsp + 1024]
    mov byte ptr [rax + rbp], 0
    mov rdi, r15
    call fclose@PLT
    lea rdi, [rsp + 512]
    mov rsi, [rsp + 1024]
    mov rdx, rbp
    call vc_compile_view
    mov rdi, [rsp + 1024]
    call free@PLT
    jmp 1b
23: mov rdi, r15
    call fclose@PLT
    jmp 1b
8:  mov rdi, r12
    call closedir@PLT
9:  aret

# Public entry called by `anvil view:cache` (pure x86-64 AOT template compiler)
afn cmd_view_cache
    lit rdi, "resources/views"
    call is_dir
    test eax, eax
    jnz 1f
    lit rdi, "resources/views directory not found."
    call err_msg
    mov eax, 1
    aret
1:  mov qword ptr [rip + vc_id], 0
    mov qword ptr [rip + vc_lbl], 0
    mov qword ptr [rip + vc_count], 0
    lea rdi, [rip + vc_ro_ptr]
    lea rsi, [rip + vc_ro_len]
    call open_memstream@PLT
    mov [rip + vc_ro_fp], rax
    lea rdi, [rip + vc_tx_ptr]
    lea rsi, [rip + vc_tx_len]
    call open_memstream@PLT
    mov [rip + vc_tx_fp], rax
    lea rdi, [rip + vc_rg_ptr]
    lea rsi, [rip + vc_rg_len]
    call open_memstream@PLT
    mov [rip + vc_rg_fp], rax

    lit rdi, "resources/views"
    lit rsi, ""
    call vc_walk_views

    mov rdi, [rip + vc_ro_fp]
    call fclose@PLT
    mov rdi, [rip + vc_tx_fp]
    call fclose@PLT
    mov rdi, [rip + vc_rg_fp]
    call fclose@PLT

    lit rdi, "storage/framework/views"
    call mkdir_p
    lit rdi, "storage/framework/views/compiled_views.s"
    lit rsi, "wb"
    call fopen@PLT
    test rax, rax
    jz 8f
    mov rbx, rax
    mov rdi, rbx
    lit rsi, "# Auto-generated by `anvil view:cache` (native x86-64 compiler) - do not edit.\n.include \"asmvel.inc\"\n\n.section .rodata\n%s\n.text\n%s\n%s\n"
    mov rdx, [rip + vc_ro_ptr]
    mov rcx, [rip + vc_tx_ptr]
    mov r8, [rip + vc_rg_ptr]
    xor eax, eax
    call fprintf@PLT
    mov rdi, rbx
    call fclose@PLT

    mov rdi, [rip + vc_ro_ptr]
    call free@PLT
    mov rdi, [rip + vc_tx_ptr]
    call free@PLT
    mov rdi, [rip + vc_rg_ptr]
    call free@PLT

    call cmd_build
    test eax, eax
    jnz 8f
    lit rdi, "Compiled templates ahead of time into build/app (pure x86-64 AOT compiler)."
    call info_msg
    xor eax, eax
    aret
8:  lit rdi, "view:cache failed."
    call err_msg
    mov eax, 1
    aret
