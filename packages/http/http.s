# ============================================================================
#  http.s - HTTP/1.1 request parsing, input accessors, response building
# ============================================================================
.include "asmvel.inc"

.weak av_active_ssl
.weak av_tls_read
.weak av_tls_write_all

.equ HDR_CAP,   32768
.equ URI_MAX,   8192
.equ BODY_MAX,  67108864          # hard cap; MAX_BODY_SIZE sets the limit
.equ REQ_CAP,   HDR_CAP + BODY_MAX
.equ MAX_HDRS,  64
.equ MAX_PARAMS, 8
.equ RH_CAP,    8192
.equ MAX_PARTS, 32
.equ GZIP_CAP,  2*1024*1024

.bss
.balign 16
req_buf:     .skip REQ_CAP + 16
req_hdrs:    .skip MAX_HDRS * 32
req_params:  .skip MAX_PARAMS * 32
mp_parts:    .skip MAX_PARTS * PART_SIZE
resp_hdrs:   .skip RH_CAP
head_buf:    .skip RH_CAP + 512
gzip_buf:    .skip GZIP_CAP
z_stream:    .skip 112
date_tm:     .skip 64
date_buf:    .skip 48

.data
.balign 8
req_len:       .quad 0
req_method_p:  .quad 0
req_method_l:  .quad 0
req_path_p:    .quad 0
req_path_l:    .quad 0
req_query_p:   .quad 0
req_query_l:   .quad 0
req_body_p:    .quad 0
req_body_l:    .quad 0
req_hdr_n:     .quad 0
req_param_n:   .quad 0
carry_off:     .quad 0
carry_l:       .quad 0
body_max_cached: .quad 0
gzip_ready:    .quad 0
gzip_mode:     .quad -1           # -1=init, 0=off, 1=api+assets (default), 2=all
date_last_sec: .quad -1
date_len:      .quad 0
mp_state:      .quad 0
mp_n:          .quad 0
.globl av_http10
av_http10:     .quad 0
.globl av_keep_alive
av_keep_alive: .quad 0
.globl av_head_request
av_head_request: .quad 0
.globl av_req_asterisk
av_req_asterisk: .quad 0
resp_status:   .quad 200
resp_ctype:    .quad default_ctype
resp_hdrs_len: .quad 0

.section .rodata
default_ctype: .asciz "text/html; charset=utf-8"
json_ctype:    .asciz "application/json"
crlf4:         .ascii "\r\n\r\n"
http_date_fmt: .asciz "%a, %d %b %Y %H:%M:%S GMT"
cont_100:      .ascii "HTTP/1.1 100 Continue\r\n\r\n"
cont_100_end:

.balign 8
reasons:
    .quad 100, r100, 200, r200, 201, r201, 204, r204, 206, r206
    .quad 301, r301, 302, r302, 303, r303, 304, r304
    .quad 400, r400, 401, r401, 403, r403, 404, r404, 405, r405
    .quad 408, r408, 410, r410, 411, r411, 413, r413, 414, r414
    .quad 416, r416, 417, r417, 419, r419, 422, r422, 429, r429
    .quad 431, r431, 500, r500, 501, r501, 503, r503, 505, r505, 0, rxxx
r100: .asciz "Continue"
r200: .asciz "OK"
r201: .asciz "Created"
r204: .asciz "No Content"
r206: .asciz "Partial Content"
r301: .asciz "Moved Permanently"
r302: .asciz "Found"
r303: .asciz "See Other"
r304: .asciz "Not Modified"
r400: .asciz "Bad Request"
r401: .asciz "Unauthorized"
r403: .asciz "Forbidden"
r404: .asciz "Not Found"
r405: .asciz "Method Not Allowed"
r408: .asciz "Request Timeout"
r410: .asciz "Gone"
r411: .asciz "Length Required"
r413: .asciz "Content Too Large"
r414: .asciz "URI Too Long"
r416: .asciz "Range Not Satisfiable"
r417: .asciz "Expectation Failed"
r419: .asciz "Page Expired"
r422: .asciz "Unprocessable Content"
r429: .asciz "Too Many Requests"
r431: .asciz "Request Header Fields Too Large"
r500: .asciz "Internal Server Error"
r501: .asciz "Not Implemented"
r503: .asciz "Service Unavailable"
r505: .asciz "HTTP Version Not Supported"
rxxx: .asciz "Unknown"

.text
# ============================================================ parsing =====
# Helpers for epoll workers to manage per-connection carry buffer cleanly:
.globl av_carry_clear
av_carry_clear:
    mov qword ptr [rip + carry_off], 0
    mov qword ptr [rip + carry_l], 0
    ret

.globl av_carry_len
av_carry_len:
    mov rax, [rip + carry_l]
    ret

# Copy buffered bytes (rdi, rsi) into req_buf carry area before calling av_request_read
.globl av_carry_load
av_carry_load:
    test rsi, rsi
    jz 1f
    cmp rsi, REQ_CAP
    ja 1f
    mov [rip + carry_l], rsi
    mov qword ptr [rip + carry_off], 0
    mov rcx, rsi
    mov rsi, rdi
    lea rdi, [rip + req_buf]
    rep movsb
    ret
1:  mov qword ptr [rip + carry_l], 0
    mov qword ptr [rip + carry_off], 0
    ret

# Copy remaining carried bytes out into dst rdi (max rsi) -> rax = bytes copied
.globl av_carry_save
av_carry_save:
    mov rax, [rip + carry_l]
    test rax, rax
    jz 9f
    cmp rax, rsi
    cmova rax, rsi
    mov rcx, rax
    lea rsi, [rip + req_buf]
    add rsi, [rip + carry_off]
    rep movsb
    mov qword ptr [rip + carry_l], 0
    mov qword ptr [rip + carry_off], 0
9:  ret

# eax = 1 if byte dil is a valid HTTP token char (RFC 9110 §5.6.2 tchar)
is_tchar:
    cmp dil, 33
    jb 8f
    cmp dil, 126
    ja 8f
    # reject delimiters: ()<>@,;:\"/[]?={}
    cmp dil, '('
    je 8f
    cmp dil, ')'
    je 8f
    cmp dil, '<'
    je 8f
    cmp dil, '>'
    je 8f
    cmp dil, '@'
    je 8f
    cmp dil, ','
    je 8f
    cmp dil, ';'
    je 8f
    cmp dil, ':'
    je 8f
    cmp dil, '\\'
    je 8f
    cmp dil, '"'
    je 8f
    cmp dil, '/'
    je 8f
    cmp dil, '['
    je 8f
    cmp dil, ']'
    je 8f
    cmp dil, '?'
    je 8f
    cmp dil, '='
    je 8f
    cmp dil, '{'
    je 8f
    cmp dil, '}'
    je 8f
    mov eax, 1
    ret
8:  xor eax, eax
    ret

# Bytes after the current request (pipelined) are carried into the next one.
# rax = 0 ok, >0 = HTTP error status to send, -1 = drop connection
# av_request_read(rdi = fd)
.globl av_request_read
av_request_read:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 40                       # [0..23] chunk scratch, [24] host_count, [32] cl_val
    mov rbx, rdi
    mov qword ptr [rip + av_req_asterisk], 0
    # move carried bytes to the front of the buffer
    mov r12, [rip + carry_l]
    mov qword ptr [rip + carry_l], 0
    test r12, r12
    jz 1f
    cmp qword ptr [rip + carry_off], 0
    je 2f
    lea rdi, [rip + req_buf]
    mov rsi, rdi
    add rsi, [rip + carry_off]
    mov rcx, r12
    rep movsb
    jmp 2f
1:  # read until the header block is complete
    cmp r12, HDR_CAP
    jae .Lerr431
    call fill_more
    test rax, rax
    js .Ldrop
2:  lea rdi, [rip + req_buf]
    mov rsi, r12
    cmp rsi, HDR_CAP
    jbe 3f
    mov rsi, HDR_CAP
