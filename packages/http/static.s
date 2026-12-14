# ============================================================================
#  static.s - Static file server with full RFC 9110 §13 conditional requests
#             (If-Match, If-Unmodified-Since, If-None-Match [multi/weak/*],
#              If-Modified-Since, If-Range) & §14 byte ranges (206 / 416)
# ============================================================================
.include "asmvel.inc"

.weak av_active_ssl
.weak av_client_fd
.weak av_h1_active
.weak av_compress_negotiate

.bss
.balign 16
stat_buf:  .skip 144
lm_buf:    .skip 48

.section .rodata
.balign 8
mime_table:
    .quad ext_css,  mt_css,  ext_js,   mt_js,   ext_html, mt_html
    .quad ext_png,  mt_png,  ext_jpg,  mt_jpg,  ext_svg,  mt_svg
    .quad ext_ico,  mt_ico,  ext_txt,  mt_txt,  ext_json, mt_json
    .quad ext_gif,  mt_gif,  ext_webp, mt_webp, ext_pdf,  mt_pdf
    .quad ext_jpeg, mt_jpg
    .quad ext_woff2, mt_woff2, 0, mt_bin
ext_css:   .asciz ".css"
ext_js:    .asciz ".js"
ext_html:  .asciz ".html"
ext_png:   .asciz ".png"
ext_jpg:   .asciz ".jpg"
ext_svg:   .asciz ".svg"
ext_ico:   .asciz ".ico"
ext_txt:   .asciz ".txt"
ext_json:  .asciz ".json"
ext_woff2: .asciz ".woff2"
ext_gif:   .asciz ".gif"
ext_webp:  .asciz ".webp"
ext_pdf:   .asciz ".pdf"
ext_jpeg:  .asciz ".jpeg"
mt_gif:    .asciz "image/gif"
mt_webp:   .asciz "image/webp"
mt_pdf:    .asciz "application/pdf"
mt_css:    .asciz "text/css; charset=utf-8"
mt_js:     .asciz "text/javascript; charset=utf-8"
mt_html:   .asciz "text/html; charset=utf-8"
mt_png:    .asciz "image/png"
mt_jpg:    .asciz "image/jpeg"
mt_svg:    .asciz "image/svg+xml"
mt_ico:    .asciz "image/x-icon"
mt_txt:    .asciz "text/plain; charset=utf-8"
mt_json:   .asciz "application/json"
mt_woff2:  .asciz "font/woff2"
mt_bin:    .asciz "application/octet-stream"

.text

# etag_list_matches(rdi,rsi = header list, rdx,rcx = strong ETag "\"...\"", r8d = weak_ok (0/1))
# -> eax = 1 if "*" or any comma-separated ETag matches (RFC 9110 §8.8.3.2)
etag_list_matches:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                      # cursor
    lea r12, [rdi + rsi]              # end
    mov r13, rdx                      # target etag ptr
    mov r14, rcx                      # target etag len
    mov r15d, r8d                     # weak_ok
1:  cmp rbx, r12
    jae 8f
    # skip leading ws / commas
    movzx eax, byte ptr [rbx]
    cmp al, ' '
    je 11f
    cmp al, 9
    je 11f
    cmp al, ','
    jne 2f
11: inc rbx
    jmp 1b
2:  # find end of token (',' outside quotes or end)
    mov rdi, rbx
    xor ecx, ecx                      # in_quotes
21: cmp rdi, r12
    jae 22f
    movzx eax, byte ptr [rdi]
    cmp al, '"'
    jne 211f
    xor ecx, 1
    jmp 212f
211: test ecx, ecx
    jnz 212f
    cmp al, ','
    je 22f
212: inc rdi
    jmp 21b
22: # token is [rbx .. rdi); trim trailing ws
    mov rsi, rdi
    sub rsi, rbx
    sub rsp, 16
    mov [rsp], rdi                    # save next cursor
    mov rdi, rbx
    call av_trim
    mov rbx, [rsp]
    add rsp, 16
    # check "*"
    cmp rdx, 1
    jne 23f
    cmp byte ptr [rax], '*'
    je 7f
23: # optional weak prefix "W/"
    cmp rdx, 2
    jbe 24f
    cmp byte ptr [rax], 'W'
    jne 24f
    cmp byte ptr [rax + 1], '/'
    jne 24f
    test r15d, r15d
    jz 1b                             # strong comparison rejects weak ETags (RFC 9110 §8.8.3.2)
    add rax, 2
    sub rdx, 2
