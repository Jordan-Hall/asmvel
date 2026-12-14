# ============================================================================
#  gzip.s - Modern Content-Encoding Engine:
#             RFC 8878 Zstandard (zstd) via libzstd.so.1 (persistent CCtx)
#             RFC 7932 Brotli (br) via libbrotlienc.so.1
#             RFC 1952 Gzip (gzip) via libz (persistent z_stream)
#           Full RFC 9110 §12.5.3 Accept-Encoding q-value negotiation
#           + BREACH HTML protection (default: APIs & assets)
# ============================================================================
.include "asmvel.inc"

.equ GZIP_CAP,   2*1024*1024
.equ RTLD_LAZY,  1

.equ ENC_NONE,   0
.equ ENC_GZIP,   1
.equ ENC_BR,     2
.equ ENC_ZSTD,   3

.bss
.balign 16
.globl av_gzip_buf
av_gzip_buf:  .skip GZIP_CAP
z_stream:     .skip 112

.data
.balign 8
gzip_ready:     .quad 0
gzip_mode:      .quad -1              # -1=init, 0=off, 1=api+assets (default), 2=all
codecs_probed:  .quad 0
fn_zstd_cctx:   .quad 0               # ZSTD_CCtx*
fn_zstd_comp:   .quad 0               # ZSTD_compressCCtx
fn_br_comp:     .quad 0               # BrotliEncoderCompress
fn_ldef_ctx:    .quad 0               # libdeflate_compressor*
fn_ldef_gzip:   .quad 0               # libdeflate_gzip_compress

.section .rodata
enc_name_gzip:  .asciz "gzip"
enc_name_br:    .asciz "br"
enc_name_zstd:  .asciz "zstd"

.text

# Lazily probe libzstd.so.1 and libbrotlienc.so.1 via dlopen (zero hard link dep!)
probe_modern_codecs:
    cmp qword ptr [rip + codecs_probed], 0
    jne 9f
    push rbx
    mov qword ptr [rip + codecs_probed], 1
    # 1) Try libzstd.so.1 (RFC 8878)
    cstr rdi, "libzstd.so.1"
    mov esi, RTLD_LAZY
    call dlopen@PLT
    test rax, rax
    jz 2f
    mov rbx, rax
    mov rdi, rbx
    cstr rsi, "ZSTD_createCCtx"
    call dlsym@PLT
    test rax, rax
    jz 2f
    call rax
    test rax, rax
    jz 2f
    mov [rip + fn_zstd_cctx], rax
    mov rdi, rbx
    cstr rsi, "ZSTD_compressCCtx"
    call dlsym@PLT
    mov [rip + fn_zstd_comp], rax
2:  # 2) Try libbrotlienc.so.1 (RFC 7932)
    cstr rdi, "libbrotlienc.so.1"
    mov esi, RTLD_LAZY
    call dlopen@PLT
    test rax, rax
    jz 3f
    mov rdi, rax
    cstr rsi, "BrotliEncoderCompress"
    call dlsym@PLT
    mov [rip + fn_br_comp], rax
3:  # 3) Try libdeflate.so.0 (2.5x-3.5x faster RFC 1952 gzip than stock libz!)
    cstr rdi, "libdeflate.so.0"
    mov esi, RTLD_LAZY
    call dlopen@PLT
    test rax, rax
    jz 8f
    mov rbx, rax
    mov rdi, rbx
    cstr rsi, "libdeflate_alloc_compressor"
    call dlsym@PLT
    test rax, rax
    jz 8f
    mov edi, 1                        # level 1 = ultra-fast SIMD RFC 1952 gzip
    call rax
    test rax, rax
    jz 8f
    mov [rip + fn_ldef_ctx], rax
    mov rdi, rbx
    cstr rsi, "libdeflate_gzip_compress"
    call dlsym@PLT
    mov [rip + fn_ldef_gzip], rax
8:  pop rbx
9:  ret

# Compress (rdi, rsi) with RFC 1952 gzip via libdeflate (fast path) or persistent z_stream -> rax = len (or 0)
.globl av_gzip_compress
av_gzip_compress:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    cmp qword ptr [rip + codecs_probed], 0
    jne .Lgz_chk_ldef
    call probe_modern_codecs
