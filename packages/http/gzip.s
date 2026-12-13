# ============================================================================
#  gzip.s - Native RFC 1952 gzip (libz persistent z_stream) & RFC 9110 §12.5.3
#           Accept-Encoding negotiation (honoring q=0, BREACH HTML protection)
# ============================================================================
.include "asmvel.inc"

.equ GZIP_CAP, 2*1024*1024

.bss
.balign 16
.globl av_gzip_buf
av_gzip_buf:  .skip GZIP_CAP
z_stream:     .skip 112

.data
.balign 8
gzip_ready:   .quad 0
gzip_mode:    .quad -1                # -1=init, 0=off, 1=api+assets (default), 2=all

.text

# Compress (rdi, rsi) with RFC 1952 gzip via persistent z_stream -> rax = len (or 0 on fail)
.globl av_gzip_compress
av_gzip_compress:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    cmp qword ptr [rip + gzip_ready], 0
    jne 1f
    lea rdi, [rip + z_stream]
    xor eax, eax
    mov ecx, 112
    rep stosb
    call zlibVersion@PLT
    mov r8, rax
    sub rsp, 16
    mov [rsp], r8                     # arg 7: version
    mov qword ptr [rsp + 8], 112      # arg 8: stream_size
    lea rdi, [rip + z_stream]
    mov esi, 1                        # Z_BEST_SPEED
    mov edx, 8                        # Z_DEFLATED
    mov ecx, 31                       # 15 + 16 = RFC 1952 gzip
    mov r8d, 8                        # memLevel
    xor r9d, r9d                      # Z_DEFAULT_STRATEGY
    call deflateInit2_@PLT
    add rsp, 16
    test eax, eax
    jnz 8f
    mov qword ptr [rip + gzip_ready], 1
    jmp 2f
1:  lea rdi, [rip + z_stream]
    call deflateReset@PLT
    test eax, eax
    jnz 8f
2:  lea rax, [rip + z_stream]
    mov [rax], rbx                    # next_in
    mov [rax + 8], r12d               # avail_in
    lea rcx, [rip + av_gzip_buf]
    mov [rax + 24], rcx               # next_out
    mov dword ptr [rax + 32], GZIP_CAP
    mov rdi, rax
    mov esi, 4                        # Z_FINISH
    call deflate@PLT
    cmp eax, 1                        # Z_STREAM_END
    jne 8f
    mov rax, [rip + z_stream + 40]    # total_out
    jmp 9f
8:  xor eax, eax
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# av_gzip_should(rdi = resp_status, rsi = resp_ctype C str) -> eax = 1 if should gzip
.globl av_gzip_should
av_gzip_should:
    push rbx
    push r12
    push r13
    mov r13, rsi                      # resp_ctype
    mov rbx, rdi                      # resp_status
    mov rax, [rip + gzip_mode]
    test rax, rax
    jns 0f
    mov qword ptr [rip + gzip_mode], 1
    cstr rdi, "GZIP_RESPONSES"
    call av_env
    test rdx, rdx
    jz 0f
    mov r12, rdx
    sub rsp, 16
    mov [rsp], rbx
    mov rbx, rax
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "false"
    call av_streq_cstr
    test eax, eax
    jnz 10f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "off"
    call av_streq_cstr
    test eax, eax
    jnz 10f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "all"
    call av_streq_cstr
    mov rbx, [rsp]
    add rsp, 16
    test eax, eax
    jz 0f
    mov qword ptr [rip + gzip_mode], 2
    jmp 0f
10: mov rbx, [rsp]
    add rsp, 16
    mov qword ptr [rip + gzip_mode], 0
0:  cmp qword ptr [rip + gzip_mode], 0
    je 8f
    cmp rbx, 204
    je 8f
    cmp rbx, 304
    je 8f
    cmp rbx, 200
    jb 8f
    cmp qword ptr [rip + av_out_len], 32
    jb 8f
    # Check Accept-Encoding contains "gzip" (and honor RFC 9110 §12.5.3 q=0 refusal)
    cstr rdi, "Accept-Encoding"
    call av_header
    test rax, rax
    jz 8f
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, "gzip"
    call av_find_ci
    test rax, rax
    js 8f
    lea rcx, [rbx + rax + 4]          # after "gzip"
    lea r8, [rbx + r12]               # end of header
.Lgq_ws1:
    cmp rcx, r8
    jae .Lgq_ok
    cmp byte ptr [rcx], ' '
    je 11f
    cmp byte ptr [rcx], 9
    jne 12f
11: inc rcx
    jmp .Lgq_ws1
12: cmp byte ptr [rcx], ';'
    jne .Lgq_ok
    inc rcx
.Lgq_ws2:
    cmp rcx, r8
    jae .Lgq_ok
    cmp byte ptr [rcx], ' '
    je 13f
    cmp byte ptr [rcx], 9
    jne 14f
13: inc rcx
    jmp .Lgq_ws2
14: lea rax, [rcx + 2]
    cmp rax, r8
    jae .Lgq_ok
    movzx eax, byte ptr [rcx]
    or eax, 0x20
    cmp al, 'q'
    jne .Lgq_ok
    cmp byte ptr [rcx + 1], '='
    jne .Lgq_ok
    add rcx, 2
    cmp byte ptr [rcx], '0'
    jne .Lgq_ok
    inc rcx
15: cmp rcx, r8
    jae 8f                            # q=0 -> refuse gzip
    movzx eax, byte ptr [rcx]
    cmp al, ','
    je 8f
    cmp al, ';'
    je 8f
    cmp al, ' '
    je 8f
    cmp al, '1'
    jb 16f
    cmp al, '9'
    jbe .Lgq_ok
16: inc rcx
    jmp 15b
.Lgq_ok:
    mov rbx, r13
    mov rdi, rbx
    call av_strlen
    mov r12, rax
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "application/json"
    call av_starts_with
    test eax, eax
    jnz 7f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "text/css"
    call av_starts_with
    test eax, eax
    jnz 7f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "text/javascript"
    call av_starts_with
    test eax, eax
    jnz 7f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "application/javascript"
    call av_starts_with
    test eax, eax
    jnz 7f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "text/plain"
    call av_starts_with
    test eax, eax
    jnz 7f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "image/svg+xml"
    call av_starts_with
    test eax, eax
    jnz 7f
    cmp qword ptr [rip + gzip_mode], 2
    jne 8f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "text/html"
    call av_starts_with
    test eax, eax
    jnz 7f
8:  xor eax, eax
    jmp 9f
7:  mov eax, 1
9:  pop r13
    pop r12
    pop rbx
    ret