3:  lea rdx, [rip + crlf4]
    mov ecx, 4
    call av_find
    test rax, rax
    js 1b
    lea r13, [rax + 4]                # header end offset
    mov [rip + req_len], r12

    # ---- request line (RFC 9112 §3)
    lea r14, [rip + req_buf]          # cursor
    lea r15, [r14 + r13]              # end of headers
    mov [rip + req_method_p], r14
    mov rcx, r14
31: cmp rcx, r15
    jae .Lerr400
    movzx edi, byte ptr [rcx]
    cmp dil, ' '
    je 4f
    call is_tchar
    test eax, eax
    jz .Lerr400
    inc rcx
    jmp 31b
4:  mov rax, rcx
    sub rax, r14
    jz .Lerr400
    mov [rip + req_method_l], rax
    lea r14, [rcx + 1]                # target start
    # scan target up to ' ' first to check URI_MAX (414) and invalid control chars
    mov rcx, r14
41: cmp rcx, r15
    jae .Lerr400
    movzx eax, byte ptr [rcx]
    cmp al, ' '
    je 42f
    cmp al, 32
    jbe .Lerr400
    cmp al, 127
    je .Lerr400
    inc rcx
    jmp 41b
42: mov rdx, rcx
    sub rdx, r14
    jz .Lerr400
    cmp rdx, URI_MAX
    ja .Lerr414
    # target is [r14 .. rcx); support origin-form (/...), absolute-form (http(s)://host/...), asterisk-form (*)
    mov qword ptr [rip + req_query_p], 0
    mov qword ptr [rip + req_query_l], 0
    cmp byte ptr [r14], '/'
    je 45f
    cmp byte ptr [r14], '*'
    jne 43f
    cmp rdx, 1
    jne .Lerr400
    mov qword ptr [rip + av_req_asterisk], 1
    mov [rip + req_path_p], r14
    mov qword ptr [rip + req_path_l], 1
    jmp 62f
43: # absolute-form: http://host[:port][/path[?query]] or https://...
    push rcx
    mov rdi, r14
    mov rsi, rdx
    strlit rdx, rcx, "://"
    call av_find
    pop rcx
    test rax, rax
    jle .Lerr400
    lea r14, [r14 + rax + 3]          # authority start
44: cmp r14, rcx
    jae 441f
    cmp byte ptr [r14], '/'
    je 45f
    cmp byte ptr [r14], '?'
    je 441f
    inc r14
    jmp 44b
441: # no path in absolute-form (e.g. GET http://example.com HTTP/1.1) -> "/"
    cstr rax, "/"
    mov [rip + req_path_p], rax
    mov qword ptr [rip + req_path_l], 1
    cmp r14, rcx
    jae 62f
    lea rdx, [r14 + 1]
    mov [rip + req_query_p], rdx
    mov rdx, rcx
    sub rdx, [rip + req_query_p]
    mov [rip + req_query_l], rdx
    jmp 62f
45: # origin-form starting at '/' in [r14 .. rcx)
    mov [rip + req_path_p], r14
    mov r8, r14
5:  cmp r8, rcx
    jae 6f
    cmp byte ptr [r8], '?'
    jne 51f
    mov rdx, r8
    sub rdx, r14
    mov [rip + req_path_l], rdx
    lea rdx, [r8 + 1]
    mov [rip + req_query_p], rdx
    mov rdx, rcx
    sub rdx, [rip + req_query_p]
    mov [rip + req_query_l], rdx
    jmp 62f
51: inc r8
    jmp 5b
6:  mov rdx, rcx
    sub rdx, r14
    mov [rip + req_path_l], rdx
62: lea r14, [rcx + 1]                # version
    # Must be HTTP/X.Y followed by CRLF (or LF)
    mov rcx, r15
    sub rcx, r14
    cmp rcx, 9                        # "HTTP/1.1\n" minimum
    jb .Lerr400
    mov eax, [r14]
    cmp eax, 0x50545448               # "HTTP"
    jne .Lerr400
    cmp byte ptr [r14 + 4], '/'
    jne .Lerr400
    # verify major.minor are digits
    movzx eax, byte ptr [r14 + 5]
    sub eax, '0'
    cmp eax, 9
    ja .Lerr400
    cmp byte ptr [r14 + 6], '.'
    jne .Lerr400
    movzx edx, byte ptr [r14 + 7]
    sub edx, '0'
    cmp edx, 9
    ja .Lerr400
    # check line ending right after HTTP/X.Y
    lea rcx, [r14 + 8]
    cmp byte ptr [rcx], 13
    jne 63f
    inc rcx
63: cmp byte ptr [rcx], 10
    jne .Lerr400
    # check supported version: only HTTP/1.0 and HTTP/1.1
    cmp byte ptr [r14 + 5], '1'
    jne .Lerr505
    cmp byte ptr [r14 + 7], '1'
    je 64f
    cmp byte ptr [r14 + 7], '0'
    jne .Lerr505
    mov qword ptr [rip + av_http10], 1
    jmp 8f
64: mov qword ptr [rip + av_http10], 0
8:  lea r14, [rcx + 1]                # first header line

    # ---- headers (RFC 9112 §5)
    mov qword ptr [rip + req_hdr_n], 0
    mov qword ptr [rsp + 24], 0       # host_count
    mov qword ptr [rsp + 32], -1      # seen_cl (-1 = none)
.Lhdr_line:
    cmp r14, r15
    jae .Lhdrs_done
    mov rcx, r14                      # find end of line
9:  cmp rcx, r15
    jae .Lhdrs_done
    cmp byte ptr [rcx], 10
    je 10f
    inc rcx
    jmp 9b
10: mov r8, rcx                       # r8 = '\n'
    mov r9, rcx
    cmp r9, r14
    je 11f
    cmp byte ptr [r9 - 1], 13
    jne 11f
    dec r9                            # r9 = end of content
11: cmp r9, r14
    je .Lhdrs_done                    # empty line
    # find ':' and verify every byte before ':' is a valid tchar (no whitespace before ':'!)
    mov rcx, r14
12: cmp rcx, r9
    jae .Lerr400
    movzx edi, byte ptr [rcx]
    cmp dil, ':'
    je 13f
    call is_tchar
    test eax, eax
    jz .Lerr400
    inc rcx
    jmp 12b
13: cmp rcx, r14                      # empty header name
    je .Lerr400
    mov rax, [rip + req_hdr_n]
    cmp rax, MAX_HDRS
    jae .Lerr431
    shl rax, 5
    lea r10, [rip + req_hdrs]
    add r10, rax
    mov [r10], r14                    # field-name (already validated, no leading/trailing ws)
    mov rdx, rcx
    sub rdx, r14
    mov [r10 + 8], rdx
    push r8
    push r9
    push r10
    push rcx
    lea rdi, [rcx + 1]
    mov rsi, r9
    sub rsi, rdi
    call av_trim
    mov r10, [rsp + 8]
    mov [r10 + 16], rax
    mov [r10 + 24], rdx
    # Check if Host header (count it for RFC 9112 §3.2)
    mov rdi, [r10]
    mov rsi, [r10 + 8]
    cstr rdx, "Host"
    mov ecx, 4
    call av_streq_ci
    test eax, eax
    jz 131f
    inc qword ptr [rsp + 32 + 24]     # host_count (note +32 for 4 pushes)
131:
    # Check if Content-Length header (validate strict digits + duplicate equality)
    mov r10, [rsp + 8]
    mov rdi, [r10]
    mov rsi, [r10 + 8]
    cstr rdx, "Content-Length"
    mov ecx, 14
    call av_streq_ci
    test eax, eax
    jz 139f
    mov r10, [rsp + 8]
    mov rdi, [r10 + 16]
    mov rsi, [r10 + 24]
    test rsi, rsi
    jz 138f
    # strict ASCII digits only
    xor r11d, r11d
132: cmp r11, rsi
    jae 133f
    movzx eax, byte ptr [rdi + r11]
    sub eax, '0'
    cmp eax, 9
    ja 138f
    inc r11
    jmp 132b
