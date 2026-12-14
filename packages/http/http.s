# ============================================================================
#  http.s - HTTP/1.1 request parsing, input accessors, response building
# ============================================================================
.include "asmvel.inc"

.weak av_active_ssl
.weak av_tls_read
.weak av_tls_write_all
.weak av_h3_port
.weak av_sha256
.weak av_b64_encode

.ifdef AV_TINY
.equ HDR_CAP,   512
.equ URI_MAX,   256
.equ BODY_MAX,  1024
.equ MAX_HDRS,  16
.equ MAX_PARAMS, 4
.equ RH_CAP,    512
.equ MAX_PARTS, 4
.else
.ifdef AV_EMBEDDED
.equ HDR_CAP,   2048
.equ URI_MAX,   1024
.equ BODY_MAX,  8192
.equ MAX_HDRS,  64
.equ MAX_PARAMS, 8
.equ RH_CAP,    8192
.equ MAX_PARTS, 32
.else
.equ HDR_CAP,   32768
.equ URI_MAX,   8192
.equ BODY_MAX,  67108864          # hard cap; MAX_BODY_SIZE sets the limit
.equ MAX_HDRS,  64
.equ MAX_PARAMS, 8
.equ RH_CAP,    8192
.equ MAX_PARTS, 32
.endif
.endif
.equ REQ_CAP,   HDR_CAP + BODY_MAX

.bss
.balign 16
.ifdef AV_TINY
req_buf_emb: .skip REQ_CAP + 16
.else
.ifdef AV_EMBEDDED
req_buf_emb: .skip REQ_CAP + 16
.endif
.endif
req_hdrs:    .skip MAX_HDRS * 32
req_params:  .skip MAX_PARAMS * 32
mp_parts:    .skip MAX_PARTS * PART_SIZE
resp_hdrs:   .skip RH_CAP
head_buf:    .skip RH_CAP + 512

.data
.balign 8
.ifdef AV_TINY
req_buf_ptr:   .quad req_buf_emb
.else
.ifdef AV_EMBEDDED
req_buf_ptr:   .quad req_buf_emb
.else
req_buf_ptr:   .quad 0
.endif
.endif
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
req_hdr_flags: .quad 0                # bit0=Accept-Encoding, bit1=Want-Repr-Digest
req_param_n:   .quad 0
carry_off:     .quad 0
carry_l:       .quad 0
body_max_cached: .quad 0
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
.globl av_sendfile_fd
av_sendfile_fd:  .quad -1
.globl av_sendfile_len
av_sendfile_len: .quad 0
.globl av_h1_active
av_h1_active:    .quad 0
.globl av_server_timing_on
av_server_timing_on: .quad 0
.globl av_req_start_us
av_req_start_us: .quad 0
resp_status:   .quad 200
resp_ctype:    .quad default_ctype
resp_hdrs_len: .quad 0

.section .rodata
default_ctype: .asciz "text/html; charset=utf-8"
json_ctype:    .asciz "application/json"
crlf4:         .ascii "\r\n\r\n"
cont_100:      .ascii "HTTP/1.1 100 Continue\r\n\r\n"
cont_100_end:
resp_200_date: .ascii "HTTP/1.1 200 OK\r\nDate: "
resp_hdr_ka:   .ascii "\r\nServer: Asmvel\r\nConnection: keep-alive\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: SAMEORIGIN\r\nReferrer-Policy: strict-origin-when-cross-origin\r\nCross-Origin-Opener-Policy: same-origin\r\nCross-Origin-Resource-Policy: same-origin\r\n"
.equ resp_hdr_ka_len, . - resp_hdr_ka
resp_hdr_cl:   .ascii "\r\nServer: Asmvel\r\nConnection: close\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: SAMEORIGIN\r\nReferrer-Policy: strict-origin-when-cross-origin\r\nCross-Origin-Opener-Policy: same-origin\r\nCross-Origin-Resource-Policy: same-origin\r\n"
.equ resp_hdr_cl_len, . - resp_hdr_cl
.balign 16
.Lsimd_lf:     .fill 16, 1, 10

