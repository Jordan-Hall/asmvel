# ============================================================================
#  core.s - arena, strings, numbers, output buffer, JSON writer, time, files
# ============================================================================
.include "asmvel.inc"

.ifdef AV_TINY
.equ ARENA_SIZE, 1536
.equ OUT_CAP,    1024
.equ SB_CAP,     512
.else
.ifdef AV_EMBEDDED
.equ ARENA_SIZE, 16384
.equ OUT_CAP,    8192
.equ SB_CAP,     4096
.else
.equ ARENA_SIZE, 8*1024*1024
.equ OUT_CAP,    2*1024*1024
.equ SB_CAP,     16384
.endif
.endif

.bss
.balign 4096
av_arena:        .skip ARENA_SIZE
.ifndef AV_TINY
.ifndef AV_EMBEDDED
.balign 4096
av_arena_guard:  .skip 4096           # 4 KiB hardware PROT_NONE guard page (locked by av_mem_harden_init)
.endif
.endif
.globl av_out_buf
av_out_buf: .skip OUT_CAP
sb_buf:     .skip SB_CAP
json_need:  .skip 64

.data
.balign 8
av_arena_ptr:    .quad av_arena
av_arena_canary: .quad 0xA5AFE0C0DE5AFEA1
.globl av_out_len
av_out_len:   .quad 0
sb_len:       .quad 0
json_depth:   .quad 0

.section .rodata
hexdigits: .ascii "0123456789abcdef"
log_path:  .asciz "storage/logs/asmvel.log"
.section .rodata.loglevels, "a"
.balign 8
log_levels:
    .quad lv_debug, lv_info, lv_notice, lv_warning, lv_error, lv_critical, lv_alert, lv_emergency, 0
.section .rodata
lv_debug:     .asciz "debug"
lv_info:      .asciz "info"
lv_notice:    .asciz "notice"
lv_warning:   .asciz "warning"
lv_error:     .asciz "error"
lv_critical:  .asciz "critical"
lv_alert:     .asciz "alert"
lv_emergency: .asciz "emergency"

.text
# ---------------------------------------------------------------- arena ----
# rax = av_alloc(rdi = size)  — overflow-safe, 8-byte aligned, bounds-checked
.globl av_alloc
av_alloc:
    cmp rdi, ARENA_SIZE               # reject negative/huge wraparound sizes
    ja 1f
    mov rax, [rip + av_arena_ptr]
    lea rdx, [rax + rdi + 7]
    and rdx, -8
    cmp rdx, rax                      # reject pointer wraparound
    jb 1f
    lea rcx, [rip + av_arena + ARENA_SIZE]
    cmp rdx, rcx
    ja 1f
    mov [rip + av_arena_ptr], rdx
    ret
1:  cstr rdi, "arena exhausted or invalid allocation size"
    jmp av_panic

### Verify arena integrity (pointer strictly in bounds & canary intact). Returns rax = 1 ok.
.globl av_arena_verify
av_arena_verify:
    movabs rax, 0xA5AFE0C0DE5AFEA1
    cmp [rip + av_arena_canary], rax
    jne 1f
    mov rax, [rip + av_arena_ptr]
    lea rcx, [rip + av_arena]
    cmp rax, rcx
    jb 1f
    lea rcx, [rip + av_arena + ARENA_SIZE]
    cmp rax, rcx
    ja 1f
    mov eax, 1
    ret
1:  cstr rdi, "memory safety violation: arena bounds or canary corrupted"
    jmp av_panic

### Lock the 4 KiB trailing arena guard page with hardware PROT_NONE (mprotect syscall 10)
### so any buffer overrun past av_arena deterministically traps at the MMU. Returns 0.
.globl av_mem_harden_init
av_mem_harden_init:
.ifndef AV_TINY
.ifndef AV_EMBEDDED
    mov eax, 10                       # SYS_mprotect
    lea rdi, [rip + av_arena_guard]
    mov esi, 4096
    xor edx, edx                      # PROT_NONE
    syscall
.endif
.endif
    xor eax, eax
    ret

### Bounds-checked memory copy: rejects out-of-bounds copy with rax = -1 (zero overflow!).
### rdi = dst, rsi = dst_cap, rdx = src, rcx = src_len -> rax = bytes copied or -1.
.globl av_slice_copy_safe
av_slice_copy_safe:
    test rdi, rdi
    jz 8f
    test rdx, rdx
    jz 8f
    cmp rcx, rsi
    ja 8f
    mov rax, rcx
    mov rsi, rdx
    rep movsb
    ret
8:  mov rax, -1
    ret

.globl av_arena_mark
av_arena_mark:
    mov rax, [rip + av_arena_ptr]
    ret

.globl av_arena_reset
av_arena_reset:
    lea rcx, [rip + av_arena]
    cmp rdi, rcx
    jb 1f
    lea rcx, [rip + av_arena + ARENA_SIZE]
    cmp rdi, rcx
    ja 1f
    mov [rip + av_arena_ptr], rdi
    jmp av_arena_verify
1:  cstr rdi, "memory safety violation: invalid arena reset pointer"
    jmp av_panic

# rax = ptr, rdx = len  <- av_dup(rdi = p, rsi = len)   NUL-terminated copy
.globl av_dup
av_dup:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    lea rdi, [rsi + 1]
    call av_alloc
    mov r13, rax
    mov rdi, rax
    mov rsi, rbx
    mov rcx, r12
    rep movsb
    mov byte ptr [rdi], 0
    mov rax, r13
    mov rdx, r12
    pop r13
    pop r12
    pop rbx
    ret

