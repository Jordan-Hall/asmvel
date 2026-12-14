# ============================================================================
#  router.s - route matching, the middleware pipeline, static files, route:list
# ============================================================================
.include "asmvel.inc"

.equ MAX_PIPE, 64

.weak __start_asmvel_routes
.weak __stop_asmvel_routes
.weak __start_asmvel_global_mw
.weak __stop_asmvel_global_mw
.weak av_otel_start_request_trace
.weak av_otel_end_request_trace

.bss
.balign 16
pipe_list: .skip MAX_PIPE * 8
allow_buf: .skip 128

.data
.balign 8
pipe_n:     .quad 0
pipe_i:     .quad 0
path_found: .quad 0
allow_len:  .quad 0
.globl av_current_route
av_current_route: .quad 0

.text

on_request_reset router_reset
router_reset:
    xor eax, eax
    mov [rip + pipe_n], rax
    mov [rip + pipe_i], rax
    mov [rip + path_found], rax
    mov [rip + allow_len], rax
    mov [rip + av_current_route], rax
    ret

# Append method C string rdi to allow_buf if not already present (comma-separated)
allow_add:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    call av_strlen
    mov r12, rax
    mov r13, [rip + allow_len]
    # check if already in allow_buf
    test r13, r13
    jz 1f
    lea rdi, [rip + allow_buf]
    mov rsi, r13
    mov rdx, rbx
    mov rcx, r12
    call av_find
    test rax, rax
    jns 9f
1:  lea rax, [r13 + r12 + 3]
    cmp rax, 127
    jae 9f
    lea rdi, [rip + allow_buf]
    add rdi, r13
    test r13, r13
    jz 2f
    mov byte ptr [rdi], ','
    mov byte ptr [rdi + 1], ' '
    add rdi, 2
    add r13, 2
2:  mov rsi, rbx
    mov rcx, r12
    rep movsb
    add r13, r12
    mov byte ptr [rdi], 0
    mov [rip + allow_len], r13
9:  pop r13
    pop r12
    pop rbx
    ret

# Collect all allowed HTTP methods for path (rdi, rsi) into allow_buf (plus HEAD if GET, plus OPTIONS)
collect_allowed_methods:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov qword ptr [rip + allow_len], 0
    cmp r13, 1
    jbe 0f
    cmp byte ptr [r12 + r13 - 1], '/'
    jne 0f
    dec r13
0:  lea rbx, [rip + __start_asmvel_routes]
    lea r14, [rip + __stop_asmvel_routes]
1:  cmp rbx, r14
    jae 3f
    call av_params_clear
    mov rdi, [rbx + ROUTE_PATH]
    mov rsi, r12
    mov rdx, r13
    call match_pattern
    test eax, eax
    jz 2f
    mov rdi, [rbx + ROUTE_METHOD]
    call allow_add
    mov rdi, [rbx + ROUTE_METHOD]
    cstr rsi, "GET"
    call strcmp@PLT
    test eax, eax
    jnz 2f
    cstr rdi, "HEAD"
    call allow_add
2:  add rbx, ROUTE_SIZE
    jmp 1b
3:  cmp qword ptr [rip + allow_len], 0
    je 4f
    cstr rdi, "OPTIONS"
    call allow_add
4:  call av_params_clear
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
# rax = 1 if pattern (C string rdi) matches path (rsi,rdx); captures params
match_pattern:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                      # pattern cursor
    mov r12, rsi                      # path cursor
    lea r13, [rsi + rdx]              # path end
1:  movzx eax, byte ptr [rbx]
    test al, al
    jz 7f
    cmp al, '{'
    jne 5f
    lea r14, [rbx + 1]                # name start
    mov rcx, r14
2:  cmp byte ptr [rcx], 0
    je 8f
    cmp byte ptr [rcx], '}'
    je 3f
    inc rcx
    jmp 2b
3:  lea rbx, [rcx + 1]
    mov r15, rcx
    sub r15, r14                      # name len
    mov rcx, r12                      # value start