.balign 8
reasons:
    .quad 100, r100, 103, r103, 200, r200, 201, r201, 204, r204, 206, r206
    .quad 301, r301, 302, r302, 303, r303, 304, r304, 307, r307, 308, r308
    .quad 400, r400, 401, r401, 403, r403, 404, r404, 405, r405
    .quad 406, r406, 408, r408, 409, r409, 410, r410, 411, r411
    .quad 412, r412, 413, r413, 414, r414, 415, r415, 416, r416
    .quad 417, r417, 419, r419, 421, r421, 422, r422, 425, r425, 426, r426, 429, r429, 431, r431
    .quad 500, r500, 501, r501, 502, r502, 503, r503, 504, r504, 505, r505, 0, rxxx
r100: .asciz "Continue"
r103: .asciz "Early Hints"
r200: .asciz "OK"
r201: .asciz "Created"
r204: .asciz "No Content"
r206: .asciz "Partial Content"
r301: .asciz "Moved Permanently"
r302: .asciz "Found"
r303: .asciz "See Other"
r304: .asciz "Not Modified"
r307: .asciz "Temporary Redirect"
r308: .asciz "Permanent Redirect"
r400: .asciz "Bad Request"
r401: .asciz "Unauthorized"
r403: .asciz "Forbidden"
r404: .asciz "Not Found"
r405: .asciz "Method Not Allowed"
r406: .asciz "Not Acceptable"
r408: .asciz "Request Timeout"
r409: .asciz "Conflict"
r410: .asciz "Gone"
r411: .asciz "Length Required"
r412: .asciz "Precondition Failed"
r413: .asciz "Content Too Large"
r414: .asciz "URI Too Long"
r415: .asciz "Unsupported Media Type"
r416: .asciz "Range Not Satisfiable"
r417: .asciz "Expectation Failed"
r419: .asciz "Page Expired"
r421: .asciz "Misdirected Request"
r422: .asciz "Unprocessable Content"
r425: .asciz "Too Early"
r426: .asciz "Upgrade Required"
r429: .asciz "Too Many Requests"
r431: .asciz "Request Header Fields Too Large"
r500: .asciz "Internal Server Error"
r501: .asciz "Not Implemented"
r502: .asciz "Bad Gateway"
r503: .asciz "Service Unavailable"
r504: .asciz "Gateway Timeout"
r505: .asciz "HTTP Version Not Supported"
rxxx: .asciz "Unknown"

.text
# Ensure req_buf_ptr is allocated (lazy demand-paged anonymous mmap -> 0 static .bss)
# Returns rax = req_buf_ptr (preserves rdi, rsi, rdx, rcx, r8, r9)
ensure_req_buf:
    mov rax, [rip + req_buf_ptr]
    test rax, rax
    jnz 9f
    push rdi
    push rsi
    push rdx
    push rcx
    push r8
    push r9
    push r10
    push r11
    mov eax, SYS_mmap
    xor edi, edi                      # addr = NULL
    mov rsi, REQ_CAP + 16             # length
    mov edx, 3                        # PROT_READ | PROT_WRITE
    mov r10d, 0x22                    # MAP_PRIVATE | MAP_ANONYMOUS
    mov r8, -1                        # fd = -1
    xor r9d, r9d                      # offset = 0
    syscall
    cmp rax, -4096
    ja 8f
    mov [rip + req_buf_ptr], rax
    pop r11
    pop r10
    pop r9
    pop r8
    pop rcx
    pop rdx
    pop rsi
    pop rdi
9:  ret
8:  cstr rdi, "req_buf mmap failed"
    jmp av_panic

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
    call ensure_req_buf
    mov [rip + carry_l], rsi
    mov qword ptr [rip + carry_off], 0
    mov rcx, rsi
    mov rsi, rdi
    mov rdi, rax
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
    mov rsi, [rip + req_buf_ptr]
    add rsi, [rip + carry_off]
    rep movsb
    mov qword ptr [rip + carry_l], 0
    mov qword ptr [rip + carry_off], 0
9:  ret