# --------------------------------------------------------------- strings ---
# SIMD SSE2 page-safe av_strlen (16 bytes/iter, preserves rcx and rdx)
.globl av_strlen
av_strlen:
    mov r9, rcx
    mov rax, rdi
    mov ecx, edi
    and ecx, 15
    and rax, -16
    pxor xmm0, xmm0
    movdqa xmm1, [rax]
    pcmpeqb xmm1, xmm0
    pmovmskb r8d, xmm1
    shr r8d, cl
    mov rcx, r9
    test r8d, r8d
    jnz 2f
    add rax, 16
1:  movdqa xmm1, [rax]
    pcmpeqb xmm1, xmm0
    pmovmskb r8d, xmm1
    test r8d, r8d
    jnz 3f
    add rax, 16
    jmp 1b
2:  bsf r8d, r8d
    mov rax, r8
    ret
3:  bsf r8d, r8d
    sub rax, rdi
    add rax, r8
    ret

# rax = 1 if rdx bytes at rdi and rsi are equal (fast ERMS repe cmpsb)
.globl av_memeq
av_memeq:
    mov rcx, rdx
    test rcx, rcx
    jz 1f
    repe cmpsb
    sete al
    movzx eax, al
    ret
1:  mov eax, 1
    ret

# Constant-time comparison: rax = 1 if equal  (rdi=a, rsi=b, rdx=len)
.globl av_memeq_ct
av_memeq_ct:
    xor eax, eax
    xor ecx, ecx
    test rdx, rdx
    jz 2f
1:  mov r8b, [rdi]
    xor r8b, [rsi]
    or cl, r8b
    inc rdi
    inc rsi
    dec rdx
    jnz 1b
2:  test cl, cl
    sete al
    ret

# rax = 1 if (rdi,rsi) == (rdx,rcx)
.globl av_streq
av_streq:
    xor eax, eax
    cmp rsi, rcx
    jne 1f
    mov rax, rdx
    mov rdx, rsi
    mov rsi, rax
    jmp av_memeq
1:  ret

# case-insensitive (ASCII) version of av_streq (SSE2 16-byte fast path)
.globl av_streq_ci
av_streq_ci:
    xor eax, eax
    cmp rsi, rcx
    jne 9f
    test rsi, rsi
    jz 8f
    cmp rsi, 16
    jb 1f
    # SSE2 constants: 'A'-128 = -63 (0xc1), 25-128 = -103 (0x99), 0x20
    movdqa xmm4, [rip + .Lsimd_A_bias]
    movdqa xmm5, [rip + .Lsimd_25_bias]
    movdqa xmm6, [rip + .Lsimd_0x20]
    movdqa xmm7, [rip + .Lsimd_0x80]
0:  movdqu xmm0, [rdi]
    movdqu xmm1, [rdx]
    # fold xmm0: mask = ((b - 'A') <=u 25) -> (b + (0x80 - 'A')) <=s (25 - 128)
    movdqa xmm2, xmm0
    paddb xmm2, xmm4
    movdqa xmm3, xmm5
    pcmpgtb xmm3, xmm2                # 0xff where byte in 'A'..'Z'
    pand xmm3, xmm6
    por xmm0, xmm3
    # fold xmm1
    movdqa xmm2, xmm1
    paddb xmm2, xmm4
    movdqa xmm3, xmm5
    pcmpgtb xmm3, xmm2
    pand xmm3, xmm6
    por xmm1, xmm3
    pcmpeqb xmm0, xmm1
    pmovmskb r8d, xmm0
    cmp r8d, 0xffff
    jne 9f
    add rdi, 16
    add rdx, 16
    sub rsi, 16
    cmp rsi, 16
    jae 0b
    test rsi, rsi
    jz 8f
1:  movzx r8d, byte ptr [rdi]
    movzx r9d, byte ptr [rdx]
    lea r10d, [r8 - 'A']
    cmp r10d, 25
    ja 2f
    add r8d, 32
2:  lea r10d, [r9 - 'A']
    cmp r10d, 25
    ja 3f
    add r9d, 32
3:  cmp r8d, r9d
    jne 9f
    inc rdi
    inc rdx
    dec rsi
    jnz 1b
8:  mov eax, 1
9:  ret

.pushsection .rodata
.balign 16
.Lsimd_A_bias:  .fill 16, 1, 0x3f     # 0x80 - 'A' = 0x3f
.Lsimd_25_bias: .fill 16, 1, 0x9a     # 26 - 128 = -102 = 0x9a (pcmpgtb 0x9a > x means x <= 0x99 = 25-128)
.Lsimd_0x20:    .fill 16, 1, 0x20
.Lsimd_0x80:    .fill 16, 1, 0x80
.Lsimd_quote:   .fill 16, 1, 0x22
.Lsimd_bslash:  .fill 16, 1, 0x5c
.popsection

# rax = 1 if (rdi,rsi) equals C string rdx
.globl av_streq_cstr
av_streq_cstr:
    push rdi
    push rsi
    push rdx
    mov rdi, rdx
    call av_strlen
    mov rcx, rax
    pop rdx
    pop rsi
    pop rdi
    jmp av_streq

# rax = 1 if (rdi,rsi) starts with C string rdx
.globl av_starts_with
av_starts_with:
    push rdi
    push rsi
    push rdx
    mov rdi, rdx
    call av_strlen
    pop rdx
    pop rsi
    pop rdi
    cmp rax, rsi
    ja 1f
    mov rsi, rdx
    mov rdx, rax
    jmp av_memeq
1:  xor eax, eax
    ret

# rax = index of needle (rdx,rcx) in haystack (rdi,rsi), or -1 (SSE2 16-byte scan)
.globl av_find
av_find:
    test rcx, rcx
    jz .Lf_zero
    cmp rsi, rcx
    jb .Lf_none
    mov r8, rsi
    sub r8, rcx                       # max start index (inclusive)
    movzx r9d, byte ptr [rdx]         # first needle byte
    # Broadcast first byte into xmm0 (SSE2 punpcklbw + pshufd)
    movd xmm0, r9d
    punpcklbw xmm0, xmm0
    punpcklwd xmm0, xmm0
    pshufd xmm0, xmm0, 0
    xor r10d, r10d                    # offset
    # Fast 16-byte SIMD loop while r10 + 16 <= r8 + 1
