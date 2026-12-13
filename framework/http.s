# ============================================================================
#  http.s - HTTP/1.1 request parsing, input accessors, response building
# ============================================================================
.include "asmvel.inc"

.equ HDR_CAP,   32768
.equ BODY_MAX,  1048576
.equ REQ_CAP,   HDR_CAP + BODY_MAX
.equ MAX_HDRS,  64
.equ MAX_PARAMS, 8
.equ RH_CAP,    8192

.bss
.balign 16
req_buf:     .skip REQ_CAP + 16
req_hdrs:    .skip MAX_HDRS * 32
req_params:  .skip MAX_PARAMS * 32
resp_hdrs:   .skip RH_CAP
head_buf:    .skip RH_CAP + 512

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
.globl av_head_request
av_head_request: .quad 0
resp_status:   .quad 200
resp_ctype:    .quad default_ctype
resp_hdrs_len: .quad 0

.section .rodata
default_ctype: .asciz "text/html; charset=utf-8"
json_ctype:    .asciz "application/json"
crlf4:         .ascii "\r\n\r\n"

.balign 8
reasons:
    .quad 200, r200, 201, r201, 204, r204, 301, r301, 302, r302, 303, r303
    .quad 304, r304, 400, r400, 401, r401, 403, r403, 404, r404, 405, r405
    .quad 408, r408, 411, r411, 413, r413, 419, r419, 422, r422, 429, r429
    .quad 431, r431, 500, r500, 501, r501, 503, r503, 505, r505, 0, rxxx
r200: .asciz "OK"
r201: .asciz "Created"
r204: .asciz "No Content"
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
r411: .asciz "Length Required"
r413: .asciz "Content Too Large"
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
# rax = 0 ok, >0 = HTTP error status to send, -1 = drop connection
# av_request_read(rdi = fd)
.globl av_request_read
av_request_read:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    xor r12d, r12d                    # bytes read
1:  cmp r12, HDR_CAP
    jae .Lerr431
    mov eax, SYS_read
    mov rdi, rbx
    lea rsi, [rip + req_buf]
    add rsi, r12
    mov rdx, REQ_CAP
    sub rdx, r12
    syscall
    cmp rax, -4
    je 1b
    test rax, rax
    jle .Ldrop
    add r12, rax
    lea rdi, [rip + req_buf]
    mov rsi, r12
    cmp rsi, HDR_CAP
    jbe 2f
    mov rsi, HDR_CAP
2:  lea rdx, [rip + crlf4]
    mov ecx, 4
    call av_find
    test rax, rax
    js 1b
    lea r13, [rax + 4]                # header end offset
    mov [rip + req_len], r12

    # ---- request line
    lea r14, [rip + req_buf]          # cursor
    lea r15, [r14 + r13]              # end of headers
    mov [rip + req_method_p], r14
    mov rcx, r14
3:  cmp rcx, r15
    jae .Lerr400
    cmp byte ptr [rcx], ' '
    je 4f
    inc rcx
    jmp 3b
4:  mov rax, rcx
    sub rax, r14
    jz .Lerr400
    mov [rip + req_method_l], rax
    lea r14, [rcx + 1]                # target start
    cmp byte ptr [r14], '/'
    jne .Lerr400
    mov [rip + req_path_p], r14
    mov qword ptr [rip + req_query_p], 0
    mov qword ptr [rip + req_query_l], 0
    mov rcx, r14
5:  cmp rcx, r15
    jae .Lerr400
    movzx eax, byte ptr [rcx]
    cmp al, ' '
    je 6f
    cmp al, '?'
    jne 51f
    cmp qword ptr [rip + req_query_p], 0
    jne 51f
    mov rdx, rcx
    sub rdx, r14
    mov [rip + req_path_l], rdx
    lea rdx, [rcx + 1]
    mov [rip + req_query_p], rdx
51: cmp al, 32
    jb .Lerr400
    inc rcx
    jmp 5b
6:  cmp qword ptr [rip + req_query_p], 0
    jne 61f
    mov rdx, rcx
    sub rdx, r14
    mov [rip + req_path_l], rdx
    jmp 62f
61: mov rdx, rcx
    sub rdx, [rip + req_query_p]
    mov [rip + req_query_l], rdx
62: lea r14, [rcx + 1]                # version
    mov rdi, r14
    mov rsi, r15
    sub rsi, r14
    cstr rdx, "HTTP/1."
    call av_starts_with
    test eax, eax
    jz .Lerr505
    mov rcx, r14