133: call av_atoi
    test edx, edx
    jz 138f
    test rax, rax
    js 138f
    mov rcx, [rsp + 32 + 32]          # seen_cl
    cmp rcx, -1
    je 134f
    cmp rcx, rax
    jne 138f                          # conflicting duplicate Content-Length -> 400!
134: mov [rsp + 32 + 32], rax
    jmp 139f
138: pop rcx
    pop r10
    pop r9
    pop r8
    jmp .Lerr400
139:
    pop rcx
    pop r10
    pop r9
    pop r8
    inc qword ptr [rip + req_hdr_n]
    lea r14, [r8 + 1]
    jmp .Lhdr_line

.Lhdrs_done:
    # RFC 9112 §3.2: HTTP/1.1 MUST have exactly one Host header
    cmp qword ptr [rip + av_http10], 0
    jne 1391f
    cmp qword ptr [rsp + 24], 1
    jne .Lerr400
1391:
    # ---- body & smuggling defense (RFC 9112 §6.3)
    mov qword ptr [rip + req_body_l], 0
    lea rax, [rip + req_buf]
    add rax, r13
    mov [rip + req_body_p], rax
    call body_limit
    mov rbp, rax
    # RFC 9110 §10.1.1: Expect header
    cstr rdi, "Expect"
    call av_header
    test rax, rax
    jz 1393f
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "100-continue"
    mov ecx, 12
    call av_streq_ci
    test eax, eax
    jz .Lerr417
    # check Content-Length against body_limit BEFORE sending 100 Continue
    mov rax, [rsp + 32]
    cmp rax, -1
    je 1392f
    cmp rax, rbp
    ja .Lerr413
1392:
    mov rax, [rip + av_active_ssl@GOTPCREL]
    test rax, rax
    jz 13921f
    mov rdi, [rax]
    test rdi, rdi
    jz 13921f
    lea rsi, [rip + cont_100]
    mov edx, cont_100_end - cont_100
    call av_tls_write_all
    jmp 1393f
13921:
    mov rdi, rbx
    lea rsi, [rip + cont_100]
    mov edx, cont_100_end - cont_100
    call av_write_all
1393:
    cstr rdi, "Transfer-Encoding"
    call av_header
    test rax, rax
    jz 1395f
    # RFC 9112 §6.3: reject Transfer-Encoding + Content-Length together (request smuggling!)
    cmp qword ptr [rsp + 32], -1
    jne .Lerr400
    jmp .Lchunked
1395:
    mov rax, [rsp + 32]
    cmp rax, -1
    je .Lcomplete
    cmp rax, rbp
    ja .Lerr413
    mov [rip + req_body_l], rax
    lea r14, [r13 + rax]              # total bytes needed
14: cmp r12, r14
    jae 15f
    call fill_more
    test rax, rax
    js .Ldrop
    jmp 14b
15: mov r13, r14                      # request end
    jmp .Lcomplete

.Lchunked:
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "chunked"
    mov ecx, 7
    call av_streq_ci
    test eax, eax
    jz .Lerr501
    mov r14, r13                      # src offset
    mov r15, r13                      # dst offset
.Lchunk_size:
    call need_line                    # rax = offset of CRLF after r14
    test rax, rax
    js .Lchunk_fail
    mov [rsp], rax
    xor ecx, ecx                      # size
    lea rdx, [rip + req_buf]
    xor r8d, r8d                      # digits
16: cmp r14, [rsp]
    jae 17f
    movzx eax, byte ptr [rdx + r14]
    cmp al, ';'
    je 17f
    mov edi, eax
    push rcx
    push rdx
    push r8
    sub rsp, 8
    call hexval_h
    add rsp, 8
    pop r8
    pop rdx
    pop rcx
    test rax, rax
    js .Lerr400
    cmp rcx, 0x10000000
    jae .Lerr413
    shl rcx, 4
    or rcx, rax
    inc r8
    inc r14
    jmp 16b
17: test r8, r8
    jz .Lerr400
    mov r14, [rsp]
    add r14, 2                        # chunk data
    test rcx, rcx
    jz .Lchunk_trailers
    mov rax, r15
    sub rax, r13
    add rax, rcx
    cmp rax, rbp
    ja .Lerr413
    mov [rsp + 8], rcx
    lea rax, [r14 + rcx + 2]
    mov [rsp + 16], rax
18: cmp r12, [rsp + 16]
    jae 19f
    call fill_more
    test rax, rax
    js .Ldrop
    jmp 18b
19: lea rdx, [rip + req_buf]
    lea rdi, [rdx + r15]
    lea rsi, [rdx + r14]
    mov rcx, [rsp + 8]
    rep movsb
    add r15, [rsp + 8]
    mov r14, [rsp + 16]
    jmp .Lchunk_size
.Lchunk_trailers:
    call need_line
    test rax, rax
    js .Lchunk_fail
    cmp rax, r14
    lea r14, [rax + 2]
    jne .Lchunk_trailers              # skip trailer fields until the empty line
    mov rax, r15
    sub rax, r13
    mov [rip + req_body_l], rax
    mov r13, r14                      # request end
    jmp .Lcomplete
.Lchunk_fail:
    cmp rax, -2
    je .Lerr413
    jmp .Ldrop

.Lcomplete:
    # carry pipelined bytes into the next request
    mov rax, r12
    sub rax, r13
    jbe 20f
    mov [rip + carry_off], r13
    mov [rip + carry_l], rax
20: # HEAD is served like GET without a body
    mov rdi, [rip + req_method_p]
    mov rsi, [rip + req_method_l]
    cstr rdx, "HEAD"
    call av_streq_cstr
    mov [rip + av_head_request], rax
    xor eax, eax
    jmp .Lret
.Lerr400: mov eax, 400
    jmp .Lret
.Lerr413: mov eax, 413
    jmp .Lret
.Lerr414: mov eax, 414
    jmp .Lret
.Lerr417: mov eax, 417
    jmp .Lret
.Lerr431: mov eax, 431
    jmp .Lret
.Lerr501: mov eax, 501
    jmp .Lret
.Lerr505: mov eax, 505
    jmp .Lret
.Ldrop:
    mov rax, -1
.Lret:
    add rsp, 40
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# read more bytes (av_request_read frame: rbx fd, r12 count) -> rax < 0 on EOF
fill_more:
    mov rdx, REQ_CAP
    sub rdx, r12
    jz 8f
    # Use native TLS SSL_read if serving over HTTPS
    mov rax, [rip + av_active_ssl@GOTPCREL]
    test rax, rax
    jz 1f
    mov rdi, [rax]
    test rdi, rdi
    jz 1f
    lea rsi, [rip + req_buf]
    add rsi, r12
    cmp rdx, 16384
    jbe 0f
    mov edx, 16384
0:  sub rsp, 8
    call av_tls_read
    add rsp, 8
    test eax, eax
    jle 8f
    movsxd rax, eax
    add r12, rax
    ret
1:  mov eax, SYS_read
    mov rdi, rbx
    lea rsi, [rip + req_buf]
    add rsi, r12
    syscall
    cmp rax, -4
    je 1b
    test rax, rax
    jle 8f
    add r12, rax
    ret
8:  mov rax, -1
    ret

# rax = offset of the next CRLF at/after r14 (reads more as needed),
# -1 on EOF, -2 when the line does not fit
need_line:
    sub rsp, 8
1:  lea rdi, [rip + req_buf]
    add rdi, r14
    mov rsi, r12
    sub rsi, r14
    jbe 2f
    strlit rdx, rcx, "\r\n"
    call av_find
    test rax, rax
    js 2f
    add rax, r14
    jmp 9f
2:  cmp r12, REQ_CAP
    jae 3f
    call fill_more
    test rax, rax
    jns 1b
    jmp 9f
3:  mov rax, -2
9:  add rsp, 8
    ret