.Lf_simd:
    lea rax, [r10 + 16]
    cmp rax, rsi
    ja .Lf_scalar
    cmp r10, r8
    ja .Lf_none
    movdqu xmm1, [rdi + r10]
    pcmpeqb xmm1, xmm0
    pmovmskb eax, xmm1
    test eax, eax
    jz .Lf_next16
.Lf_bit:
    bsf r11d, eax
    lea r11, [r10 + r11]
    cmp r11, r8
    ja .Lf_none
    cmp rcx, 1
    je .Lf_hit
    # Inline compare remaining rcx-1 bytes at [rdi+r11+1] vs [rdx+1]
    push rdi
    push rsi
    push rcx
    lea rdi, [rdi + r11 + 1]
    lea rsi, [rdx + 1]
    dec rcx
    repe cmpsb
    pop rcx
    pop rsi
    pop rdi
    je .Lf_hit
    blsr eax, eax
    test eax, eax
    jnz .Lf_bit
.Lf_next16:
    add r10, 16
    jmp .Lf_simd
.Lf_scalar:
    cmp r10, r8
    ja .Lf_none
    cmp byte ptr [rdi + r10], r9b
    jne .Lf_snext
    cmp rcx, 1
    je .Lf_shit
    push rdi
    push rsi
    push rcx
    lea rdi, [rdi + r10 + 1]
    lea rsi, [rdx + 1]
    dec rcx
    repe cmpsb
    pop rcx
    pop rsi
    pop rdi
    je .Lf_shit
.Lf_snext:
    inc r10
    jmp .Lf_scalar
.Lf_hit:
    mov rax, r11
    ret
.Lf_shit:
    mov rax, r10
    ret
.Lf_zero:
    xor eax, eax
    ret
.Lf_none:
    mov rax, -1
    ret

# trim ASCII whitespace: (rdi,rsi) -> (rax,rdx)
.globl av_trim
av_trim:
    mov rax, rdi
    mov rdx, rsi
1:  test rdx, rdx
    jz 9f
    movzx ecx, byte ptr [rax]
    cmp cl, ' '
    je 2f
    cmp cl, 9
    je 2f
    cmp cl, 13
    je 2f
    cmp cl, 10
    je 2f
    jmp 3f
2:  inc rax
    dec rdx
    jmp 1b
3:  movzx ecx, byte ptr [rax + rdx - 1]
    cmp cl, ' '
    je 4f
    cmp cl, 9
    je 4f
    cmp cl, 13
    je 4f
    cmp cl, 10
    je 4f
    jmp 9f
4:  dec rdx
    jnz 3b
9:  ret

# rax = 1 if comma-separated C string list rdi contains (rsi,rdx)
.globl av_list_contains
av_list_contains:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
1:  cmp byte ptr [rbx], 0
    je 8f
    mov r14, rbx
2:  mov al, [r14]
    test al, al
    jz 3f
    cmp al, ','
    je 3f
    inc r14
    jmp 2b
3:  mov rdi, rbx
    mov rsi, r14
    sub rsi, rbx
    call av_trim
    mov rdi, rax
    mov rsi, rdx
    mov rdx, r12
    mov rcx, r13
    call av_streq
    test eax, eax
    jnz 9f
    mov rbx, r14
    cmp byte ptr [rbx], 0
    je 8f
    inc rbx
    jmp 1b
8:  xor eax, eax
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# --------------------------------------------------------------- numbers ---
# rax = length written; rdi = unsigned value, rsi = buffer (>= 20 bytes)
.globl av_utoa
av_utoa:
    mov rax, rdi
    lea r8, [rsp - 8]
    mov r9, r8
    mov ecx, 10
1:  xor edx, edx
    div rcx
    add dl, '0'
    dec r8
    mov [r8], dl
    test rax, rax
    jnz 1b
    mov rcx, r9
    sub rcx, r8
    mov rax, rcx
    mov rdi, rsi
    mov rsi, r8
    rep movsb
    ret

# signed version: rdi = value, rsi = buffer (>= 21 bytes)
.globl av_itoa
av_itoa:
    test rdi, rdi
    jns av_utoa
    mov byte ptr [rsi], '-'
    neg rdi
    inc rsi
    call av_utoa
    inc rax
    ret

# rax = value, rdx = 1 ok / 0 invalid  <- av_atoi(rdi = p, rsi = len)
.globl av_atoi
av_atoi:
    xor eax, eax
    xor r8d, r8d
    test rsi, rsi
    jz 8f
    cmp byte ptr [rdi], '-'
    jne 1f
    mov r8d, 1
    inc rdi
    dec rsi
    jz 8f
1:  cmp rsi, 18
    ja 8f
2:  movzx ecx, byte ptr [rdi]
    sub ecx, '0'
    cmp ecx, 9
    ja 8f
    imul rax, rax, 10
    add rax, rcx
    inc rdi
    dec rsi
    jnz 2b
    test r8d, r8d
    jz 3f
    neg rax
3:  mov edx, 1
    ret
8:  xor eax, eax
    xor edx, edx
    ret

# hex encode rsi bytes from rdi into rdx (2*rsi chars, no NUL)
.globl av_hex
av_hex:
    lea r8, [rip + hexdigits]
    test rsi, rsi
    jz 2f
1:  movzx eax, byte ptr [rdi]
    mov ecx, eax
    shr eax, 4
    and ecx, 15
    mov al, [r8 + rax]
    mov cl, [r8 + rcx]
    mov [rdx], al
    mov [rdx + 1], cl
    add rdx, 2
    inc rdi
    dec rsi
    jnz 1b