# 256-byte LUT for RFC 9110 §5.6.2 HTTP token characters (1 cycle/byte)
.pushsection .rodata
.balign 64
tchar_lut:
    # 0..31: CTLs = 0
    .byte 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0
    .byte 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0
    # 32..47: SP(0) !(1) "(0) #(1) $(1) %(1) &(1) '(1) ((0) )(0) *(1) +(1) ,(0) -(1) .(1) /(0)
    .byte 0,1,0,1,1,1,1,1, 0,0,1,1,0,1,1,0
    # 48..63: 0-9(1) :(0) ;(0) <(0) =(0) >(0) ?(0)
    .byte 1,1,1,1,1,1,1,1, 1,1,0,0,0,0,0,0
    # 64..79: @(0) A-O(1)
    .byte 0,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1
    # 80..95: P-Z(1) [(0) \(0) ](0) ^(1) _(1)
    .byte 1,1,1,1,1,1,1,1, 1,1,1,0,0,0,1,1
    # 96..111: `(1) a-o(1)
    .byte 1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1
    # 112..127: p-z(1) {(0) |(1) }(0) ~(1) DEL(0)
    .byte 1,1,1,1,1,1,1,1, 1,1,1,0,1,0,1,0
    # 128..255: non-ASCII = 0
    .fill 128, 1, 0
.popsection

# eax = 1 if byte dil is a valid HTTP token char (RFC 9110 §5.6.2 tchar)
is_tchar:
    movzx eax, dil
    lea r11, [rip + tchar_lut]
    movzx eax, byte ptr [r11 + rax]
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
    call ensure_req_buf
    mov qword ptr [rip + av_req_asterisk], 0
    # move carried bytes to the front of the buffer
    mov r12, [rip + carry_l]
    mov qword ptr [rip + carry_l], 0
    test r12, r12
    jz 1f
    cmp qword ptr [rip + carry_off], 0
    je 2f
    mov rdi, [rip + req_buf_ptr]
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
2:  mov rdi, [rip + req_buf_ptr]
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
    mov r14, [rip + req_buf_ptr]      # cursor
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
    jg 432f
    # RFC 9112 §3.2.3: authority-form (host:port) is valid for CONNECT -> 501 Not Implemented
    mov rdi, [rip + req_method_p]
    mov rsi, [rip + req_method_l]
    cstr rdx, "CONNECT"
    call av_streq_cstr
    test eax, eax
    jnz .Lerr501
    jmp .Lerr400
432: lea r14, [r14 + rax + 3]          # authority start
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
    mov qword ptr [rip + req_hdr_flags], 0
    mov qword ptr [rsp + 24], 0       # host_count
    mov qword ptr [rsp + 32], -1      # seen_cl (-1 = none)
.Lhdr_line:
    cmp r14, r15
    jae .Lhdrs_done
    mov rcx, r14                      # find end of line ('\n') via SSE2 16-byte SIMD
    movdqa xmm2, [rip + .Lsimd_lf]
90: lea rax, [rcx + 16]
    cmp rax, r15
    ja 9f
    movdqu xmm0, [rcx]
    pcmpeqb xmm0, xmm2
    pmovmskb eax, xmm0
    test eax, eax
    jnz 91f
    add rcx, 16
    jmp 90b
91: bsf eax, eax
    add rcx, rax
    jmp 10f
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
    # RFC 9110 §5.5: reject CTL chars in header value (0x00..0x08, 0x0A..0x1F, 0x7F)
    xor r11d, r11d
130: cmp r11, rdx
    jae 1309f
    movzx ecx, byte ptr [rax + r11]
    cmp cl, 9
    je 1301f
    cmp cl, 0x20
    jb 138f
    cmp cl, 0x7f
    je 138f
1301: inc r11
    jmp 130b
1309:
    # Fast-path header presence bitmask (1-cycle length+first-char filter for av_send)
    mov rdi, [r10]
    mov rsi, [r10 + 8]
    cmp rsi, 15
    jne 13091f
    movzx ecx, byte ptr [rdi]
    or cl, 0x20
    cmp cl, 'a'                       # Accept-Encoding
    jne 13092f
    or qword ptr [rip + req_hdr_flags], 1
    jmp 13092f
13091:
    cmp rsi, 16
    jne 13092f
    movzx ecx, byte ptr [rdi]
    or cl, 0x20
    cmp cl, 'w'                       # Want-Repr-Digest
    jne 13092f
    or qword ptr [rip + req_hdr_flags], 2
13092:
    # Check if Host header (count it for RFC 9112 §3.2)
    cmp rsi, 4
    jne 131f
    cstr rdx, "Host"
    mov ecx, 4
    call av_streq_ci
    test eax, eax
    jz 131f
    inc qword ptr [rsp + 32 + 24]     # host_count (note +32 for 4 pushes)