# rax = maximum body size (MAX_BODY_SIZE, default 8 MiB, capped by the buffer)
body_limit:
    mov rax, [rip + body_max_cached]
    test rax, rax
    jnz 9f
    sub rsp, 8
    cstr rdi, "MAX_BODY_SIZE"
    mov esi, 8388608
    call av_env_int
    add rsp, 8
    cmp rax, BODY_MAX
    jbe 1f
    mov rax, BODY_MAX
1:  test rax, rax
    jg 2f
    mov eax, 8388608
2:  mov [rip + body_max_cached], rax
9:  ret

# reset per-request parser and response state (keep-alive)
.globl av_http_reset
av_http_reset:
    mov qword ptr [rip + req_hdr_n], 0
    mov qword ptr [rip + req_param_n], 0
    mov qword ptr [rip + req_body_l], 0
    mov qword ptr [rip + req_query_p], 0
    mov qword ptr [rip + req_query_l], 0
    mov qword ptr [rip + av_head_request], 0
    mov qword ptr [rip + resp_status], 200
    lea rax, [rip + default_ctype]
    mov [rip + resp_ctype], rax
    mov qword ptr [rip + resp_hdrs_len], 0
    mov qword ptr [rip + mp_state], 0
    mov qword ptr [rip + mp_n], 0
    ret

# rax = 1 if the client allows keeping the connection open
.globl av_request_keep_alive
av_request_keep_alive:
    sub rsp, 8
    cstr rdi, "Connection"
    call av_header
    test rax, rax
    jz 5f
    mov rdi, rax
    mov rsi, rdx
    push rax
    push rdx
    strlit rdx, rcx, "close"
    call find_ci
    pop rdx
    pop rdi
    test rax, rax
    jns 8f
    mov rsi, rdx
    strlit rdx, rcx, "keep-alive"
    call find_ci
    test rax, rax
    jns 7f
5:  cmp qword ptr [rip + av_http10], 0
    jne 8f
7:  mov eax, 1
    add rsp, 8
    ret
8:  xor eax, eax
    add rsp, 8
    ret

# case-insensitive find of (rdx,rcx) in (rdi,rsi) -> index or -1
find_ci:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    xor r15d, r15d
1:  mov rax, r12
    sub rax, r15
    cmp rax, r14
    jb 8f
    lea rdi, [rbx + r15]
    mov rsi, r14
    mov rdx, r13
    mov rcx, r14
    call av_streq_ci
    test eax, eax
    jnz 2f
    inc r15
    jmp 1b
2:  mov rax, r15
    jmp 9f
8:  mov rax, -1
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ========================================================== accessors =====
.globl av_method
av_method:
    mov rax, [rip + req_method_p]
    mov rdx, [rip + req_method_l]
    ret

# override the effective method (form method spoofing)
.globl av_set_method
av_set_method:
    mov [rip + req_method_p], rdi
    mov [rip + req_method_l], rsi
    ret

.globl av_path
av_path:
    mov rax, [rip + req_path_p]
    mov rdx, [rip + req_path_l]
    ret

.globl av_query_string
av_query_string:
    mov rax, [rip + req_query_p]
    mov rdx, [rip + req_query_l]
    ret

.globl av_body
av_body:
    mov rax, [rip + req_body_p]
    mov rdx, [rip + req_body_l]
    ret

# (rax,rdx) = header value for C string name rdi (case-insensitive) or (0,0)
.globl av_header
av_header:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    call av_strlen
    mov r12, rax
    xor r13d, r13d
    lea r14, [rip + req_hdrs]
1:  cmp r13, [rip + req_hdr_n]
    jae 8f
    mov rdi, [r14]
    mov rsi, [r14 + 8]
    mov rdx, rbx
    mov rcx, r12
    call av_streq_ci
    test eax, eax
    jnz 2f
    inc r13
    add r14, 32
    jmp 1b
2:  mov rax, [r14 + 16]
    mov rdx, [r14 + 24]
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Find key in "k=v<sep>k=v": rdi=hay, rsi=len, rdx=key, rcx=keylen, r8=sep
# -> raw value (rax,rdx), or (0,0) when absent
.globl av_kv_find
av_kv_find:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 8
    mov rbx, rdi                      # cursor
    lea r12, [rdi + rsi]              # end
    mov r13, rdx
    mov r14, rcx
    mov rbp, r8
    test rbx, rbx
    jz 8f
1:  cmp rbx, r12
    jae 8f
2:  cmp rbx, r12                      # skip leading spaces
    jae 8f
    cmp byte ptr [rbx], ' '
    jne 3f
    inc rbx
    jmp 2b
3:  mov r15, rbx                      # segment end
4:  cmp r15, r12
    jae 5f
    cmp [r15], bpl
    je 5f
    inc r15
    jmp 4b
5:  mov rcx, rbx                      # find '='
6:  cmp rcx, r15
    jae 7f
    cmp byte ptr [rcx], '='
    je 7f
    inc rcx
    jmp 6b
7:  mov [rsp], rcx
    mov rdi, rbx
    mov rsi, rcx
    sub rsi, rbx
    mov rdx, r13
    mov rcx, r14
    call av_streq
    test eax, eax
    jz 71f
    mov rax, [rsp]
    cmp rax, r15
    je 72f
    inc rax                           # skip '='
72: mov rdx, r15
    sub rdx, rax
    jmp 9f
71: lea rbx, [r15 + 1]
    jmp 1b
8:  xor eax, eax
    xor edx, edx
9:  add rsp, 8
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# helper: kv lookup with C-string key and url-decoding
# rdi=hay, rsi=len, rdx=key cstr, ecx=sep
kv_lookup_decode:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14d, ecx
    mov rdi, rdx
    call av_strlen
    mov rcx, rax
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov r8d, r14d
    call av_kv_find
    test rax, rax
    jz 9f
    mov rdi, rax
    mov rsi, rdx
    call av_urldecode
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# query string value (decoded) for C string key rdi
.globl av_query
av_query:
    mov rdx, rdi
    mov rdi, [rip + req_query_p]
    mov rsi, [rip + req_query_l]
    mov ecx, '&'
    jmp kv_lookup_decode

# cookie value (raw) for C string name rdi
.globl av_cookie
av_cookie:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    cstr rdi, "Cookie"
    call av_header
    test rax, rax
    jz 9f
    mov r12, rax
    mov r13, rdx
    mov rdi, rbx
    call av_strlen
    mov rcx, rax
    mov rdi, r12
    mov rsi, r13
    mov rdx, rbx
    mov r8d, ';'
    call av_kv_find
9:  pop r13
    pop r12
    pop rbx
    ret

# request input (form body, JSON body, then query) for C string key rdi
.globl av_input
av_input:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    cmp qword ptr [rip + req_body_l], 0
    je 5f
    cstr rdi, "Content-Type"
    call av_header
    test rax, rax
    jz 5f
    mov r12, rax
    mov r13, rdx
    mov rdi, r12
    mov rsi, r13
    cstr rdx, "application/x-www-form-urlencoded"
    call av_starts_with
    test eax, eax
    jz 2f
    mov rdi, [rip + req_body_p]
    mov rsi, [rip + req_body_l]
    mov rdx, rbx
    mov ecx, '&'
    call kv_lookup_decode
    test rax, rax
    jnz 9f
    jmp 5f
2:  mov rdi, r12
    mov rsi, r13
    cstr rdx, "multipart/form-data"
    call av_starts_with
    test eax, eax
    jz 3f
    mov rdi, rbx
    xor esi, esi                      # fields only
    call mp_find
    test rax, rax
    jz 5f
    mov rdi, [rax + PART_DATA]
    mov rsi, [rax + PART_DATA + 8]
    call av_dup
    jmp 9f
3:  mov rdi, r12
    mov rsi, r13
    cstr rdx, "application/json"
    call av_starts_with
    test eax, eax
    jz 5f
    mov rdi, rbx
    call av_strlen
    mov rcx, rax
    mov rdi, [rip + req_body_p]
    mov rsi, [rip + req_body_l]
    mov rdx, rbx
    call av_json_get
    test rax, rax
    jnz 9f
5:  mov rdi, rbx
    call av_query