2:  ret

# rax = value of hex digit in dil, or -1
hexval:
    movzx eax, dil
    lea ecx, [rax - '0']
    cmp ecx, 9
    jbe 1f
    or eax, 0x20
    lea ecx, [rax - 'a']
    cmp ecx, 5
    ja 2f
    add ecx, 10
1:  mov eax, ecx
    ret
2:  mov rax, -1
    ret

# rax = 1 if (rdi,rsi) is non-empty lowercase hex
.globl av_is_hex
av_is_hex:
    xor eax, eax
    test rsi, rsi
    jz 9f
1:  movzx ecx, byte ptr [rdi]
    lea edx, [rcx - '0']
    cmp edx, 9
    jbe 2f
    lea edx, [rcx - 'a']
    cmp edx, 5
    ja 9f
2:  inc rdi
    dec rsi
    jnz 1b
    mov eax, 1
9:  ret

# URL-decode (rdi,rsi) into a new arena string -> (rax,rdx)
.globl av_urldecode
av_urldecode:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    lea rdi, [rsi + 1]
    call av_alloc
    mov r13, rax              # dest start
    mov r14, rax              # dest cursor
    xor r15d, r15d            # index
1:  cmp r15, r12
    jae 8f
    movzx eax, byte ptr [rbx + r15]
    cmp al, '+'
    jne 2f
    mov byte ptr [r14], ' '
    jmp 6f
2:  cmp al, '%'
    jne 5f
    lea rcx, [r15 + 2]
    cmp rcx, r12
    jae 5f
    movzx edi, byte ptr [rbx + r15 + 1]
    call hexval
    test rax, rax
    js 4f
    mov r8, rax
    shl r8, 4
    movzx edi, byte ptr [rbx + r15 + 2]
    push r8
    call hexval
    pop r8
    test rax, rax
    js 4f
    or r8, rax
    mov [r14], r8b
    add r15, 2
    jmp 6f
4:  mov byte ptr [r14], '%'
    jmp 6f
5:  mov [r14], al
6:  inc r14
    inc r15
    jmp 1b
8:  mov byte ptr [r14], 0
    mov rax, r13
    mov rdx, r14
    sub rdx, r13
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# URL-encode (rdi,rsi) into the string builder (unreserved chars kept)
.globl av_sb_urlencode
av_sb_urlencode:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
1:  test r12, r12
    jz 9f
    movzx r13d, byte ptr [rbx]
    mov eax, r13d
    or eax, 0x20
    lea ecx, [rax - 'a']
    cmp ecx, 25
    jbe 3f
    lea ecx, [r13 - '0']
    cmp ecx, 9
    jbe 3f
    cmp r13b, '-'
    je 3f
    cmp r13b, '_'
    je 3f
    cmp r13b, '.'
    je 3f
    cmp r13b, '~'
    je 3f
    mov dil, '%'
    call av_sb_char
    lea r8, [rip + hexdigits]
    mov eax, r13d
    shr eax, 4
    mov dil, [r8 + rax]
    call av_sb_char
    lea r8, [rip + hexdigits]
    mov eax, r13d
    and eax, 15
    mov dil, [r8 + rax]
    call av_sb_char
    jmp 4f
3:  mov edi, r13d
    call av_sb_char
4:  inc rbx
    dec r12
    jmp 1b
9:  pop r13
    pop r12
    pop rbx
    ret

# --------------------------------------------------------- string builder --
.globl av_sb_reset
av_sb_reset:
    mov qword ptr [rip + sb_len], 0
    ret

.globl av_sb_mem
av_sb_mem:
    mov rax, [rip + sb_len]
    lea rcx, [rax + rsi]
    cmp rcx, SB_CAP - 1
    ja 1f
    mov [rip + sb_len], rcx
    lea rdx, [rip + sb_buf]
    add rdx, rax
    mov rcx, rsi
    mov rsi, rdi
    mov rdi, rdx
    rep movsb
    ret
1:  cstr rdi, "string builder overflow"
    jmp av_panic

.globl av_sb_cstr
av_sb_cstr:
    push rdi
    call av_strlen
    pop rdi
    mov rsi, rax
    jmp av_sb_mem

.globl av_sb_char
av_sb_char:
    push rdi
    mov rdi, rsp
    mov esi, 1
    call av_sb_mem
    pop rdi
    ret

.globl av_sb_int
av_sb_int:
    sub rsp, 40
    mov rsi, rsp
    call av_itoa
    mov rdi, rsp
    mov rsi, rax
    call av_sb_mem
    add rsp, 40
    ret

# rax = arena copy (NUL-terminated), rdx = len
.globl av_sb_finish
av_sb_finish:
    lea rdi, [rip + sb_buf]
    mov rsi, [rip + sb_len]
    jmp av_dup

# -------------------------------------------------------- response body ----
.globl av_out
av_out:
    mov rax, [rip + av_out_len]
    lea rcx, [rax + rsi]
    cmp rcx, OUT_CAP
    ja 1f
    mov [rip + av_out_len], rcx
    lea rdx, [rip + av_out_buf]
    add rdx, rax
    mov rcx, rsi
    mov rsi, rdi
    mov rdi, rdx
    rep movsb
    ret
1:  cstr rdi, "response body too large"
    jmp av_panic

.globl av_out_cstr
av_out_cstr:
    push rdi
    call av_strlen
    pop rdi
    mov rsi, rax
    jmp av_out

.globl av_out_char
av_out_char:
    mov rax, [rip + av_out_len]
    cmp rax, OUT_CAP
    jae 1f
    lea rcx, [rip + av_out_buf]
    mov [rcx + rax], dil
    inc rax
    mov [rip + av_out_len], rax
    ret
1:  cstr rdi, "response body too large"
    jmp av_panic