131:
    # Check if Content-Length header (skip av_streq_ci unless len == 14!)
    mov r10, [rsp + 8]
    mov rsi, [r10 + 8]
    cmp rsi, 14
    jne 139f
    mov rdi, [r10]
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
    # RFC 9110 §8.6: parse comma-separated Content-Length values; all must be strict digits and equal
    lea r11, [rdi + rsi]
    mov r10, rdi
1320: cmp r10, r11
    jae 139f
1321: cmp r10, r11
    jae 138f
    movzx eax, byte ptr [r10]
    cmp al, ' '
    je 1322f
    cmp al, 9
    jne 1323f
1322: inc r10
    jmp 1321b
1323: mov rdi, r10
1324: cmp r10, r11
    jae 1325f
    movzx eax, byte ptr [r10]
    sub eax, '0'
    cmp eax, 9
    ja 1325f
    inc r10
    jmp 1324b
1325: mov rsi, r10
    sub rsi, rdi
    test rsi, rsi
    jz 138f
    call av_atoi
    test edx, edx
    jz 138f
    test rax, rax
    js 138f
    mov rcx, [rsp + 32 + 32]
    cmp rcx, -1
    je 1326f
    cmp rcx, rax
    jne 138f
1326: mov [rsp + 32 + 32], rax
1327: cmp r10, r11
    jae 139f
    movzx eax, byte ptr [r10]
    cmp al, ' '
    je 1328f
    cmp al, 9
    je 1328f
    cmp al, ','
    jne 138f
    inc r10
    cmp r10, r11
    jae 138f
    jmp 1320b
1328: inc r10
    jmp 1327b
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
    mov rax, [rip + req_buf_ptr]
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
    mov rdx, [rip + req_buf_ptr]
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
19: mov rdx, [rip + req_buf_ptr]
    # RFC 9112 §7.1: chunk-data MUST be followed by CRLF
    mov rax, [rsp + 8]
    lea rcx, [rdx + r14]
    cmp byte ptr [rcx + rax], 13
    jne .Lerr400
    cmp byte ptr [rcx + rax + 1], 10
    jne .Lerr400
    lea rdi, [rdx + r15]
    mov rsi, rcx
    mov rcx, rax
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
    mov qword ptr [rip + av_h1_active], 1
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
    mov rsi, [rip + req_buf_ptr]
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
    mov rsi, [rip + req_buf_ptr]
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
1:  mov rdi, [rip + req_buf_ptr]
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
    mov rdi, [rip + av_sendfile_fd]
    test rdi, rdi
    js 1f
    mov eax, SYS_close
    syscall
    mov qword ptr [rip + av_sendfile_fd], -1
1:  mov qword ptr [rip + av_sendfile_len], 0
    mov qword ptr [rip + av_h1_active], 0
    mov qword ptr [rip + av_req_start_us], 0
    mov qword ptr [rip + req_hdr_n], 0
    mov qword ptr [rip + req_hdr_flags], 0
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

# Attach an open regular-file descriptor for zero-copy SYS_sendfile in av_send
# av_sendfile_attach(rdi = fd, rsi = byte_len)
.globl av_sendfile_attach
av_sendfile_attach:
    mov [rip + av_sendfile_fd], rdi
    mov [rip + av_sendfile_len], rsi
    ret

# Open regular file rdi (cstr) of length rsi for zero-copy SYS_sendfile -> rax = 0 ok / -1 err
# Ownership of the FD stays inside http.s (closed in av_send or av_http_reset).
.globl av_sendfile_open
av_sendfile_open:
    push rbx
    mov rbx, rsi
    mov eax, SYS_open
    xor esi, esi                      # O_RDONLY
    xor edx, edx
    syscall
    test rax, rax
    js 8f
    mov [rip + av_sendfile_fd], rax
    mov [rip + av_sendfile_len], rbx
    xor eax, eax
    pop rbx
    ret
8:  mov rax, -1
    pop rbx
    ret

# Return bitmask of fast-path request headers (bit0=Accept-Encoding, bit1=Want-Repr-Digest)
.globl av_req_hdr_flags
av_req_hdr_flags:
    mov rax, [rip + req_hdr_flags]
    ret