9:  pop r13
    pop r12
    pop rbx
    ret


# ======================================================= multipart =====
# Part layout (asmvel.inc): name, filename, content type, data as (p,len)

# value of parameter C string rdx (e.g. "name") in a Content-Disposition
# header (rdi,rsi) -> (rax,rdx) without quotes, or (0,0)
disp_param:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    lea r12, [rdi + rsi]
    mov r13, rdx
    mov rdi, rdx
    call av_strlen
    mov r14, rax
1:  mov rax, r12
    sub rax, rbx
    lea rcx, [r14 + 2]
    cmp rax, rcx
    jb 8f
    cmp rbx, r12
    jae 8f
    # must follow ' ' or ';' and be followed by '="'
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r13
    call av_streq_cstr
    test eax, eax
    jz 2f
    cmp byte ptr [rbx + r14], '='
    jne 2f
    cmp byte ptr [rbx + r14 + 1], '"'
    jne 2f
    movzx eax, byte ptr [rbx - 1]
    cmp al, ' '
    je 3f
    cmp al, ';'
    je 3f
2:  inc rbx
    jmp 1b
3:  lea r15, [rbx + r14 + 2]          # value start
    mov rcx, r15
4:  cmp rcx, r12
    jae 8f
    cmp byte ptr [rcx], '"'
    je 5f
    inc rcx
    jmp 4b
5:  mov rax, r15
    mov rdx, rcx
    sub rdx, r15
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# parse the multipart body once per request
multipart_parse:
    cmp qword ptr [rip + mp_state], 0
    je 0f
    ret
0:  push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 40
    mov qword ptr [rip + mp_state], 1
    mov qword ptr [rip + mp_n], 0
    cstr rdi, "Content-Type"
    call av_header
    test rax, rax
    jz 9f
    mov rbx, rax
    mov r12, rdx
    mov rdi, rax
    mov rsi, rdx
    strlit rdx, rcx, "boundary="
    call find_ci
    test rax, rax
    js 9f
    lea r13, [rbx + rax + 9]          # boundary start
    lea r12, [rbx + r12]              # header end
    mov rcx, r13
    cmp rcx, r12
    jae 9f
    cmp byte ptr [rcx], '"'
    jne 1f
    inc r13
    inc rcx
1:  cmp rcx, r12
    jae 2f
    movzx eax, byte ptr [rcx]
    cmp al, '"'
    je 2f
    cmp al, ';'
    je 2f
    cmp al, ' '
    je 2f
    inc rcx
    jmp 1b
2:  mov r14, rcx
    sub r14, r13                      # boundary length
    jz 9f
    cmp r14, 200
    ja 9f
    # delimiter = "\r\n--" + boundary
    lea rdi, [r14 + 5]
    call av_alloc
    mov rbx, rax
    mov dword ptr [rax], 0x2d2d0a0d
    lea rdi, [rax + 4]
    mov rsi, r13
    mov rcx, r14
    rep movsb
    add r14, 4                        # delimiter length (with CRLF)
    mov [rsp], rbx
    mov [rsp + 8], r14
    # body must start with "--boundary"
    mov r12, [rip + req_body_p]
    mov r13, [rip + req_body_l]
    lea r15, [r12 + r13]              # body end
    lea rcx, [r14 - 2]
    cmp r13, rcx
    jb 9f
    mov rdi, r12
    lea rsi, [rbx + 2]
    mov rdx, rcx
    call av_memeq
    test eax, eax
    jz 9f
    lea r13, [r12 + r14 - 2]          # cursor after the first boundary
.Lmp_part:
    lea rax, [r13 + 2]
    cmp rax, r15
    ja 9f
    cmp word ptr [r13], 0x2d2d        # "--" closes the body
    je 9f
    cmp word ptr [r13], 0x0a0d
    jne 9f
    add r13, 2
    # headers up to CRLFCRLF
    mov rdi, r13
    mov rsi, r15
    sub rsi, r13
    lea rdx, [rip + crlf4]
    mov ecx, 4
    call av_find
    test rax, rax
    js 9f
    lea rbp, [r13 + rax]              # header block end
    lea r14, [rbp + 4]                # data start
    mov rdi, r14
    mov rsi, r15
    sub rsi, r14
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call av_find
    test rax, rax
    js 9f
    mov rax, [rip + mp_n]
    cmp rax, MAX_PARTS
    jae 9f
    imul rax, rax, PART_SIZE
    lea rbx, [rip + mp_parts]
    add rbx, rax
    xor eax, eax
    mov [rbx + PART_NAME], rax
    mov [rbx + PART_NAME + 8], rax
    mov [rbx + PART_FILENAME], rax
    mov [rbx + PART_FILENAME + 8], rax
    mov [rbx + PART_CTYPE], rax
    mov [rbx + PART_CTYPE + 8], rax
    mov [rbx + PART_DATA], r14
    mov rdi, r14
    mov rsi, r15
    sub rsi, r14
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call av_find
    mov [rbx + PART_DATA + 8], rax
    lea rax, [r14 + rax]
    mov [rsp + 16], rax               # data end
    # header lines in [r13, rbp)
.Lmp_hline:
    cmp r13, rbp
    jae .Lmp_hdone
    mov rcx, r13
3:  cmp rcx, rbp
    jae 4f
    cmp word ptr [rcx], 0x0a0d
    je 4f
    inc rcx
    jmp 3b
4:  mov [rsp + 24], rcx               # line end
    mov rdi, r13
    mov rsi, rcx
    sub rsi, r13
    cstr rdx, "Content-Disposition:"
    call starts_ci
    test eax, eax
    jz 5f
    mov rdi, r13
    mov rsi, [rsp + 24]
    sub rsi, r13
    cstr rdx, "name"
    call disp_param
    mov [rbx + PART_NAME], rax
    mov [rbx + PART_NAME + 8], rdx
    mov rdi, r13
    mov rsi, [rsp + 24]
    sub rsi, r13
    cstr rdx, "filename"
    call disp_param
    mov [rbx + PART_FILENAME], rax
    mov [rbx + PART_FILENAME + 8], rdx
    jmp 6f
5:  mov rdi, r13
    mov rsi, [rsp + 24]
    sub rsi, r13
    cstr rdx, "Content-Type:"
    call starts_ci
    test eax, eax
    jz 6f
    lea rdi, [r13 + 13]
    mov rsi, [rsp + 24]
    sub rsi, rdi
    call av_trim
    mov [rbx + PART_CTYPE], rax
    mov [rbx + PART_CTYPE + 8], rdx
6:  mov r13, [rsp + 24]
    add r13, 2
    jmp .Lmp_hline
.Lmp_hdone:
    cmp qword ptr [rbx + PART_NAME], 0
    je 7f
    inc qword ptr [rip + mp_n]
7:  mov r13, [rsp + 16]
    add r13, [rsp + 8]                # skip the delimiter
    jmp .Lmp_part
9:  add rsp, 40
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = 1 if (rdi,rsi) starts with C string rdx, ignoring ASCII case
starts_ci:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, rdx
    call av_strlen
    cmp rax, r12
    ja 8f
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r13
    mov rcx, rax
    call av_streq_ci
    jmp 9f
8:  xor eax, eax
9:  pop r13
    pop r12
    pop rbx
    ret

# rax = part for C string name rdi; rsi = 0 fields only, 1 files only
mp_find:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r15, rsi
    call multipart_parse
    mov rdi, r12
    call av_strlen
    mov r13, rax
    lea rbx, [rip + mp_parts]
    xor r14d, r14d
1:  cmp r14, [rip + mp_n]
    jae 8f
    xor eax, eax
    cmp qword ptr [rbx + PART_FILENAME], 0
    setne al
    cmp rax, r15
    jne 2f
    mov rdi, [rbx + PART_NAME]
    mov rsi, [rbx + PART_NAME + 8]
    mov rdx, r12
    mov rcx, r13
    call av_streq
    test eax, eax
    jnz 3f