.globl av_out_int
av_out_int:
    sub rsp, 40
    mov rsi, rsp
    call av_itoa
    mov rdi, rsp
    mov rsi, rax
    call av_out
    add rsp, 40
    ret

.globl av_out_reset
av_out_reset:
    mov qword ptr [rip + av_out_len], 0
    mov qword ptr [rip + json_depth], 0
    mov byte ptr [rip + json_need], 0
    ret

# HTML-escape (rdi,rsi) into the body
.globl av_out_html
av_out_html:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
1:  test r12, r12
    jz 9f
    movzx edi, byte ptr [rbx]
    cmp dil, '&'
    je 2f
    cmp dil, '<'
    je 3f
    cmp dil, '>'
    je 4f
    cmp dil, '"'
    je 5f
    cmp dil, 39
    je 6f
    call av_out_char
    jmp 8f
2:  strlit rdi, rsi, "&amp;"
    jmp 7f
3:  strlit rdi, rsi, "&lt;"
    jmp 7f
4:  strlit rdi, rsi, "&gt;"
    jmp 7f
5:  strlit rdi, rsi, "&quot;"
    jmp 7f
6:  strlit rdi, rsi, "&#39;"
7:  call av_out
8:  inc rbx
    dec r12
    jmp 1b
9:  pop r13
    pop r12
    pop rbx
    ret

# write (rdi,rsi) as a quoted, escaped JSON string (bulk-copies clean runs)
.globl av_out_json_str
av_out_json_str:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov dil, '"'
    call av_out_char
1:  test r12, r12
    jz 9f
    # scan maximal clean run (byte >= 0x20, not '"' and not '\\') using SSE2 16 bytes/iter
    xor ecx, ecx
    movdqa xmm3, [rip + .Lsimd_0x20]
    movdqa xmm4, [rip + .Lsimd_quote]
    movdqa xmm5, [rip + .Lsimd_bslash]
    movdqa xmm6, [rip + .Lsimd_0x80]
    # signed bias: byte <u 0x20  <=>  (byte ^ 0x80) <s (0x20 ^ 0x80 = -96 = 0xa0)
    movdqa xmm7, xmm3
    pxor xmm7, xmm6                   # 0xa0
100: lea rax, [rcx + 16]
    cmp rax, r12
    ja 10f
    movdqu xmm0, [rbx + rcx]
    movdqa xmm1, xmm0
    pcmpeqb xmm1, xmm4                # == '"'
    movdqa xmm2, xmm0
    pcmpeqb xmm2, xmm5                # == '\\'
    por xmm1, xmm2
    pxor xmm0, xmm6                   # unsigned->signed
    movdqa xmm2, xmm7
    pcmpgtb xmm2, xmm0                # 0xa0 >s (b^0x80) <=> b <u 0x20
    por xmm1, xmm2
    pmovmskb eax, xmm1
    test eax, eax
    jnz 101f
    add rcx, 16
    jmp 100b
101: bsf eax, eax
    add rcx, rax
    jmp 11f
10: cmp rcx, r12
    jae 11f
    movzx eax, byte ptr [rbx + rcx]
    cmp al, 0x20
    jb 11f
    cmp al, '"'
    je 11f
    cmp al, 92
    je 11f
    inc rcx
    jmp 10b
11: test rcx, rcx
    jz 12f
    mov rdi, rbx
    mov rsi, rcx
    add rbx, rcx
    sub r12, rcx
    call av_out
    test r12, r12
    jz 9f
12: movzx r13d, byte ptr [rbx]
    cmp r13b, '"'
    je 2f
    cmp r13b, 92
    je 2f
    cmp r13b, 10
    je 3f
    cmp r13b, 13
    je 4f
    cmp r13b, 9
    je 5f
    jmp 6f
2:  mov dil, 92
    call av_out_char
    mov edi, r13d
    call av_out_char
    jmp 8f
3:  strlit rdi, rsi, "\\n"
    call av_out
    jmp 8f
4:  strlit rdi, rsi, "\\r"
    call av_out
    jmp 8f
5:  strlit rdi, rsi, "\\t"
    call av_out
    jmp 8f
6:  strlit rdi, rsi, "\\u00"
    call av_out
    lea r8, [rip + hexdigits]
    mov eax, r13d
    shr eax, 4
    mov dil, [r8 + rax]
    call av_out_char
    lea r8, [rip + hexdigits]
    mov eax, r13d
    and eax, 15
    mov dil, [r8 + rax]
    call av_out_char
8:  inc rbx
    dec r12
    jmp 1b
9:  mov dil, '"'
    call av_out_char
    pop r13
    pop r12
    pop rbx
    ret

# Temporarily capture a standalone JSON value without disturbing outer JSON state.
# av_json_capture_begin(rdi = state[24])
.globl av_json_capture_begin
av_json_capture_begin:
    mov rax, [rip + av_out_len]
    mov [rdi], rax
    mov rax, [rip + json_depth]
    mov [rdi + 8], rax
    lea rcx, [rip + json_need]
    mov rdx, [rcx]                    # save json_need[0..7]
    mov [rdi + 16], rdx
    mov qword ptr [rip + json_depth], 0
    mov qword ptr [rcx], 0
    ret

# av_json_capture_end(rdi = state[24]) -> (rax = arena copy ptr, rdx = len)
.globl av_json_capture_end
av_json_capture_end:
    push rbx
    mov rbx, rdi
    mov rcx, [rbx]                    # saved out_len
    lea rdi, [rip + av_out_buf]
    add rdi, rcx
    mov rsi, [rip + av_out_len]
    sub rsi, rcx
    call av_dup
    mov rcx, [rbx]
    mov [rip + av_out_len], rcx
    mov rcx, [rbx + 8]
    mov [rip + json_depth], rcx
    mov rcx, [rbx + 16]
    mov [rip + json_need], rcx        # restore json_need[0..7]
    pop rbx
    ret