# Enable or disable Server-Timing response header programmatically (rdi = 0/1)
.globl av_server_timing_set
av_server_timing_set:
    mov [rip + av_server_timing_on], rdi
    ret

# Initialize Server-Timing toggle once at worker startup (SERVER_TIMING=true|1 or APP_DEBUG=true|1)
.globl av_server_timing_init
av_server_timing_init:
    push rbx
    push r12
    sub rsp, 8
    mov qword ptr [rip + av_server_timing_on], 0
    cstr rdi, "SERVER_TIMING"
    call av_env
    test rdx, rdx
    jz 1f
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "true"
    call av_streq_cstr
    test eax, eax
    jnz 8f
    cmp r12, 1
    jne 9f
    cmp byte ptr [rbx], '1'
    je 8f
    jmp 9f
1:  cstr rdi, "APP_DEBUG"
    call av_env
    test rdx, rdx
    jz 9f
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "true"
    call av_streq_cstr
    test eax, eax
    jnz 8f
    cmp r12, 1
    jne 9f
    cmp byte ptr [rbx], '1'
    jne 9f
8:  mov qword ptr [rip + av_server_timing_on], 1
9:  add rsp, 8
    pop r12
    pop rbx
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
    call av_find_ci
    pop rdx
    pop rdi
    test rax, rax
    jns 8f
    mov rsi, rdx
    strlit rdx, rcx, "keep-alive"
    call av_find_ci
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
.globl av_find_ci
av_find_ci:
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
    call av_find_ci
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

### Count uploaded files in a multipart request (rdi = field name C-string, or 0 for ALL uploaded files).
### Returns rax = file count (0 if not multipart or none found).
.globl av_file_count
av_file_count:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi                      # field name or 0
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
    call multipart_parse
    xor r13d, r13d                    # field_len
    test r12, r12
    jz 0f
    mov rdi, r12
    call av_strlen
    mov r13, rax
0:  lea rbx, [rip + mp_parts]
    xor r14d, r14d                    # loop index
    xor r15d, r15d                    # match count
1:  cmp r14, [rip + mp_n]
    jae 7f
    cmp qword ptr [rbx + PART_FILENAME + 8], 0
    je 2f
    test r12, r12
    jz 15f
    mov rdi, [rbx + PART_NAME]
    mov rsi, [rbx + PART_NAME + 8]
    mov rdx, r12
    mov rcx, r13
    call av_streq
    test eax, eax
    jz 2f
15: inc r15
2:  add rbx, PART_SIZE
    inc r14
    jmp 1b
7:  mov rax, r15
    jmp 9f
8:  xor eax, eax
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Get the N-th uploaded file part in a multipart request (for multi-file uploads like photos[] / attachments[]).
### rdi = field name C-string (or 0 for ALL uploaded files), rsi = 0-based index -> rax = PART_* ptr or 0.
.globl av_file_at
av_file_at:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 8
    mov r12, rdi                      # field name or 0
    mov rbp, rsi                      # target index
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
    call multipart_parse
    xor r13d, r13d
    test r12, r12
    jz 0f
    mov rdi, r12
    call av_strlen
    mov r13, rax
0:  lea rbx, [rip + mp_parts]
    xor r14d, r14d                    # loop index
    xor r15d, r15d                    # match index
1:  cmp r14, [rip + mp_n]
    jae 8f
    cmp qword ptr [rbx + PART_FILENAME + 8], 0
    je 2f
    test r12, r12
    jz 15f
    mov rdi, [rbx + PART_NAME]
    mov rsi, [rbx + PART_NAME + 8]
    mov rdx, r12
    mov rcx, r13
    call av_streq
    test eax, eax
    jz 2f
15: cmp r15, rbp
    je 7f
    inc r15
2:  add rbx, PART_SIZE
    inc r14
    jmp 1b
7:  mov rax, rbx
    jmp 9f