.Lgz_chk_ldef:
    mov rax, [rip + fn_ldef_gzip]
    test rax, rax
    jz .Lgz_zlib
    mov rdi, [rip + fn_ldef_ctx]
    test rdi, rdi
    jz .Lgz_zlib
    # size_t libdeflate_gzip_compress(compressor, in, in_nbytes, out, out_nbytes_avail)
    mov rsi, rbx
    mov rdx, r12
    lea rcx, [rip + av_gzip_buf]
    mov r8d, GZIP_CAP
    call rax
    test rax, rax
    jz 8f
    add rsp, 8
    pop r12
    pop rbx
    ret
.Lgz_zlib:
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

# Compress (rdi, rsi) with RFC 8878 Zstandard -> rax = len (or 0 on fail)
av_zstd_compress:
    sub rsp, 8
    mov rax, [rip + fn_zstd_comp]
    test rax, rax
    jz 8f
    mov rcx, rdi                      # src
    mov r8, rsi                       # srcSize
    mov rdi, [rip + fn_zstd_cctx]     # cctx
    lea rsi, [rip + av_gzip_buf]      # dst
    mov edx, GZIP_CAP                 # dstCapacity
    mov r9d, 3                        # compressionLevel = 3 (fast & tight)
    call rax
    # ZSTD_isError(code) is (code > (size_t)-120)
    cmp rax, -4096
    jae 8f
    add rsp, 8
    ret
8:  xor eax, eax
    add rsp, 8
    ret

# Compress (rdi, rsi) with RFC 7932 Brotli -> rax = len (or 0 on fail)
av_br_compress:
    sub rsp, 24                       # [0]=encoded_size, [8..15]=7th arg
    mov rax, [rip + fn_br_comp]
    test rax, rax
    jz 8f
    mov qword ptr [rsp], GZIP_CAP
    # BrotliEncoderCompress(quality=4, lgwin=22, mode=0, input_size=rsi, input_buffer=rdi,
    #                       &encoded_size, encoded_buffer)
    mov r8, rdi                       # input_buffer
    mov rcx, rsi                      # input_size
    mov edi, 4                        # quality 4 (fast dynamic web)
    mov esi, 22                       # lgwin
    xor edx, edx                      # BROTLI_MODE_GENERIC
    lea r9, [rsp]                     # &encoded_size
    lea r10, [rip + av_gzip_buf]
    mov [rsp + 8], r10                # 7th arg on stack? Wait: 7th arg is at [rsp] at call site!
    # Shift stack so 7th arg is at [rsp] (16-byte aligned before call!)
    sub rsp, 16
    mov [rsp], r10
    lea r9, [rsp + 16]                # &encoded_size
    call rax
    add rsp, 16
    test eax, eax
    jz 8f
    mov rax, [rsp]
    add rsp, 24
    ret
8:  xor eax, eax
    add rsp, 24
    ret

# av_compress_encode(rdi = src, rsi = len, edx = codec) -> rax = compressed_len (or 0)
.globl av_compress_encode
av_compress_encode:
    cmp edx, ENC_ZSTD
    je av_zstd_compress
    cmp edx, ENC_BR
    je av_br_compress
    cmp edx, ENC_GZIP
    je av_gzip_compress
    xor eax, eax
    ret

# av_compress_name(edi = codec) -> rax = C string
.globl av_compress_name
av_compress_name:
    cmp edi, ENC_ZSTD
    je 3f
    cmp edi, ENC_BR
    je 2f
    lea rax, [rip + enc_name_gzip]
    ret
2:  lea rax, [rip + enc_name_br]
    ret
3:  lea rax, [rip + enc_name_zstd]
    ret

# Parse q-value (0..1000) for exact token (rdx, rcx) inside Accept-Encoding (rdi, rsi)
# Returns rax = -1 if token absent, 0..1000 if present (default 1000 if no ;q=)
ae_token_q:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                      # cur
    lea r12, [rdi + rsi]              # end
    mov r13, rdx                      # tok_p
    mov r14, rcx                      # tok_l
.Lae_item:
    # Skip leading whitespace / commas
    cmp rbx, r12
    jae .Lae_absent
    movzx eax, byte ptr [rbx]
    cmp al, ' '
    je 1f
    cmp al, 9
    je 1f
    cmp al, ','
    jne 2f
1:  inc rbx
    jmp .Lae_item
2:  # Token start = rbx; find end of token (',' or ';' or ws)
    mov r15, rbx