# ------------------------------------------------------------ JSON writer --
json_sep:
    mov rax, [rip + json_depth]
    lea rcx, [rip + json_need]
    cmp byte ptr [rcx + rax], 0
    mov byte ptr [rcx + rax], 1
    je 1f
    mov dil, ','
    jmp av_out_char
1:  ret

json_push:
    mov rax, [rip + json_depth]
    cmp rax, 62
    jae 1f
    inc rax
    mov [rip + json_depth], rax
    lea rcx, [rip + json_need]
    mov byte ptr [rcx + rax], 0
1:  ret

json_pop:
    mov rax, [rip + json_depth]
    test rax, rax
    jz 1f
    dec rax
    mov [rip + json_depth], rax
1:  ret

.globl av_json_begin_obj
av_json_begin_obj:
    call json_sep
    mov dil, '{'
    call av_out_char
    jmp json_push

.globl av_json_end_obj
av_json_end_obj:
    call json_pop
    mov dil, '}'
    jmp av_out_char

.globl av_json_begin_arr
av_json_begin_arr:
    call json_sep
    mov dil, '['
    call av_out_char
    jmp json_push

.globl av_json_end_arr
av_json_end_arr:
    call json_pop
    mov dil, ']'
    jmp av_out_char

# key from (rdi,rsi)
.globl av_json_key_n
av_json_key_n:
    push rdi
    push rsi
    call json_sep
    pop rsi
    pop rdi
    call av_out_json_str
    mov dil, ':'
    call av_out_char
    mov rax, [rip + json_depth]
    lea rcx, [rip + json_need]
    mov byte ptr [rcx + rax], 0
    ret

# key from C string rdi
.globl av_json_key
av_json_key:
    push rdi
    call av_strlen
    pop rdi
    mov rsi, rax
    jmp av_json_key_n

.globl av_json_str
av_json_str:
    push rdi
    push rsi
    call json_sep
    pop rsi
    pop rdi
    jmp av_out_json_str

.globl av_json_raw
av_json_raw:
    push rdi
    push rsi
    call json_sep
    pop rsi
    pop rdi
    jmp av_out

.globl av_json_int
av_json_int:
    push rdi
    call json_sep
    pop rdi
    jmp av_out_int

.globl av_json_null
av_json_null:
    call json_sep
    strlit rdi, rsi, "null"
    jmp av_out

.globl av_json_bool
av_json_bool:
    push rdi
    call json_sep
    pop rdi
    test rdi, rdi
    jz 1f
    strlit rdi, rsi, "true"
    jmp av_out
1:  strlit rdi, rsi, "false"
    jmp av_out

# ------------------------------------------------------------- printing ----
# rax = 0 ok / -1 error   <- av_write_all(rdi = fd, rsi = p, rdx = len)
.globl av_write_all
av_write_all:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
1:  test r13, r13
    jz 8f
    mov eax, SYS_write
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    syscall
    cmp rax, -4
    je 1b
    test rax, rax
    jle 9f
    add r12, rax
    sub r13, rax
    jmp 1b
8:  xor eax, eax
    jmp 7f
9:  mov rax, -1
7:  pop r13
    pop r12
    pop rbx
    ret

.globl av_print
av_print:
    mov rdx, rsi
    mov rsi, rdi
    mov edi, 1
    jmp av_write_all

.globl av_print_cstr
av_print_cstr:
    push rdi
    call av_strlen
    pop rsi
    mov rdx, rax
    mov edi, 1
    jmp av_write_all

.globl av_eprint_cstr
av_eprint_cstr:
    push rdi
    call av_strlen
    pop rsi
    mov rdx, rax
    mov edi, 2
    jmp av_write_all

.globl av_print_int
av_print_int:
    sub rsp, 40
    mov rsi, rsp
    call av_itoa
    mov rsi, rax
    mov rdi, rsp
    call av_print
    add rsp, 40
    ret

# ----------------------------------------------------------------- time ----
# rax = unix seconds (uses user-space vDSO CLOCK_REALTIME_COARSE on full Linux: ~2ns, 0 syscalls)
.globl av_now
av_now:
    sub rsp, 24
.ifndef AV_TINY
.ifndef AV_EMBEDDED
    mov edi, 5                # CLOCK_REALTIME_COARSE (user-space vDSO)
    mov rsi, rsp
    call clock_gettime@PLT
    jmp 1f
.endif
.endif
    mov eax, SYS_clock_gettime
    xor edi, edi              # CLOCK_REALTIME
    mov rsi, rsp
    syscall
1:  mov rax, [rsp]
    add rsp, 24
    ret

# rax = monotonic microseconds (uses user-space vDSO CLOCK_MONOTONIC on full Linux)
.globl av_now_us
av_now_us:
    sub rsp, 24
.ifndef AV_TINY
.ifndef AV_EMBEDDED
    mov edi, 1                # CLOCK_MONOTONIC (user-space vDSO)
    mov rsi, rsp
    call clock_gettime@PLT
    jmp 1f
.endif
.endif
    mov eax, SYS_clock_gettime
    mov edi, 1                # CLOCK_MONOTONIC
    mov rsi, rsp
    syscall
1:  imul rax, [rsp], 1000000
    mov rcx, rax
    mov rax, [rsp + 8]
    xor edx, edx
    mov r8d, 1000
    div r8
    add rax, rcx
    add rsp, 24
    ret

# write rdi (0..99) as two digits at rsi
put2:
    mov eax, edi
    xor edx, edx
    mov ecx, 10
    div ecx
    add al, '0'
    add dl, '0'
    mov [rsi], al
    mov [rsi + 1], dl
    ret