24: mov rdi, rax
    mov rsi, rdx
    mov rdx, r13
    mov rcx, r14
    call av_streq
    test eax, eax
    jnz 7f
    jmp 1b
7:  mov eax, 1
    jmp 9f
8:  xor eax, eax
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Serve static file under public/ with full RFC 9110 §13 & §14 support -> handles 404 if missing
.globl av_serve_static
av_serve_static:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 80                       # [0]=file_p, [8]=file_l, [16]=rstart, [24]=rend, [32]=mtime, [40]=lm_len, [48]=etag_p, [56]=etag_l, [64]=disk_path, [72]=ctype
    call av_path
    mov rbx, rax
    mov r12, rdx
    cmp r12, 1
    jbe .Ls_404
    # Reject traversal: "..", "\\"
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, ".."
    call av_find
    test rax, rax
    jns .Ls_404
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, "\\"
    call av_find
    test rax, rax
    jns .Ls_404
    call av_sb_reset
    cstr rdi, "public"
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_sb_finish
    mov r13, rax                      # disk path
    mov [rsp + 64], rax               # save disk_path for lazy open / sendfile
    # stat()
    mov eax, SYS_stat
    mov rdi, r13
    lea rsi, [rip + stat_buf]
    syscall
    test rax, rax
    js .Ls_404
    mov eax, [rip + stat_buf + 24]
    and eax, 0170000
    cmp eax, 0100000
    jne .Ls_404
    mov rax, [rip + stat_buf + 88]
    mov [rsp + 32], rax               # mtime
    # Build strong ETag: "<mtime>-<size>"
    call av_sb_reset
    mov dil, '"'
    call av_sb_char
    mov rdi, [rsp + 32]
    call av_sb_int
    mov dil, '-'
    call av_sb_char
    mov rdi, [rip + stat_buf + 48]
    call av_sb_int
    mov dil, '"'
    call av_sb_char
    call av_sb_finish
    mov [rsp + 48], rax               # etag_p
    mov [rsp + 56], rdx               # etag_l
    cstr rdi, "ETag"
    mov rsi, rax
    call av_add_header
    # Last-Modified
    mov rdi, [rsp + 32]
    lea rsi, [rip + lm_buf]
    call av_http_date
    mov [rsp + 40], rax
    cstr rdi, "Last-Modified"
    lea rsi, [rip + lm_buf]
    mov rdx, rax
    call av_add_header
    cstr rdi, "Accept-Ranges"
    strlit rsi, rdx, "bytes"
    call av_add_header

    # ---- RFC 9110 §13.2.2 Precedence of Conditional Request Evaluation ----
    # Step 1: If-Match (strong comparison -> 412 on mismatch)
    cstr rdi, "If-Match"
    call av_header
    test rax, rax
    jz .Ls_chk_ius
    mov rdi, rax
    mov rsi, rdx
    mov rdx, [rsp + 48]
    mov rcx, [rsp + 56]
    xor r8d, r8d                      # strong comparison
    call etag_list_matches
    test eax, eax
    jz .Ls_412
    jmp .Ls_chk_inm                   # §13.2.2: skip If-Unmodified-Since when If-Match present

.Ls_chk_ius:
    # Step 2: If-Unmodified-Since (if mtime > date -> 412)
    cstr rdi, "If-Unmodified-Since"
    call av_header
    test rax, rax
    jz .Ls_chk_inm
    mov rdi, rax
    mov rsi, rdx
    call av_parse_http_date
    test rax, rax
    js .Ls_chk_inm                    # invalid date is ignored per RFC 9110
    cmp [rsp + 32], rax
    jg .Ls_412

.Ls_chk_inm:
    # Step 3: If-None-Match (weak comparison -> 304 on GET/HEAD)
    cstr rdi, "If-None-Match"
    call av_header
    test rax, rax
    jz .Ls_chk_ims
    mov rdi, rax
    mov rsi, rdx
    mov rdx, [rsp + 48]
    mov rcx, [rsp + 56]
    mov r8d, 1                        # weak comparison allowed per §13.1.2
    call etag_list_matches
    test eax, eax
    jnz .Ls_304
    jmp .Ls_read_file                 # §13.1.3: MUST ignore If-Modified-Since when If-None-Match present