7:  cmp rcx, r15
    jae .Lerr400
    cmp byte ptr [rcx], 10
    je 8f
    inc rcx
    jmp 7b
8:  lea r14, [rcx + 1]                # first header line

    # ---- headers
    mov qword ptr [rip + req_hdr_n], 0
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
    mov rcx, r14                      # find ':'
12: cmp rcx, r9
    jae .Lerr400
    cmp byte ptr [rcx], ':'
    je 13f
    inc rcx
    jmp 12b
13: mov rax, [rip + req_hdr_n]
    cmp rax, MAX_HDRS
    jae .Lerr431
    shl rax, 5
    lea r10, [rip + req_hdrs]
    add r10, rax
    push r8
    push r9
    push r10
    push rcx
    mov rdi, r14
    mov rsi, rcx
    sub rsi, r14
    call av_trim
    mov r10, [rsp + 8]
    mov [r10], rax
    mov [r10 + 8], rdx
    mov rcx, [rsp]
    mov r9, [rsp + 16]
    lea rdi, [rcx + 1]
    mov rsi, r9
    sub rsi, rdi
    call av_trim
    mov r10, [rsp + 8]
    mov [r10 + 16], rax
    mov [r10 + 24], rdx
    pop rcx
    pop r10
    pop r9
    pop r8
    inc qword ptr [rip + req_hdr_n]
    lea r14, [r8 + 1]
    jmp .Lhdr_line

.Lhdrs_done:
    # ---- body
    mov qword ptr [rip + req_body_l], 0
    lea rax, [rip + req_buf]
    add rax, r13
    mov [rip + req_body_p], rax
    cstr rdi, "Transfer-Encoding"
    call av_header
    test rax, rax
    jnz .Lerr411
    cstr rdi, "Content-Length"
    call av_header
    test rax, rax
    jz .Lok
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test edx, edx
    jz .Lerr400
    test rax, rax
    js .Lerr400
    cmp rax, BODY_MAX
    ja .Lerr413
    mov [rip + req_body_l], rax
    lea r14, [r13 + rax]              # total bytes needed
14: cmp r12, r14
    jae .Lok
    mov eax, SYS_read
    mov rdi, rbx
    lea rsi, [rip + req_buf]
    add rsi, r12
    mov rdx, r14
    sub rdx, r12
    syscall
    cmp rax, -4
    je 14b
    test rax, rax
    jle .Ldrop
    add r12, rax
    jmp 14b

.Lok:
    # HEAD is served like GET without a body
    lea rdi, [rip + req_method_p]
    mov rdi, [rdi]
    mov rsi, [rip + req_method_l]
    cstr rdx, "HEAD"
    call av_streq_cstr
    mov [rip + av_head_request], rax
    xor eax, eax
    jmp .Lret
.Lerr400: mov eax, 400
    jmp .Lret
.Lerr411: mov eax, 411
    jmp .Lret
.Lerr413: mov eax, 413
    jmp .Lret
.Lerr431: mov eax, 431
    jmp .Lret
.Lerr505: mov eax, 505
    jmp .Lret
.Ldrop:
    mov rax, -1
.Lret:
    pop r15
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
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov rbx, rdi
    call av_status
    call av_out_reset
    mov rdi, rbx
    call av_reason
    mov r12, rax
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
    cstr rdi, "<!doctype html><title>"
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

# Serialize the response and write it to fd rdi
.globl av_send
av_send:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    lea r12, [rip + head_buf]         # cursor
    mov r13, r12
    # status line
    mov rdi, r12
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
    cstr rsi, "\r\nServer: Asmvel\r\nConnection: close\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: SAMEORIGIN\r\nReferrer-Policy: strict-origin-when-cross-origin\r\n"
    call head_cstr
    mov rax, [rip + resp_status]
    cmp rax, 204
    je 2f
    cmp rax, 304
    je 2f
    cstr rsi, "Content-Type: "
    call head_cstr
    mov rsi, [rip + resp_ctype]
    call head_cstr
    cstr rsi, "\r\nContent-Length: "
    call head_cstr
    mov rdi, [rip + av_out_len]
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
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    sub rdx, r13
    call av_write_all
    cmp qword ptr [rip + av_head_request], 0
    jne 9f
    mov rax, [rip + resp_status]
    cmp rax, 204
    je 9f
    cmp rax, 304
    je 9f
    mov rdi, rbx
    lea rsi, [rip + av_out_buf]
    mov rdx, [rip + av_out_len]
    call av_write_all
9:  pop r15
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