4:  cmp r12, r13
    jae 41f
    cmp byte ptr [r12], '/'
    je 41f
    inc r12
    jmp 4b
41: cmp r12, rcx
    je 8f
    mov rdi, r14
    mov rsi, r15
    mov rdx, rcx
    mov rcx, r12
    sub rcx, rdx
    call av_param_set
    jmp 1b
5:  cmp r12, r13
    jae 8f
    cmp al, [r12]
    jne 8f
    inc rbx
    inc r12
    jmp 1b
7:  cmp r12, r13
    jne 8f
    mov eax, 1
    jmp 9f
8:  xor eax, eax
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = matching route entry or 0   <- av_route_match(rdi,rsi = method, rdx,rcx = path)
.globl av_route_match
av_route_match:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 8
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    mov qword ptr [rip + path_found], 0
    # strip one trailing slash (except root)
    cmp r15, 1
    jbe 1f
    cmp byte ptr [r14 + r15 - 1], '/'
    jne 1f
    dec r15
1:  lea rbx, [rip + __start_asmvel_routes]
    lea rbp, [rip + __stop_asmvel_routes]
2:  cmp rbx, rbp
    jae 8f
    call av_params_clear
    mov rdi, [rbx + ROUTE_PATH]
    mov rsi, r14
    mov rdx, r15
    call match_pattern
    test eax, eax
    jz 5f
    mov qword ptr [rip + path_found], 1
    mov rdi, r12
    mov rsi, r13
    mov rdx, [rbx + ROUTE_METHOD]
    call av_streq_cstr
    test eax, eax
    jnz 7f
    cmp qword ptr [rip + av_head_request], 0
    je 5f
    mov rdi, [rbx + ROUTE_METHOD]
    call av_strlen
    mov rsi, rax
    mov rdi, [rbx + ROUTE_METHOD]
    cstr rdx, "GET"
    call av_streq_cstr
    test eax, eax
    jnz 7f
5:  add rbx, ROUTE_SIZE
    jmp 2b
7:  mov rax, rbx
    jmp 9f
8:  call av_params_clear
    xor eax, eax
9:  add rsp, 8
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Call the next stage of the pipeline. Middleware receives rdi = av_next.
.globl av_next
av_next:
    mov rax, [rip + pipe_i]
    cmp rax, [rip + pipe_n]
    jae 1f
    lea rcx, [rax + 1]
    mov [rip + pipe_i], rcx
    lea rcx, [rip + pipe_list]
    mov rax, [rcx + rax*8]
    sub rsp, 8
    lea rdi, [rip + av_next]
    call rax
    add rsp, 8
1:  ret

pipe_push:
    mov rax, [rip + pipe_n]
    cmp rax, MAX_PIPE
    jae 1f
    lea rcx, [rip + pipe_list]
    mov [rcx + rax*8], rdi
    inc rax
    mov [rip + pipe_n], rax
1:  ret

# Route the current request and run global middleware + route middleware + action
.globl av_dispatch_request
av_dispatch_request:
    push rbx
    push r12
    push r13
    # form method spoofing: POST with _method=PUT|PATCH|DELETE
    call av_method
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "POST"
    call av_streq_cstr
    test eax, eax
    jz 2f
    cstr rdi, "_method"
    call av_input
    test rax, rax
    jz 2f
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "PUT"
    call av_streq_cstr
    test eax, eax
    jnz 1f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "PATCH"
    call av_streq_cstr
    test eax, eax
    jnz 1f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "DELETE"
    call av_streq_cstr
    test eax, eax
    jz 2f
1:  mov rdi, rbx
    mov rsi, r12
    call av_set_method
2:  call av_method
    mov rbx, rax
    mov r12, rdx
    call av_path
    mov rdi, rbx
    mov rsi, r12
    mov rcx, rdx
    mov rdx, rax
    call av_route_match
    mov r13, rax
    mov [rip + av_current_route], rax
    # build the pipeline
    mov qword ptr [rip + pipe_n], 0
    mov qword ptr [rip + pipe_i], 0
    lea rbx, [rip + __start_asmvel_global_mw]
    lea r12, [rip + __stop_asmvel_global_mw]