.Ls_chk_ims:
    # Step 4: If-Modified-Since (if mtime <= date -> 304)
    cstr rdi, "If-Modified-Since"
    call av_header
    test rax, rax
    jz .Ls_read_file
    mov rdi, rax
    mov rsi, rdx
    call av_parse_http_date
    test rax, rax
    js .Ls_read_file                  # invalid date is ignored per RFC 9110
    cmp [rsp + 32], rax
    jle .Ls_304

.Ls_read_file:
    # Record file size from stat_buf + 48 before opening/reading (allows zero-copy sendfile!)
    mov rax, [rip + stat_buf + 48]
    mov [rsp + 8], rax                # file_l
    mov qword ptr [rsp], 0            # file_p = NULL (not read into user-space yet)
    # MIME & /storage/ active-content defense
    mov rdi, r13
    call mime_for
    mov r13, rax
    lea rcx, [rip + mt_svg]
    cmp rax, rcx
    je 22f
    lea rcx, [rip + mt_html]
    cmp rax, rcx
    je 22f
    lea rcx, [rip + mt_js]
    cmp rax, rcx
    jne 3f
22: mov rdi, rbx
    mov rsi, r12
    cstr rdx, "/storage/"
    call av_starts_with
    test eax, eax
    jz 3f
    lea r13, [rip + mt_bin]
    strlit rsi, rdx, "attachment"
    cstr rdi, "Content-Disposition"
    call av_add_header
3:  mov [rsp + 72], r13               # save resolved Content-Type
    mov rdi, r13
    call av_content_type
    strlit rsi, rdx, "public, max-age=3600"
    cstr rdi, "Cache-Control"
    call av_add_header

    # Step 5: RFC 9110 §13.1.5 If-Range (only apply Range if ETag strong-matches or date exact-matches)
    cstr rdi, "Range"
    call av_header
    test rax, rax
    jz .Ls_full
    mov r14, rax
    mov r15, rdx
    cstr rdi, "If-Range"
    call av_header
    test rax, rax
    jz .Ls_range
    # ETag starts with '"' or 'W/'?
    cmp byte ptr [rax], '"'
    je 41f
    cmp rdx, 2
    jb 42f
    cmp byte ptr [rax], 'W'
    jne 42f
    cmp byte ptr [rax + 1], '/'
    je .Ls_full                       # weak ETag MUST NOT match If-Range (§13.1.5)
    jmp 42f
41: mov rdi, rax
    mov rsi, rdx
    mov rdx, [rsp + 48]
    mov rcx, [rsp + 56]
    call av_streq
    test eax, eax
    jz .Ls_full
    jmp .Ls_range
42: # HTTP-date exact comparison
    mov rdi, rax
    mov rsi, rdx
    call av_parse_http_date
    test rax, rax
    js .Ls_full
    cmp rax, [rsp + 32]
    jne .Ls_full

.Ls_range:
    # RFC 9110 §14.2: bytes=start-end | bytes=start- | bytes=-suffix
    mov rdi, r14
    mov rsi, r15
    cstr rdx, "bytes="
    call av_starts_with
    test eax, eax
    jz .Ls_full
    add r14, 6
    sub r15, 6
    mov rdi, r14
    mov rsi, r15
    strlit rdx, rcx, "-"
    call av_find
    test rax, rax
    js .Ls_full
    mov rbx, rax                      # dash offset
    mov r12, [rsp + 8]                # total file_l
    test r12, r12
    jz .Ls_416
    test rbx, rbx
    jz .Ls_suffix_range
    mov rdi, r14
    mov rsi, rbx
    call av_atoi
    test edx, edx
    jz .Ls_416
    mov [rsp + 16], rax
    lea rcx, [rbx + 1]
    cmp rcx, r15
    jae 31f
    lea rdi, [r14 + rbx + 1]
    mov rsi, r15
    sub rsi, rbx
    dec rsi
    call av_atoi
    test edx, edx
    jz .Ls_416
    mov [rsp + 24], rax
    jmp 32f
31: lea rax, [r12 - 1]
    mov [rsp + 24], rax
    jmp 32f
.Ls_suffix_range:
    lea rdi, [r14 + 1]
    lea rsi, [r15 - 1]
    call av_atoi
    test edx, edx
    jz .Ls_416
    test rax, rax
    jle .Ls_416
    cmp rax, r12
    jbe 311f
    mov rax, r12
311: mov rcx, r12
    sub rcx, rax
    mov [rsp + 16], rcx
    lea rax, [r12 - 1]
    mov [rsp + 24], rax