2:  add rbx, PART_SIZE
    inc r14
    jmp 1b
3:  mov rax, rbx
    jmp 9f
8:  xor eax, eax
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = uploaded file part for C string field rdi, or 0 when no file was sent
.globl av_file
av_file:
    push rbx
    mov rbx, rdi
    cstr rdi, "Content-Type"
    call av_header
    test rax, rax
    jz 8f
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "multipart/form-data"
    call av_starts_with
    test eax, eax
    jz 8f
    mov rdi, rbx
    mov esi, 1
    call mp_find
    test rax, rax
    jz 9f
    cmp qword ptr [rax + PART_FILENAME + 8], 0
    je 8f
    jmp 9f
8:  xor eax, eax
9:  pop rbx
    ret

# ------------------------------------------------------------ route params --
.globl av_params_clear
av_params_clear:
    mov qword ptr [rip + req_param_n], 0
    ret

# av_param_set(rdi=name p, rsi=name l, rdx=val p, rcx=val l)
.globl av_param_set
av_param_set:
    mov rax, [rip + req_param_n]
    cmp rax, MAX_PARAMS
    jae 1f
    mov r8, rax
    shl r8, 5
    lea r9, [rip + req_params]
    add r9, r8
    mov [r9], rdi
    mov [r9 + 8], rsi
    mov [r9 + 16], rdx
    mov [r9 + 24], rcx
    inc rax
    mov [rip + req_param_n], rax
1:  ret

# (rax,rdx) = route parameter for C string name rdi, or (0,0)
.globl av_param
av_param:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    call av_strlen
    mov r12, rax
    xor r13d, r13d
    lea r14, [rip + req_params]
1:  cmp r13, [rip + req_param_n]
    jae 8f
    mov rdi, [r14]
    mov rsi, [r14 + 8]
    mov rdx, rbx
    mov rcx, r12
    call av_streq
    test eax, eax
    jnz 2f
    inc r13
    add r14, 32
    jmp 1b
2:  mov rdi, [r14 + 16]
    mov rsi, [r14 + 24]
    call av_urldecode
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ========================================================= JSON input =====
# Minimal flat JSON object lookup.
# av_json_get(rdi=p, rsi=len, rdx=key, rcx=keylen) -> (rax,rdx) or (0,0)
# Strings are unescaped into the arena, other scalars returned raw,
# null returns (0,0).
.globl av_json_get
av_json_get:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 24
    mov rbx, rdi                      # cursor
    lea r12, [rdi + rsi]              # end
    mov r13, rdx
    mov r14, rcx
    call jskip_ws
    cmp rbx, r12
    jae .Ljg_none
    cmp byte ptr [rbx], '{'
    jne .Ljg_none
    inc rbx
.Ljg_member:
    call jskip_ws
    cmp rbx, r12
    jae .Ljg_none
    cmp byte ptr [rbx], '"'
    jne .Ljg_none
    call jscan_string                 # rax=start(after quote), rdx=raw len
    test rax, rax
    jz .Ljg_none
    mov [rsp], rax
    mov [rsp + 8], rdx
    call jskip_ws
    cmp rbx, r12
    jae .Ljg_none
    cmp byte ptr [rbx], ':'
    jne .Ljg_none
    inc rbx
    call jskip_ws
    cmp rbx, r12
    jae .Ljg_none
    # value
    movzx eax, byte ptr [rbx]
    cmp al, '"'
    je .Ljg_strval
    cmp al, '{'
    je .Ljg_nested
    cmp al, '['
    je .Ljg_nested
    mov r15, rbx                      # literal start
1:  cmp rbx, r12
    jae 2f
    movzx eax, byte ptr [rbx]
    cmp al, ','
    je 2f
    cmp al, '}'
    je 2f
    cmp al, ' '
    je 2f
    cmp al, 10
    je 2f
    cmp al, 13
    je 2f
    cmp al, 9
    je 2f
    inc rbx
    jmp 1b
2:  mov rbp, rbx
    sub rbp, r15                      # literal len
    call jkey_matches
    test eax, eax
    jz .Ljg_next
    mov rdi, r15
    mov rsi, rbp
    cstr rdx, "null"
    call av_streq_cstr
    test eax, eax
    jnz .Ljg_none
    mov rax, r15
    mov rdx, rbp
    jmp .Ljg_ret
.Ljg_strval:
    call jscan_string
    test rax, rax
    jz .Ljg_none
    mov r15, rax
    mov rbp, rdx
    call jkey_matches
    test eax, eax
    jz .Ljg_next
    mov rdi, r15
    mov rsi, rbp
    call json_unescape
    jmp .Ljg_ret
.Ljg_nested:
    mov r15, rbx
    xor ebp, ebp                      # depth
3:  cmp rbx, r12
    jae .Ljg_none
    movzx eax, byte ptr [rbx]
    cmp al, '"'
    jne 4f
    call jscan_string
    test rax, rax
    jz .Ljg_none
    jmp 3b
4:  cmp al, '{'
    je 5f
    cmp al, '['
    je 5f
    cmp al, '}'
    je 6f
    cmp al, ']'
    je 6f
    inc rbx
    jmp 3b
5:  inc rbp
    inc rbx
    jmp 3b
6:  inc rbx
    dec rbp
    jnz 3b
    mov rbp, rbx
    sub rbp, r15
    call jkey_matches
    test eax, eax
    jz .Ljg_next
    mov rax, r15
    mov rdx, rbp
    jmp .Ljg_ret
.Ljg_next:
    call jskip_ws
    cmp rbx, r12
    jae .Ljg_none
    cmp byte ptr [rbx], ','
    jne .Ljg_none
    inc rbx
    jmp .Ljg_member
.Ljg_none:
    xor eax, eax
    xor edx, edx
.Ljg_ret:
    add rsp, 24
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# (uses av_json_get's frame: rbx cursor, r12 end)
jskip_ws:
    cmp rbx, r12
    jae 2f
    movzx eax, byte ptr [rbx]
    cmp al, ' '
    je 1f
    cmp al, 9
    je 1f
    cmp al, 10
    je 1f
    cmp al, 13
    je 1f
    ret
1:  inc rbx
    jmp jskip_ws
2:  ret

# rbx at '"' -> rax = first char, rdx = raw length; rbx after closing quote
jscan_string:
    inc rbx
    mov rax, rbx
1:  cmp rbx, r12
    jae 8f
    movzx ecx, byte ptr [rbx]
    cmp cl, '"'
    je 3f
    cmp cl, 92
    jne 2f
    inc rbx
2:  inc rbx
    jmp 1b
3:  mov rdx, rbx
    sub rdx, rax
    inc rbx
    ret
8:  xor eax, eax
    xor edx, edx
    ret

# compare saved key ([rsp+8]/[rsp+16] of caller frame) to wanted key r13/r14
jkey_matches:
    mov rdi, [rsp + 8]
    mov rsi, [rsp + 16]
    mov rdx, r13
    mov rcx, r14
    jmp av_streq

# unescape JSON string body (rdi,rsi) -> arena (rax,rdx)
json_unescape:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    lea r12, [rdi + rsi]
    lea rdi, [rsi + 1]
    call av_alloc
    mov r13, rax
    mov r14, rax
1:  cmp rbx, r12
    jae 9f
    movzx eax, byte ptr [rbx]
    inc rbx
    cmp al, 92
    jne 7f
    cmp rbx, r12
    jae 9f
    movzx eax, byte ptr [rbx]
    inc rbx
    cmp al, 'n'
    jne 2f
    mov al, 10
    jmp 7f
2:  cmp al, 't'
    jne 3f
    mov al, 9
    jmp 7f
3:  cmp al, 'r'
    jne 4f
    mov al, 13
    jmp 7f
4:  cmp al, 'b'
    jne 41f
    mov al, 8
    jmp 7f
41: cmp al, 'f'
    jne 5f
    mov al, 12
    jmp 7f