3:  cmp r15, r12
    jae 4f
    movzx eax, byte ptr [r15]
    cmp al, ','
    je 4f
    cmp al, ';'
    je 4f
    cmp al, ' '
    je 4f
    cmp al, 9
    je 4f
    inc r15
    jmp 3b
4:  # Compare [rbx..r15) with (r13, r14) case-insensitively
    mov rdi, rbx
    mov rsi, r15
    sub rsi, rbx
    mov rdx, r13
    mov rcx, r14
    call av_streq_ci
    test eax, eax
    jnz .Lae_matched
    # Skip to next ','
    mov rbx, r15
5:  cmp rbx, r12
    jae .Lae_absent
    cmp byte ptr [rbx], ','
    je 6f
    inc rbx
    jmp 5b
6:  inc rbx
    jmp .Lae_item

.Lae_matched:
    # Check optional ;q=<float> before ','
    mov rbx, r15
.Lae_mws:
    cmp rbx, r12
    jae .Lae_def1000
    movzx eax, byte ptr [rbx]
    cmp al, ' '
    je 11f
    cmp al, 9
    jne 12f
11: inc rbx
    jmp .Lae_mws
12: cmp al, ';'
    jne .Lae_def1000
    inc rbx
.Lae_mws2:
    cmp rbx, r12
    jae .Lae_def1000
    movzx eax, byte ptr [rbx]
    cmp al, ' '
    je 13f
    cmp al, 9
    jne 14f
13: inc rbx
    jmp .Lae_mws2
14: lea rax, [rbx + 2]
    cmp rax, r12
    jae .Lae_def1000
    movzx eax, byte ptr [rbx]
    or eax, 0x20
    cmp al, 'q'
    jne .Lae_def1000
    cmp byte ptr [rbx + 1], '='
    jne .Lae_def1000
    add rbx, 2
    # Parse 0..1 with up to 3 decimal places -> 0..1000
    movzx eax, byte ptr [rbx]
    cmp al, '1'
    je .Lae_def1000
    cmp al, '0'
    jne .Lae_def1000
    inc rbx
    xor eax, eax                      # acc = 0
    cmp rbx, r12
    jae .Lae_ret
    cmp byte ptr [rbx], '.'
    jne .Lae_ret
    inc rbx
    # 1st fractional digit (*100)
    cmp rbx, r12
    jae .Lae_ret
    movzx ecx, byte ptr [rbx]
    sub ecx, '0'
    cmp ecx, 9
    ja .Lae_ret
    imul ecx, ecx, 100
    add eax, ecx
    inc rbx
    # 2nd fractional digit (*10)
    cmp rbx, r12
    jae .Lae_ret
    movzx ecx, byte ptr [rbx]
    sub ecx, '0'
    cmp ecx, 9
    ja .Lae_ret
    imul ecx, ecx, 10
    add eax, ecx
    inc rbx
    # 3rd fractional digit (*1)
    cmp rbx, r12
    jae .Lae_ret
    movzx ecx, byte ptr [rbx]
    sub ecx, '0'
    cmp ecx, 9
    ja .Lae_ret
    add eax, ecx
    jmp .Lae_ret
.Lae_def1000:
    mov eax, 1000
    jmp .Lae_ret
.Lae_absent:
    mov rax, -1
.Lae_ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_compress_negotiate(rdi = resp_status, rsi = resp_ctype C str)
# -> eax = ENC_NONE(0), ENC_GZIP(1), ENC_BR(2), or ENC_ZSTD(3)
.globl av_compress_negotiate
.globl av_gzip_should
av_gzip_should:
av_compress_negotiate:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                       # [0]=q_zstd, [8]=q_br, [16]=q_gzip
    mov r13, rsi                      # resp_ctype
    mov rbx, rdi                      # resp_status
    mov rax, [rip + gzip_mode]
    test rax, rax
    jns 0f
    mov qword ptr [rip + gzip_mode], 1
    cstr rdi, "COMPRESS_ENABLED"
    call av_env
    test rdx, rdx
    jz .Lcn_chk_gr
    cmp byte ptr [rax], '0'
    je 10f
    cmp byte ptr [rax], 'f'
    je 10f