32: mov rax, [rsp + 16]
    mov rdx, [rsp + 24]
    cmp rax, r12
    jae .Ls_416
    cmp rdx, r12
    jb 33f
    lea rdx, [r12 - 1]
    mov [rsp + 24], rdx
33: cmp rax, rdx
    ja .Ls_416
    mov edi, 206
    call av_status
    call av_sb_reset
    cstr rdi, "bytes "
    call av_sb_cstr
    mov rdi, [rsp + 16]
    call av_sb_int
    mov dil, '-'
    call av_sb_char
    mov rdi, [rsp + 24]
    call av_sb_int
    mov dil, '/'
    call av_sb_char
    mov rdi, r12
    call av_sb_int
    call av_sb_finish
    cstr rdi, "Content-Range"
    mov rsi, rax
    call av_add_header
    mov rdi, [rsp + 64]
    call av_read_file
    test rax, rax
    jz .Ls_404
    mov [rsp], rax
    mov rdi, rax
    add rdi, [rsp + 16]
    mov rsi, [rsp + 24]
    sub rsi, [rsp + 16]
    inc rsi
    call av_out
    jmp .Ls_ret
.Ls_304:
    mov edi, 304
    call av_status
    jmp .Ls_ret
.Ls_412:
    mov edi, 412
    call av_abort
    jmp .Ls_ret
.Ls_416:
    mov edi, 416
    call av_status
    call av_sb_reset
    cstr rdi, "bytes */"
    call av_sb_cstr
    mov rdi, [rsp + 8]
    call av_sb_int
    call av_sb_finish
    cstr rdi, "Content-Range"
    mov rsi, rax
    call av_add_header
    jmp .Ls_ret
.Ls_full:
    # Fast zero-copy SYS_sendfile path for plain HTTP/1.1 non-compressed GET responses
    cmp qword ptr [rsp + 8], 0
    je .Ls_full_buf                   # empty file -> normal buffer path
    cmp qword ptr [rip + av_head_request], 0
    jne .Ls_full_buf
    mov rax, [rip + av_client_fd@GOTPCREL]
    test rax, rax
    jz .Ls_full_buf
    cmp qword ptr [rax], 0
    jl .Ls_full_buf                   # in-process test harness (no live socket)
    mov rax, [rip + av_h1_active@GOTPCREL]
    test rax, rax
    jz .Ls_full_buf
    cmp qword ptr [rax], 0
    je .Ls_full_buf                   # HTTP/2 or HTTP/3 reads av_out_buf directly
    mov rax, [rip + av_active_ssl@GOTPCREL]
    test rax, rax
    jz 51f
    cmp qword ptr [rax], 0
    jne .Ls_full_buf                  # TLS needs encrypted SSL_write
51: call av_req_hdr_flags
    test rax, 2                       # Want-Repr-Digest needs body hash in user space
    jnz .Ls_full_buf
    test rax, 1                       # Accept-Encoding present? check if codec would compress
    jz 52f
    mov rax, [rip + av_compress_negotiate@GOTPCREL]
    test rax, rax
    jz 52f
    mov edi, 200
    mov rsi, [rsp + 72]               # Content-Type
    call rax
    test eax, eax
    jnz .Ls_full_buf                  # compressible + client wants compression -> buffer path
52: # Open file descriptor inside http.s for kernel-to-socket sendfile (0 arena alloc, 0 memcpy!)
    mov rdi, [rsp + 64]
    mov rsi, [rsp + 8]
    call av_sendfile_open
    test rax, rax
    js .Ls_404
    jmp .Ls_ret
.Ls_full_buf:
    mov rdi, [rsp + 64]
    call av_read_file
    test rax, rax
    jz .Ls_404
    mov rdi, rax
    mov rsi, rdx
    call av_out
    jmp .Ls_ret
.Ls_404:
    mov edi, 404
    call av_abort
.Ls_ret:
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

mime_for:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    call av_strlen
    mov r12, rax
    lea r13, [rip + mime_table]
1:  mov rdi, [r13]
    test rdi, rdi
    jz 3f
    call av_strlen
    cmp rax, r12
    ja 2f
    mov rdx, rax
    mov rdi, rbx
    add rdi, r12
    sub rdi, rax
    mov rsi, [r13]
    call av_memeq
    test eax, eax
    jnz 3f
2:  add r13, 16
    jmp 1b
3:  mov rax, [r13 + 8]
    pop r13
    pop r12
    pop rbx
    ret