# Format unix time rdi as "YYYY-MM-DD HH:MM:SS" at rsi; rax = 19
.globl av_fmt_time
av_fmt_time:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r15, rsi
    mov rax, rdi
    xor edx, edx
    mov ecx, 86400
    div rcx
    mov r14, rdx              # seconds of day
    add rax, 719468           # z
    xor edx, edx
    mov ecx, 146097
    div rcx                   # rax = era, rdx = doe
    mov r12, rax              # era
    mov rbx, rdx              # doe
    # yoe = (doe - doe/1460 + doe/36524 - doe/146096) / 365
    mov rax, rbx
    xor edx, edx
    mov ecx, 1460
    div rcx
    mov r8, rbx
    sub r8, rax
    mov rax, rbx
    xor edx, edx
    mov ecx, 36524
    div rcx
    add r8, rax
    mov rax, rbx
    xor edx, edx
    mov ecx, 146096
    div rcx
    sub r8, rax
    mov rax, r8
    xor edx, edx
    mov ecx, 365
    div rcx
    mov r13, rax              # yoe
    # doy = doe - (365*yoe + yoe/4 - yoe/100)
    imul r8, r13, 365
    mov rax, r13
    shr rax, 2
    add r8, rax
    mov rax, r13
    xor edx, edx
    mov ecx, 100
    div rcx
    sub r8, rax
    mov r9, rbx
    sub r9, r8                # doy
    # mp = (5*doy + 2)/153
    imul rax, r9, 5
    add rax, 2
    xor edx, edx
    mov ecx, 153
    div rcx
    mov r10, rax              # mp
    # d = doy - (153*mp+2)/5 + 1
    imul rax, r10, 153
    add rax, 2
    xor edx, edx
    mov ecx, 5
    div rcx
    mov r11, r9
    sub r11, rax
    inc r11                   # day
    # m = mp < 10 ? mp+3 : mp-9
    lea rcx, [r10 + 3]
    cmp r10, 10
    jb 1f
    lea rcx, [r10 - 9]
1:  # y = yoe + era*400 + (m <= 2)
    imul rax, r12, 400
    add rax, r13
    cmp rcx, 2
    ja 2f
    inc rax
2:  mov r12, rcx              # month
    mov r13, r11              # day
    # year: 4 digits
    xor edx, edx
    mov ecx, 100
    div rcx
    mov rbx, rdx
    mov edi, eax
    mov rsi, r15
    call put2
    mov edi, ebx
    lea rsi, [r15 + 2]
    call put2
    mov byte ptr [r15 + 4], '-'
    mov edi, r12d
    lea rsi, [r15 + 5]
    call put2
    mov byte ptr [r15 + 7], '-'
    mov edi, r13d
    lea rsi, [r15 + 8]
    call put2
    mov byte ptr [r15 + 10], ' '
    mov rax, r14
    xor edx, edx
    mov ecx, 3600
    div rcx
    mov rbx, rdx
    mov edi, eax
    lea rsi, [r15 + 11]
    call put2
    mov byte ptr [r15 + 13], ':'
    mov rax, rbx
    xor edx, edx
    mov ecx, 60
    div rcx
    mov rbx, rdx
    mov edi, eax
    lea rsi, [r15 + 14]
    call put2
    mov byte ptr [r15 + 16], ':'
    mov edi, ebx
    lea rsi, [r15 + 17]
    call put2
    mov eax, 19
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# --------------------------------------------------------------- random ----
# fill rdi with rsi random bytes
.globl av_random
av_random:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
1:  test r12, r12
    jz 9f
    mov eax, SYS_getrandom
    mov rdi, rbx
    mov rsi, r12
    xor edx, edx
    syscall
    cmp rax, -4
    je 1b
    test rax, rax
    jle 8f
    add rbx, rax
    sub r12, rax
    jmp 1b
8:  cstr rdi, "getrandom failed"
    jmp av_panic
9:  pop r12
    pop rbx
    ret

# rax = new arena hex string of rdi random bytes, rdx = 2*rdi
.globl av_random_hex
av_random_hex:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    sub rsp, 64
    mov rdi, rsp
    mov rsi, rbx
    call av_random
    lea rdi, [rbx*2 + 1]
    call av_alloc
    mov r12, rax
    mov rdi, rsp
    mov rsi, rbx
    mov rdx, r12
    call av_hex
    mov byte ptr [r12 + rbx*2], 0
    mov rax, r12
    lea rdx, [rbx*2]
    add rsp, 64
    pop r13
    pop r12
    pop rbx
    ret

# ---------------------------------------------------------------- files ----
# rax = ptr (NUL-terminated, in arena) or 0, rdx = len  <- av_read_file(rdi = path)
.globl av_read_file
av_read_file:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 144              # struct stat
    mov eax, SYS_open
    mov esi, O_RDONLY
    xor edx, edx
    syscall
    test rax, rax
    js 8f
    mov rbx, rax              # fd
    mov eax, SYS_fstat
    mov rdi, rbx
    mov rsi, rsp
    syscall
    test rax, rax
    jnz 7f
    mov eax, [rsp + 24]       # st_mode
    and eax, 0xF000
    cmp eax, 0x8000           # S_IFREG
    jne 7f
    mov r12, [rsp + 48]       # st_size
    lea rdi, [r12 + 1]
    call av_alloc
    mov r13, rax
    xor r14d, r14d
1:  cmp r14, r12
    jae 2f
    mov eax, SYS_read
    mov rdi, rbx
    lea rsi, [r13 + r14]
    mov rdx, r12
    sub rdx, r14
    syscall
    cmp rax, -4
    je 1b
    test rax, rax
    jle 2f
    add r14, rax
    jmp 1b
2:  mov byte ptr [r13 + r14], 0
    mov eax, SYS_close
    mov rdi, rbx
    syscall
    mov rax, r13
    mov rdx, r14
    jmp 9f
7:  mov eax, SYS_close
    mov rdi, rbx
    syscall
8:  xor eax, eax
    xor edx, edx