8:  xor eax, eax
9:  add rsp, 8
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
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
    # RFC 9457 Problem Details for HTTP APIs (Accept: application/problem+json)
    cstr rdi, "Accept"
    call av_header
    test rax, rax
    jz .Lab_norm
    mov rdi, rax
    mov rsi, rdx
    strlit rdx, rcx, "problem+json"
    call av_find_ci
    test rax, rax
    js .Lab_norm
    cstr rdi, "application/problem+json"
    call av_content_type
    call av_json_begin_obj
    cstr rdi, "type"
    call av_json_key
    strlit rdi, rsi, "about:blank"
    call av_json_str
    cstr rdi, "title"
    call av_json_key
    mov rdi, rbx
    call av_reason
    mov rdi, rax
    call av_strlen
    mov rsi, rax
    mov rdi, rbx
    call av_reason
    mov rdi, rax
    call av_json_str
    cstr rdi, "status"
    call av_json_key
    mov rdi, rbx
    call av_json_int
    cstr rdi, "detail"
    call av_json_key
    mov rdi, r12
    call av_strlen
    mov rsi, rax
    mov rdi, r12
    call av_json_str
    cstr rdi, "instance"
    call av_json_key
    mov rdi, [rip + req_path_p]
    mov rsi, [rip + req_path_l]
    test rdi, rdi
    jnz .Lab_inst
    strlit rdi, rsi, "/"
.Lab_inst:
    call av_json_str
    call av_json_end_obj
    jmp 9f
.Lab_norm:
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

# Serialize the response and write it to fd rdi (Date, zstd/br/gzip, RFC 9530 Repr-Digest, HSTS, Alt-Svc, writev)
.globl av_send
av_send:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 80                       # [0..31] iovec[2], [32] codec, [40..71] sha256 digest (16-byte aligned)
    mov rbx, rdi
    # Determine body buffer & length (zero-copy sendfile vs raw vs zstd/br/gzip)
    lea r14, [rip + av_out_buf]       # body_ptr
    mov r15, [rip + av_out_len]       # body_len
    xor eax, eax
    mov [rsp + 32], rax               # codec = ENC_NONE (0)
    cmp qword ptr [rip + av_sendfile_fd], 0
    jl .Lsend_norm_body
    mov r15, [rip + av_sendfile_len]
    jmp 0f
.Lsend_norm_body:
    test qword ptr [rip + req_hdr_flags], 1
    jz 0f                             # fast-skip compression when no Accept-Encoding header!
    mov rdi, [rip + resp_status]
    mov rsi, [rip + resp_ctype]
    call av_compress_negotiate
    test eax, eax
    jz 0f
    mov [rsp + 32], rax               # candidate codec
    mov edx, eax
    lea rdi, [rip + av_out_buf]
    mov rsi, [rip + av_out_len]
    call av_compress_encode
    test rax, rax
    jnz 10f
    mov qword ptr [rsp + 32], 0
    jmp 0f
10: lea r14, [rip + av_gzip_buf]
    mov r15, rax
0:  lea r12, [rip + head_buf]         # cursor
    mov r13, r12
    # Fast-path status line for 200 OK (single 23-byte bulk copy, 0 function calls)
    mov rax, [rip + resp_status]
    cmp rax, 200
    jne .Lsend_st_slow
    lea rsi, [rip + resp_200_date]
    mov rdi, r12
    mov ecx, 23
    rep movsb
    mov r12, rdi
    jmp .Lsend_date
.Lsend_st_slow:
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
.Lsend_date:
    call av_cached_http_date
    mov rdi, r12
    mov rsi, rax
    mov rcx, rdx
    rep movsb
    mov r12, rdi
    # Single ERMS bulk copy for constant Server + Connection + Security headers (0 strlen calls)
    cmp qword ptr [rip + av_keep_alive], 0
    je 1f
    lea rsi, [rip + resp_hdr_ka]
    mov ecx, resp_hdr_ka_len
    jmp 101f
1:  lea rsi, [rip + resp_hdr_cl]
    mov ecx, resp_hdr_cl_len
101:
    mov rdi, r12
    rep movsb
    mov r12, rdi
    mov rax, [rip + av_active_ssl@GOTPCREL]
    test rax, rax
    jz 11f
    cmp qword ptr [rax], 0
    je 11f
    cstr rsi, "Strict-Transport-Security: max-age=63072000; includeSubDomains; preload\r\n"
    call head_cstr
    # RFC 7838 Alt-Svc advertisement when HTTP/3 QUIC listener is active
    mov rax, [rip + av_h3_port@GOTPCREL]
    test rax, rax
    jz 11f
    mov rdi, [rax]
    test rdi, rdi
    jz 11f
    cstr rsi, "Alt-Svc: h3=\":"
    call head_cstr
    mov rsi, r12
    call av_utoa
    add r12, rax
    cstr rsi, "\"; ma=86400\r\n"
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
    mov edi, [rsp + 32]
    test edi, edi
    jz 15f
    cstr rsi, "\r\nContent-Encoding: "
    call head_cstr
    mov edi, [rsp + 32]
    call av_compress_name
    mov rsi, rax
    call head_cstr
    cstr rsi, "\r\nVary: Accept-Encoding"
    call head_cstr