.Lcn_chk_gr:
    cstr rdi, "GZIP_RESPONSES"
    call av_env
    test rdx, rdx
    jz 0f
    mov r12, rdx
    mov r14, rax
    mov rdi, r14
    mov rsi, r12
    cstr rdx, "false"
    call av_streq_cstr
    test eax, eax
    jnz 10f
    mov rdi, r14
    mov rsi, r12
    cstr rdx, "off"
    call av_streq_cstr
    test eax, eax
    jnz 10f
    mov rdi, r14
    mov rsi, r12
    cstr rdx, "all"
    call av_streq_cstr
    test eax, eax
    jz 0f
    mov qword ptr [rip + gzip_mode], 2
    jmp 0f
10: mov qword ptr [rip + gzip_mode], 0
0:  cmp qword ptr [rip + gzip_mode], 0
    je .Lcn_none
    cmp rbx, 204
    je .Lcn_none
    cmp rbx, 304
    je .Lcn_none
    cmp rbx, 200
    jb .Lcn_none
    cmp qword ptr [rip + av_out_len], 32
    jb .Lcn_none
    # Check content-type eligibility first (fast exit for binary/HTML)
    mov rdi, r13
    call av_strlen
    mov r12, rax
    mov rdi, r13
    mov rsi, r12
    cstr rdx, "application/json"
    call av_starts_with
    test eax, eax
    jnz .Lcn_ct_ok
    mov rdi, r13
    mov rsi, r12
    cstr rdx, "application/problem+json"
    call av_starts_with
    test eax, eax
    jnz .Lcn_ct_ok
    mov rdi, r13
    mov rsi, r12
    cstr rdx, "text/css"
    call av_starts_with
    test eax, eax
    jnz .Lcn_ct_ok
    mov rdi, r13
    mov rsi, r12
    cstr rdx, "text/javascript"
    call av_starts_with
    test eax, eax
    jnz .Lcn_ct_ok
    mov rdi, r13
    mov rsi, r12
    cstr rdx, "application/javascript"
    call av_starts_with
    test eax, eax
    jnz .Lcn_ct_ok
    mov rdi, r13
    mov rsi, r12
    cstr rdx, "text/plain"
    call av_starts_with
    test eax, eax
    jnz .Lcn_ct_ok
    mov rdi, r13
    mov rsi, r12
    cstr rdx, "image/svg+xml"
    call av_starts_with
    test eax, eax
    jnz .Lcn_ct_ok
    cmp qword ptr [rip + gzip_mode], 2
    jne .Lcn_none
    mov rdi, r13
    mov rsi, r12
    cstr rdx, "text/html"
    call av_starts_with
    test eax, eax
    jz .Lcn_none
.Lcn_ct_ok:
    cstr rdi, "Accept-Encoding"
    call av_header
    test rax, rax
    jz .Lcn_none
    mov r14, rax                      # ae_ptr
    mov r15, rdx                      # ae_len
    call probe_modern_codecs
    # Evaluate q-values for zstd, br, gzip
    mov qword ptr [rsp], 0
    cmp qword ptr [rip + fn_zstd_comp], 0
    je 21f
    mov rdi, r14
    mov rsi, r15
    strlit rdx, rcx, "zstd"
    call ae_token_q
    test rax, rax
    jle 21f
    mov [rsp], rax
21: mov qword ptr [rsp + 8], 0
    cmp qword ptr [rip + fn_br_comp], 0
    je 22f
    mov rdi, r14
    mov rsi, r15
    strlit rdx, rcx, "br"
    call ae_token_q
    test rax, rax
    jle 22f
    mov [rsp + 8], rax
22: mov qword ptr [rsp + 16], 0
    mov rdi, r14
    mov rsi, r15
    strlit rdx, rcx, "gzip"
    call ae_token_q
    test rax, rax
    jle 23f
    mov [rsp + 16], rax
23: # Select highest q > 0 with priority: zstd (3) > br (2) > gzip (1)
    xor eax, eax                      # best_codec = ENC_NONE
    xor ecx, ecx                      # best_q = 0
    mov rdx, [rsp]                    # q_zstd
    cmp rdx, rcx
    jle 24f
    mov rcx, rdx
    mov eax, ENC_ZSTD
24: mov rdx, [rsp + 8]                # q_br
    cmp rdx, rcx
    jle 25f
    mov rcx, rdx
    mov eax, ENC_BR
25: mov rdx, [rsp + 16]               # q_gzip
    cmp rdx, rcx
    jle 26f
    mov rcx, rdx
    mov eax, ENC_GZIP
26: jmp .Lcn_ret
.Lcn_none:
    xor eax, eax
.Lcn_ret:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