5:  cmp al, 'u'
    jne 7f
    # \uXXXX -> UTF-8 (BMP only; surrogates become '?')
    lea rcx, [rbx + 4]
    cmp rcx, r12
    ja 9f
    xor r15d, r15d
    mov ecx, 4
6:  movzx edi, byte ptr [rbx]
    push rcx
    call hexval_h
    pop rcx
    test rax, rax
    js 9f
    shl r15d, 4
    or r15d, eax
    inc rbx
    dec ecx
    jnz 6b
    mov eax, r15d
    and eax, 0xF800
    cmp eax, 0xD800
    jne 61f
    mov byte ptr [r14], '?'
    inc r14
    jmp 1b
61: cmp r15d, 0x80
    jae 62f
    mov [r14], r15b
    inc r14
    jmp 1b
62: cmp r15d, 0x800
    jae 63f
    mov eax, r15d
    shr eax, 6
    or al, 0xC0
    mov [r14], al
    mov eax, r15d
    and al, 0x3F
    or al, 0x80
    mov [r14 + 1], al
    add r14, 2
    jmp 1b
63: mov eax, r15d
    shr eax, 12
    or al, 0xE0
    mov [r14], al
    mov eax, r15d
    shr eax, 6
    and al, 0x3F
    or al, 0x80
    mov [r14 + 1], al
    mov eax, r15d
    and al, 0x3F
    or al, 0x80
    mov [r14 + 2], al
    add r14, 3
    jmp 1b
7:  mov [r14], al
    inc r14
    jmp 1b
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

hexval_h:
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

# ========================================================== responses =====
.globl av_status
av_status:
    mov [rip + resp_status], rdi
    ret

.globl av_get_status
av_get_status:
    mov rax, [rip + resp_status]
    ret

.globl av_content_type
av_content_type:
    mov [rip + resp_ctype], rdi
    ret

.globl av_json_header
av_json_header:
    lea rax, [rip + json_ctype]
    mov [rip + resp_ctype], rax
    ret

# av_add_header(rdi = name C string, rsi = value p, rdx = value len)
# CR and LF are dropped from the value (header injection guard).
.globl av_add_header
av_add_header:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rsi
    mov r13, rdx
    mov rbx, rdi
    call av_strlen
    lea rcx, [rax + r13 + 4]
    add rcx, [rip + resp_hdrs_len]
    cmp rcx, RH_CAP
    ja 9f
    lea r14, [rip + resp_hdrs]
    add r14, [rip + resp_hdrs_len]
    mov rdi, r14
    mov rsi, rbx
    mov rcx, rax
    rep movsb
    mov byte ptr [rdi], ':'
    mov byte ptr [rdi + 1], ' '
    add rdi, 2
1:  test r13, r13
    jz 3f
    mov al, [r12]
    cmp al, 13
    je 2f
    cmp al, 10
    je 2f
    mov [rdi], al
    inc rdi
2:  inc r12
    dec r13
    jmp 1b
3:  mov byte ptr [rdi], 13
    mov byte ptr [rdi + 1], 10
    add rdi, 2
    lea rax, [rip + resp_hdrs]
    sub rdi, rax
    mov [rip + resp_hdrs_len], rdi
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# redirect to C string rdi (302)
.globl av_redirect
av_redirect:
    push rdi
    call av_strlen
    pop rsi
    mov rdi, rsi
    mov rsi, rax
    jmp av_redirect_n

# redirect to (rdi,rsi)
.globl av_redirect_n
av_redirect_n:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov edi, 302
    call av_status
    call av_out_reset
    mov rsi, rbx
    mov rdx, r12
    cstr rdi, "Location"
    call av_add_header
    pop r13
    pop r12
    pop rbx
    ret

# rax = reason phrase for status rdi
.globl av_reason
av_reason:
    lea rax, [rip + reasons]
1:  mov rcx, [rax]
    test rcx, rcx
    jz 2f
    cmp rcx, rdi
    je 2f
    add rax, 16
    jmp 1b
2:  mov rax, [rax + 8]
    ret

# rax = 1 if the client wants JSON (path under /api or Accept: */json)
.globl av_wants_json
av_wants_json:
    push rbx
    mov rdi, [rip + req_path_p]
    mov rsi, [rip + req_path_l]
    cstr rdx, "/api"
    call av_starts_with
    test eax, eax
    jnz 9f
    cstr rdi, "Accept"
    call av_header
    test rax, rax
    jz 9f
    mov rdi, rax
    mov rsi, rdx
    strlit rdx, rcx, "json"
    call av_find
    not rax
    shr rax, 63
9:  pop rbx
    ret

# Abort with an error page / JSON error: av_abort(rdi = status)
.globl av_abort
av_abort:
    xor esi, esi
# av_abort_msg(rdi = status, rsi = message C string or 0 for the reason phrase)
.globl av_abort_msg
av_abort_msg:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    call av_status
    call av_out_reset
    test r12, r12
    jnz 0f
    mov rdi, rbx
    call av_reason
    mov r12, rax
0:
    call av_wants_json
    test eax, eax
    jz 1f
    call av_json_header
    call av_json_begin_obj
    cstr rdi, "message"
    call av_json_key
    mov rdi, r12
    call av_strlen
    mov rsi, rax
    mov rdi, r12
    call av_json_str
    call av_json_end_obj
    jmp 9f
1:  # resources/views/errors/<code>.html if present
    mov rdi, rbx
    mov rsi, rsp
    call av_utoa
    mov rsi, rax
    mov rdi, rsp
    call av_dup
    mov r13, rax
.weak av_view_with
.weak av_view_try
    lea rax, [rip + av_view_try]
    test rax, rax
    jz 59f
    mov rdi, r13
    call av_strlen
    mov rdx, rax
    mov rsi, r13
    cstr rdi, "code"
    call av_view_with
    mov rdi, r12
    call av_strlen
    mov rdx, rax
    mov rsi, r12
    cstr rdi, "message"
    call av_view_with
    call av_sb_reset
    cstr rdi, "errors."
    call av_sb_cstr
    mov rdi, r13
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_view_try
    test eax, eax
    jnz 9f
59: cstr rdi, "<!doctype html><title>"
    call av_out_cstr
    mov rdi, r13
    call av_out_cstr
    cstr rdi, "</title><h1>"
    call av_out_cstr
    mov rdi, r13
    call av_out_cstr
    mov dil, ' '
    call av_out_char
    mov rdi, r12
    call av_out_cstr
    cstr rdi, "</h1>"
    call av_out_cstr
9:  add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

# Format Unix timestamp rdi as IMF-fixdate (RFC 9110 §5.6.7) into rsi[48] -> rax = len
.globl av_http_date
av_http_date:
    push rbx
    sub rsp, 80                       # [0] time_t, [8..71] struct tm
    mov [rsp], rdi
    mov rbx, rsi
    mov rdi, rsp
    lea rsi, [rsp + 8]
    call gmtime_r@PLT
    mov rdi, rbx
    mov esi, 48
    lea rdx, [rip + http_date_fmt]
    lea rcx, [rsp + 8]
    call strftime@PLT
    add rsp, 80
    pop rbx
    ret

# Refresh cached per-second Date header string -> (rax = ptr, rdx = len)
cached_date:
    sub rsp, 8
    call av_now
    cmp rax, [rip + date_last_sec]
    je 1f
    mov [rip + date_last_sec], rax
    mov rdi, rax
    lea rsi, [rip + date_buf]
    call av_http_date
    mov [rip + date_len], rax
1:  lea rax, [rip + date_buf]
    mov rdx, [rip + date_len]
    add rsp, 8
    ret

# Compress (rdi, rsi) with RFC 1952 gzip via persistent z_stream -> rax = compressed len (or 0 on fail)
gzip_compress:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    cmp qword ptr [rip + gzip_ready], 0
    jne 1f
    # Initialize persistent z_stream once per worker (level=1 for lowest latency/CPU, windowBits=31=gzip)
    lea rdi, [rip + z_stream]
    xor eax, eax
    mov ecx, 112
    rep stosb
    call zlibVersion@PLT
    mov r8, rax                       # version string
    sub rsp, 16
    mov [rsp], r8                     # arg 7: version
    mov qword ptr [rsp + 8], 112      # arg 8: stream_size
    lea rdi, [rip + z_stream]
    mov esi, 1                        # Z_BEST_SPEED (level 1)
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
    lea rcx, [rip + gzip_buf]
    mov [rax + 24], rcx               # next_out
    mov dword ptr [rax + 32], GZIP_CAP # avail_out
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