15: # RFC 9530 Repr-Digest (1-cycle bitmask fast-skip when client didn't send Want-Repr-Digest)
    test qword ptr [rip + req_hdr_flags], 2
    jz 16f
    cstr rdi, "Want-Repr-Digest"
    call av_header
    test rax, rax
    jz 16f
    mov rdi, rax
    mov rsi, rdx
    strlit rdx, rcx, "sha-256"
    call av_find_ci
    test rax, rax
    js 16f
    mov rax, [rip + av_sha256@GOTPCREL]
    test rax, rax
    jz 16f
    mov rcx, [rip + av_b64_encode@GOTPCREL]
    test rcx, rcx
    jz 16f
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rsp + 40]
    call rax
    lea rdi, [rsp + 40]
    mov esi, 32
    xor edx, edx
    call av_b64_encode
    push rdx
    push rax
    cstr rsi, "\r\nRepr-Digest: sha-256=:"
    call head_cstr
    pop rsi
    pop rcx
    mov rdi, r12
    rep movsb
    mov r12, rdi
    mov byte ptr [r12], ':'
    inc r12
16: cstr rsi, "\r\nContent-Length: "
    call head_cstr
    mov rdi, r15
    mov rsi, r12
    call av_utoa
    add r12, rax
    mov byte ptr [r12], 13
    mov byte ptr [r12 + 1], 10
    add r12, 2
2:  # optional W3C Server-Timing header (when SERVER_TIMING=true or APP_DEBUG=true)
    cmp qword ptr [rip + av_server_timing_on], 0
    je .Ls_extra_hdrs
    mov rax, [rip + av_req_start_us]
    test rax, rax
    jz .Ls_extra_hdrs
    call av_now_us
    sub rax, [rip + av_req_start_us]
    jns .Ls_st_pos
    xor eax, eax
.Ls_st_pos:
    # Format Server-Timing: app;dur=<ms>.<3-digit-us>\r\n
    xor edx, edx
    mov ecx, 1000
    div rcx                           # rax = ms, rdx = frac us (0..999)
    push rdx
    push rax
    cstr rsi, "Server-Timing: app;dur="
    call head_cstr
    pop rdi                           # ms
    mov rsi, r12
    call av_utoa
    add r12, rax
    mov byte ptr [r12], '.'
    inc r12
    pop rax                           # frac (0..999)
    xor edx, edx
    mov ecx, 100
    div rcx                           # al = hundreds, rdx = 0..99
    add al, '0'
    mov [r12], al
    inc r12
    mov rax, rdx
    xor edx, edx
    mov ecx, 10
    div rcx                           # al = tens, dl = ones
    add al, '0'
    mov [r12], al
    inc r12
    add dl, '0'
    mov [r12], dl
    inc r12
    mov byte ptr [r12], 13
    mov byte ptr [r12 + 1], 10
    add r12, 2
.Ls_extra_hdrs:
    # extra headers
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
    # Zero-copy kernel-to-socket SYS_sendfile path for static files
    cmp qword ptr [rip + av_sendfile_fd], 0
    jl .Ls_writev_body
    mov rdi, rbx
    mov rsi, r13
    # rdx = head_len
    call av_write_all
    mov r12, r15                      # remaining bytes
.Ls_sf_loop:
    test r12, r12
    jz .Ls_sf_done
    mov eax, SYS_sendfile
    mov rdi, rbx                      # out_fd (client socket)
    mov rsi, [rip + av_sendfile_fd]   # in_fd (regular file)
    xor edx, edx                      # offset = NULL (use file offset)
    mov r10, r12                      # count
    syscall
    cmp rax, -4                       # EINTR
    je .Ls_sf_loop
    test rax, rax
    jle .Ls_sf_done
    sub r12, rax
    jmp .Ls_sf_loop