3:  cmp rbx, r12
    jae 4f
    mov rdi, [rbx]
    call pipe_push
    add rbx, 8
    jmp 3b
4:  test r13, r13
    jz 6f
    mov rbx, [r13 + ROUTE_MW]
5:  mov rdi, [rbx]
    test rdi, rdi
    jz 51f
    call pipe_push
    add rbx, 8
    jmp 5b
51: mov rdi, [r13 + ROUTE_HANDLER]
    call pipe_push
    jmp 7f
6:  lea rdi, [rip + route_fallback]
    call pipe_push
7:  lea rax, [rip + av_otel_start_request_trace]
    test rax, rax
    jz 70f
    call rax
70: call av_next
    lea rax, [rip + av_otel_end_request_trace]
    test rax, rax
    jz 71f
    call rax
71: pop r13
    pop r12
    pop rbx
    ret

# No route matched: OPTIONS *, OPTIONS <path>, 405+Allow, static file (with ETag/304/Range), or 404
route_fallback:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                       # [0] file_ptr, [8] file_len, [16] range_start, [24] range_end
    # RFC 9110 §9.3.7: OPTIONS * HTTP/1.1 -> 200 OK + Allow
    cmp qword ptr [rip + av_req_asterisk], 0
    je .Lrf_not_star
    call av_method
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "OPTIONS"
    call av_streq_cstr
    test eax, eax
    jz 8f
    mov edi, 200
    call av_status
    cstr rdi, "Allow"
    strlit rsi, rdx, "GET, HEAD, POST, PUT, PATCH, DELETE, OPTIONS"
    call av_add_header
    jmp 9f
.Lrf_not_star:
    cmp qword ptr [rip + path_found], 0
    je 1f
    # Collect Allow header for this path
    call av_path
    mov rdi, rax
    mov rsi, rdx
    call collect_allowed_methods
    # Non-CORS OPTIONS on a valid route -> 204 No Content + Allow (RFC 9110 §9.3.7)
    call av_method
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "OPTIONS"
    call av_streq_cstr
    test eax, eax
    jz .Lrf_405
    mov edi, 204
    call av_status
    cstr rdi, "Allow"
    lea rsi, [rip + allow_buf]
    mov rdx, [rip + allow_len]
    call av_add_header
    jmp 9f
.Lrf_405:
    mov edi, 405
    call av_abort
    cmp qword ptr [rip + allow_len], 0
    je 9f
    cstr rdi, "Allow"
    lea rsi, [rip + allow_buf]
    mov rdx, [rip + allow_len]
    call av_add_header
    jmp 9f
1:  call av_method
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "TRACE"
    call av_streq_cstr
    test eax, eax
    jnz .Lrf_405
    call av_method
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "CONNECT"
    call av_streq_cstr
    test eax, eax
    jz 11f
    mov edi, 501
    call av_abort
    jmp 9f
11: call av_method
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "GET"
    call av_streq_cstr
    test eax, eax
    jnz 2f
    cmp qword ptr [rip + av_head_request], 0
    je 8f
2:  call av_serve_static
    jmp 9f
8:  mov edi, 404
    call av_abort
9:  add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# append C string rdi to the builder padded with spaces to width rsi
sb_pad:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    call av_strlen
    mov r13, rax
    mov rdi, rbx
    call av_sb_cstr
1:  cmp r13, r12
    jae 2f
    mov dil, ' '
    call av_sb_char
    inc r13
    jmp 1b
2:  mov dil, ' '
    call av_sb_char
    pop r13
    pop r12
    pop rbx
    ret

# `app route:list`
.globl av_route_list
av_route_list:
    push rbx
    push r12
    push r13
    call av_sb_reset
    cstr rdi, "METHOD"
    mov esi, 7
    call sb_pad
    cstr rdi, "URI"
    mov esi, 28
    call sb_pad
    cstr rdi, "NAME"
    mov esi, 18
    call sb_pad
    cstr rdi, "ACTION\n"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_print_cstr
    lea rbx, [rip + __start_asmvel_routes]
    lea r12, [rip + __stop_asmvel_routes]