# eax = 1 if current response should be gzip-encoded (RFC 9110 §8.4)
should_gzip:
    push rbx
    push r12
    sub rsp, 8
    # resolve GZIP_RESPONSES mode once (0=off, 1=api+assets default, 2=all)
    mov rax, [rip + gzip_mode]
    test rax, rax
    jns 0f
    mov qword ptr [rip + gzip_mode], 1
    cstr rdi, "GZIP_RESPONSES"
    call av_env
    test rdx, rdx
    jz 0f
    mov rbx, rax
    mov r12, rdx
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
    test eax, eax
    jz 0f
    mov qword ptr [rip + gzip_mode], 2
    jmp 0f
10: mov qword ptr [rip + gzip_mode], 0
0:  cmp qword ptr [rip + gzip_mode], 0
    je 8f
    mov rax, [rip + resp_status]
    cmp rax, 204
    je 8f
    cmp rax, 304
    je 8f
    cmp rax, 200
    jb 8f
    cmp qword ptr [rip + av_out_len], 32
    jb 8f
    # Check Accept-Encoding contains "gzip" (and honor RFC 9110 q=0 refusal)
    cstr rdi, "Accept-Encoding"
    call av_header
    test rax, rax
    jz 8f
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, "gzip"
    call find_ci
    test rax, rax
    js 8f
    # Inspect optional ";q=0[.0...]" immediately following "gzip"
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
    # if value starts with '0' and contains no digit '1'..'9' before ',' / ';' / end -> q=0 (refused!)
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
    jbe .Lgq_ok                       # q=0.x with nonzero digit -> allowed
16: inc rcx
    jmp 15b
.Lgq_ok:
    # Check Content-Type is compressible
    mov rbx, [rip + resp_ctype]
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
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# Serialize the response and write it to fd rdi (with Date, optional gzip, single writev)
.globl av_send
av_send:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                       # [0..31] iovec[2], [32] is_gzip (16-byte aligned)
    mov rbx, rdi
    # Determine body buffer & length (raw vs gzip)
    lea r14, [rip + av_out_buf]       # body_ptr
    mov r15, [rip + av_out_len]       # body_len
    xor eax, eax
    mov [rsp + 32], rax               # is_gzip = 0
    call should_gzip
    test eax, eax
    jz 0f
    lea rdi, [rip + av_out_buf]
    mov rsi, [rip + av_out_len]
    call gzip_compress
    test rax, rax
    jz 0f
    lea r14, [rip + gzip_buf]
    mov r15, rax
    mov qword ptr [rsp + 32], 1       # is_gzip = 1
0:  lea r12, [rip + head_buf]         # cursor
    mov r13, r12
    # status line
    cstr rsi, "HTTP/1.1 "
    call head_cstr
    mov rdi, [rip + resp_status]
    mov rsi, r12
    call av_utoa
    add r12, rax
    mov byte ptr [r12], ' '
    inc r12
    mov rdi, [rip + resp_status]
    call av_reason
    mov rsi, rax
    call head_cstr
    cstr rsi, "\r\nDate: "
    call head_cstr
    call cached_date
    mov rdi, r12
    mov rsi, rax
    mov rcx, rdx
    rep movsb
    mov r12, rdi
    cstr rsi, "\r\nServer: Asmvel\r\nConnection: "
    call head_cstr
    cstr rsi, "close"
    cmp qword ptr [rip + av_keep_alive], 0
    je 1f
    cstr rsi, "keep-alive"
1:  call head_cstr
    cstr rsi, "\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: SAMEORIGIN\r\nReferrer-Policy: strict-origin-when-cross-origin\r\n"
    call head_cstr
    mov rax, [rip + av_active_ssl@GOTPCREL]
    test rax, rax
    jz 11f
    cmp qword ptr [rax], 0
    je 11f
    cstr rsi, "Strict-Transport-Security: max-age=31536000; includeSubDomains\r\n"
    call head_cstr
11: mov rax, [rip + resp_status]
    cmp rax, 204
    je 2f
    cmp rax, 304
    je 2f
    cmp rax, 200
    jb 2f
    cstr rsi, "Content-Type: "
    call head_cstr
    mov rsi, [rip + resp_ctype]
    call head_cstr
    cmp qword ptr [rsp + 32], 0
    je 15f
    cstr rsi, "\r\nContent-Encoding: gzip\r\nVary: Accept-Encoding"
    call head_cstr
15: cstr rsi, "\r\nContent-Length: "
    call head_cstr
    mov rdi, r15
    mov rsi, r12
    call av_utoa
    add r12, rax
    mov byte ptr [r12], 13
    mov byte ptr [r12 + 1], 10
    add r12, 2
2:  # extra headers
    mov rdi, r12
    lea rsi, [rip + resp_hdrs]
    mov rcx, [rip + resp_hdrs_len]
    rep movsb
    mov r12, rdi
    mov byte ptr [r12], 13
    mov byte ptr [r12 + 1], 10
    add r12, 2
    mov rdx, r12
    sub rdx, r13                      # head_len
    # If native TLS is active, write via SSL_write
    mov rax, [rip + av_active_ssl@GOTPCREL]
    test rax, rax
    jz .Ls_plain
    mov rax, [rax]
    test rax, rax
    jz .Ls_plain
    mov [rsp], rax                    # ssl
    mov rdi, rax
    mov rsi, r13
    # rdx = head_len
    call av_tls_write_all
    cmp qword ptr [rip + av_head_request], 0
    jne 9f
    mov rax, [rip + resp_status]
    cmp rax, 204
    je 9f
    cmp rax, 304
    je 9f
    cmp rax, 200
    jb 9f
    test r15, r15
    jz 9f
    mov rdi, [rsp]
    mov rsi, r14
    mov rdx, r15
    call av_tls_write_all
    jmp 9f
.Ls_plain:
    # check if body should be omitted (HEAD / 204 / 304 / 1xx / empty)
    cmp qword ptr [rip + av_head_request], 0
    jne .Ls_head_only
    mov rax, [rip + resp_status]
    cmp rax, 204
    je .Ls_head_only
    cmp rax, 304
    je .Ls_head_only
    cmp rax, 200
    jb .Ls_head_only
    test r15, r15
    jz .Ls_head_only
    # Write headers + body atomically in a single writev syscall!
    mov [rsp], r13
    mov [rsp + 8], rdx
    mov [rsp + 16], r14
    mov [rsp + 24], r15
    mov r12, rdx                      # save head_len
.Ls_wv:
    mov eax, SYS_writev
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 2
    syscall
    cmp rax, -4                       # EINTR
    je .Ls_wv
    test rax, rax
    jle 9f
    lea rcx, [r12 + r15]
    cmp rax, rcx
    jae 9f
    # partial writev fallback: finish remaining bytes
    cmp rax, r12
    jb .Ls_part_hdr
    sub rax, r12
    lea rsi, [r14 + rax]
    mov rdx, r15
    sub rdx, rax
    mov rdi, rbx
    call av_write_all
    jmp 9f
.Ls_part_hdr:
    lea rsi, [r13 + rax]
    mov rdx, r12
    sub rdx, rax
    mov rdi, rbx
    call av_write_all
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    call av_write_all
    jmp 9f
.Ls_head_only:
    mov rdi, rbx
    mov rsi, r13
    call av_write_all
9:  add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# append C string rsi at r12 (head cursor)
head_cstr:
1:  mov al, [rsi]
    test al, al
    jz 2f
    mov [r12], al
    inc r12
    inc rsi
    jmp 1b
2:  ret