.Ls_sf_done:
    mov rdi, [rip + av_sendfile_fd]
    mov eax, SYS_close
    syscall
    mov qword ptr [rip + av_sendfile_fd], -1
    mov qword ptr [rip + av_sendfile_len], 0
    jmp 9f
.Ls_writev_body:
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
9:  add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ============================================= RFC 8297 103 Early Hints =====
# av_early_hints(rdi = link_value_cstr) - flushes HTTP/1.1 103 Early Hints
.globl av_early_hints
av_early_hints:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    call av_sb_reset
    cstr rdi, "HTTP/1.1 103 Early Hints\r\nLink: "
    call av_sb_cstr
    mov rdi, rbx
    call av_sb_cstr
    cstr rdi, "\r\n\r\n"
    call av_sb_cstr
    call av_sb_finish
    mov r12, rax
    mov rbx, rdx
    mov rax, [rip + av_active_ssl@GOTPCREL]
    test rax, rax
    jz 1f
    mov rdi, [rax]
    test rdi, rdi
    jz 1f
    mov rsi, r12
    mov rdx, rbx
    call av_tls_write_all
    jmp 9f
1:  mov rdi, [rip + av_client_fd]
    test rdi, rdi
    js 9f
    mov rsi, r12
    mov rdx, rbx
    call av_write_all
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# ================================== HTTP/2 & HTTP/3 Request/Response Hooks ==
# Inject synthetic request state from decoded HTTP/2 or HTTP/3 stream:
# av_http_set_method(rdi=p, rsi=l), av_http_set_path(rdi=p, rsi=l),
# av_http_set_query(rdi=p, rsi=l), av_http_set_body(rdi=p, rsi=l),
# av_http_add_req_hdr(rdi=name_p, rsi=name_l, rdx=val_p, rcx=val_l)
.globl av_http_set_method
av_http_set_method:
    mov [rip + req_method_p], rdi
    mov [rip + req_method_l], rsi
    # Check if HEAD
    mov qword ptr [rip + av_head_request], 0
    cmp rsi, 4
    jne 9f
    cmp dword ptr [rdi], 0x44414548   # "HEAD"
    jne 9f
    mov qword ptr [rip + av_head_request], 1
9:  ret

.globl av_http_set_path
av_http_set_path:
    mov [rip + req_path_p], rdi
    mov [rip + req_path_l], rsi
    mov qword ptr [rip + req_query_p], 0
    mov qword ptr [rip + req_query_l], 0
    # Split on '?' if present
    xor rcx, rcx
1:  cmp rcx, rsi
    jae 9f
    cmp byte ptr [rdi + rcx], '?'
    je 2f
    inc rcx
    jmp 1b
2:  mov [rip + req_path_l], rcx
    lea rax, [rdi + rcx + 1]
    mov [rip + req_query_p], rax
    mov rax, rsi
    sub rax, rcx
    dec rax
    mov [rip + req_query_l], rax
9:  ret

.globl av_http_set_body
av_http_set_body:
    mov [rip + req_body_p], rdi
    mov [rip + req_body_l], rsi
    ret

.globl av_http_clear_req_hdrs
av_http_clear_req_hdrs:
    mov qword ptr [rip + req_hdr_n], 0
    mov qword ptr [rip + av_http10], 0
    mov qword ptr [rip + av_req_asterisk], 0
    ret

.globl av_http_add_req_hdr
av_http_add_req_hdr:
    mov rax, [rip + req_hdr_n]
    cmp rax, MAX_HDRS
    jae 9f
    shl rax, 5
    lea r8, [rip + req_hdrs]
    add r8, rax
    mov [r8], rdi
    mov [r8 + 8], rsi
    mov [r8 + 16], rdx
    mov [r8 + 24], rcx
    inc qword ptr [rip + req_hdr_n]
9:  ret

# Response inspection helpers for HTTP/2 & HTTP/3 encoders:
.globl av_resp_status_get
av_resp_status_get:
    mov rax, [rip + resp_status]
    ret

.globl av_resp_ctype_get
av_resp_ctype_get:
    mov rax, [rip + resp_ctype]
    ret

.globl av_resp_hdrs_get
av_resp_hdrs_get:
    lea rax, [rip + resp_hdrs]
    mov rdx, [rip + resp_hdrs_len]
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