1:  cmp rbx, r12
    jae 9f
    call av_sb_reset
    mov rdi, [rbx + ROUTE_METHOD]
    mov esi, 7
    call sb_pad
    mov rdi, [rbx + ROUTE_PATH]
    mov esi, 28
    call sb_pad
    mov rdi, [rbx + ROUTE_NAME]
    mov esi, 18
    call sb_pad
    mov rdi, [rbx + ROUTE_ACTION]
    call av_sb_cstr
    mov r13, [rbx + ROUTE_MW]
    cmp qword ptr [r13], 0
    je 3f
    cstr rdi, "  ["
    call av_sb_cstr
    xor r13d, r13d
    mov rax, [rbx + ROUTE_MW]
2:  cmp qword ptr [rax + r13*8], 0
    je 21f
    inc r13
    jmp 2b
21: mov rdi, r13
    call av_sb_int
    cstr rdi, " middleware]"
    call av_sb_cstr
3:  mov dil, 10
    call av_sb_char
    call av_sb_finish
    mov rdi, rax
    call av_print_cstr
    add rbx, ROUTE_SIZE
    jmp 1b
9:  pop r13
    pop r12
    pop rbx
    ret

# ------------------------------------------------------------ route() ----
# av_route_url(rdi,rsi = route name, rdx = params {p,l}[], rcx = count)
# -> (rax,rdx) = the path with each {placeholder} replaced, URL-encoded, in
# order. Parameters left over become the query string (?a&b), as in Laravel.
.globl av_route_url
av_route_url:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 8
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    lea rbx, [rip + __start_asmvel_routes]
1:  lea rax, [rip + __stop_asmvel_routes]
    cmp rbx, rax
    jae .Lru_missing
    mov rdx, [rbx + ROUTE_NAME]
    test rdx, rdx
    jz 2f
    cmp byte ptr [rdx], 0
    je 2f
    mov rdi, r12
    mov rsi, r13
    call av_streq_cstr
    test eax, eax
    jnz 3f
2:  add rbx, ROUTE_SIZE
    jmp 1b
3:  call av_sb_reset
    mov rbx, [rbx + ROUTE_PATH]
    xor ebp, ebp                      # next parameter
4:  movzx eax, byte ptr [rbx]
    test al, al
    jz 7f
    cmp al, '{'
    je 5f
    mov dil, al
    call av_sb_char
    inc rbx
    jmp 4b
5:  inc rbx                           # skip to after '}'
    movzx eax, byte ptr [rbx]
    test al, al
    jz 7f
    cmp al, '}'
    jne 5b
    inc rbx
    cmp rbp, r15
    jae .Lru_param
    mov rax, rbp
    shl rax, 4
    mov rdi, [r14 + rax]
    mov rsi, [r14 + rax + 8]
    inc rbp
    test rdi, rdi
    jz .Lru_param
    call av_sb_urlencode
    jmp 4b
7:  cmp rbp, r15                      # extras -> query string
    jae 8f
    mov dil, '?'
71: mov rax, rbp
    shl rax, 4
    mov rcx, [r14 + rax]
    test rcx, rcx
    jz 72f
    call av_sb_char
    mov rax, rbp
    shl rax, 4
    mov rdi, [r14 + rax]
    mov rsi, [r14 + rax + 8]
    call av_sb_urlencode
    mov dil, '&'
72: inc rbp
    cmp rbp, r15
    jb 71b
8:  call av_sb_finish
    add rsp, 8
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.Lru_param:
    call av_sb_reset
    cstr rdi, "Missing required parameter for [Route: "
    call av_sb_cstr
    mov rdi, r12
    mov rsi, r13
    call av_sb_mem
    cstr rdi, "]."
    jmp 9f
.Lru_missing:
    call av_sb_reset
    cstr rdi, "Route ["
    call av_sb_cstr
    mov rdi, r12
    mov rsi, r13
    call av_sb_mem
    cstr rdi, "] not defined."
9:  call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    jmp av_panic