9:  add rsp, 144
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# append (rsi,rdx) to file rdi (C string path)
.globl av_append_file
av_append_file:
    push rbx
    push r12
    push r13
    mov r12, rsi
    mov r13, rdx
    mov eax, SYS_open
    mov esi, O_WRONLY | O_CREAT | O_APPEND
    mov edx, 0644
    syscall
    test rax, rax
    js 9f
    mov rbx, rax
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call av_write_all
    mov eax, SYS_close
    mov rdi, rbx
    syscall
9:  pop r13
    pop r12
    pop rbx
    ret

# ---------------------------------------------------------------- logging --
# av_log(rdi = level C string, rsi = msg, rdx = len)
# Line format is Laravel's: "[2026-01-01 12:00:00] local.ERROR: message".
#   LOG_LEVEL    debug (default) | info | notice | warning | error | critical |
#                alert | emergency: lower levels are dropped
#   LOG_CHANNEL  single (storage/logs/asmvel.log, default) | daily
#                (storage/logs/asmvel-YYYY-MM-DD.log) | stderr | null
.globl av_log
av_log:
    push rbx
    push r12
    push r13
    sub rsp, 48                       # [0] time text  [24] rank  [32] channel
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call log_rank
    mov [rsp + 24], rax
    cstr rdi, "LOG_LEVEL"
    call av_env
    test rdx, rdx
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call log_rank
    cmp [rsp + 24], rax
    jb 9f
1:  cstr rdi, "LOG_CHANNEL"
    call av_env
    mov [rsp + 32], rax
    mov [rsp + 40], rdx
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "null"
    call av_streq_cstr
    test eax, eax
    jnz 9f
    call av_sb_reset
    mov dil, '['
    call av_sb_char
    call av_now
    mov rdi, rax
    mov rsi, rsp
    call av_fmt_time
    mov rdi, rsp
    mov rsi, rax
    call av_sb_mem
    cstr rdi, "] "
    call av_sb_cstr
    cstr rdi, "APP_ENV"
    call av_env
    test rdx, rdx
    jnz 2f
    strlit rax, rdx, "production"
2:  mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
    mov dil, '.'
    call av_sb_char
    mov [rsp + 24], rbx               # level, upper-cased
3:  mov rdi, [rsp + 24]
    movzx eax, byte ptr [rdi]
    test eax, eax
    jz 4f
    inc qword ptr [rsp + 24]
    lea ecx, [rax - 'a']
    cmp ecx, 25
    ja 31f
    sub eax, 32
31: mov edi, eax
    call av_sb_char
    jmp 3b
4:  cstr rdi, ": "
    call av_sb_cstr
    mov rdi, r12
    mov rsi, r13
    call av_sb_mem
    mov dil, 10
    call av_sb_char
    call av_sb_finish
    mov r12, rax                      # the line
    mov r13, rdx
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    cstr rdx, "stderr"
    call av_streq_cstr
    test eax, eax
    jz 5f
    mov edi, 2
    mov rsi, r12
    mov rdx, r13
    call av_write_all
    jmp 9f
5:  mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    cstr rdx, "daily"
    call av_streq_cstr
    lea rdi, [rip + log_path]
    test eax, eax
    jz 6f
    call av_sb_reset
    cstr rdi, "storage/logs/asmvel-"
    call av_sb_cstr
    mov rdi, rsp                      # "YYYY-MM-DD"
    mov esi, 10
    call av_sb_mem
    cstr rdi, ".log"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
6:  push rdi
    sub rsp, 8
    mov rsi, r12
    mov rdx, r13
    call av_append_file
    test rax, rax
    jz 61f
    cstr rdi, "storage/logs"
    call av_mkdir_p
    mov rdi, [rsp + 8]
    mov rsi, r12
    mov rdx, r13
    call av_append_file
61: add rsp, 16
9:  add rsp, 48
    pop r13
    pop r12
    pop rbx
    ret

# rax = rank of level name (rdi,rsi): debug 0 ... emergency 7 (unknown: 0)
log_rank:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    xor r13d, r13d
1:  lea rax, [rip + log_levels]
    mov rdx, [rax + r13*8]
    test rdx, rdx
    jz 8f
    push rdx
    sub rsp, 8
    mov rdi, rdx
    call av_strlen
    mov rcx, rax
    add rsp, 8
    pop rdx
    mov rdi, rbx
    mov rsi, r12
    call av_streq_ci
    test eax, eax
    jnz 9f
    inc r13
    jmp 1b
8:  xor r13d, r13d
9:  mov rax, r13
    pop r13
    pop r12
    pop rbx
    ret

### Auto-detect available server CPU cores via Linux sched_getaffinity (204)
### (respects taskset, cpusets & Docker --cpuset-cpus; supports up to 1024 cores).
### Returns rax >= 1.
.globl av_cpu_count
av_cpu_count:
    push rbx
    sub rsp, 136                      # 128-byte cpu_set_t mask + alignment
    xor eax, eax
    mov rdi, rsp
    mov ecx, 16
    rep stosq
    mov eax, 204                      # SYS_sched_getaffinity
    xor edi, edi
    mov esi, 128
    mov rdx, rsp
    syscall
    test rax, rax
    jle .Lcc_one
    mov rcx, rax
    xor ebx, ebx
    xor r8d, r8d
1:  cmp r8, rcx
    jae .Lcc_done
    movzx edx, byte ptr [rsp + r8]
2:  test edx, edx
    jz 3f
    mov eax, edx
    and eax, 1
    add ebx, eax
    shr edx, 1
    jmp 2b
3:  inc r8
    jmp 1b
.Lcc_done:
    test ebx, ebx
    jz .Lcc_one
    mov eax, ebx
    jmp .Lcc_ret
.Lcc_one:
    mov eax, 1
.Lcc_ret:
    add rsp, 136
    pop rbx
    ret
