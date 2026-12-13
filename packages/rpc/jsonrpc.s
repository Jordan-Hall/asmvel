# ============================================================================
#  jsonrpc.s - Full JSON-RPC 2.0 specification dispatcher
#              Supports {"jsonrpc":"2.0","method":"...","params":...,"id":...}
#              and standard error codes (-32700, -32600, -32601, -32602, -32603)
# ============================================================================
.include "asmvel.inc"

.weak __start_asmvel_rpc_methods
.weak __stop_asmvel_rpc_methods

.data
.balign 8
rpc_err_code:  .quad 0
rpc_err_msg:   .quad 0

.text

# av_rpc_error(rdi = code e.g. -32602, rsi = message C string)
.globl av_rpc_error
av_rpc_error:
    mov [rip + rpc_err_code], rdi
    mov [rip + rpc_err_msg], rsi
    ret

# Extract raw JSON value for key C string rdi in JSON object (rsi, rdx) -> (rax = ptr, rdx = len) or (0,0)
json_raw_field:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                      # key cstr
    mov r12, rsi                      # json ptr
    mov r13, rdx                      # json len
    call av_strlen
    mov r14, rax                      # key len
    lea r15, [r12 + r13]              # end
    mov rcx, r12
    xor r8d, r8d                      # brace/bracket depth (match keys only at depth == 1)
1:  cmp rcx, r15
    jae 8f
    movzx eax, byte ptr [rcx]
    cmp al, '{'
    je 101f
    cmp al, '['
    je 101f
    cmp al, '}'
    je 102f
    cmp al, ']'
    je 102f
    cmp al, '"'
    jne 11f
    # Inside string: if depth == 1, check if key matches; otherwise skip whole string
    cmp r8d, 1
    jne 105f
    lea rax, [rcx + 1]
    lea rdx, [rax + r14]
    cmp rdx, r15
    jae 8f
    cmp byte ptr [rdx], '"'
    jne 105f
    # Compare key bytes
    push rcx
    push rdx
    mov rdi, rax
    mov rsi, rbx
    mov rdx, r14
    call av_memeq
    pop rdx
    pop rcx
    test eax, eax
    jz 105f
    # Check ':' after closing quote
    lea rax, [rdx + 1]
2:  cmp rax, r15
    jae 8f
    movzx r9d, byte ptr [rax]
    cmp r9b, ' '
    je 21f
    cmp r9b, 9
    je 21f
    cmp r9b, 10
    je 21f
    cmp r9b, 13
    je 21f
    cmp r9b, ':'
    jne 105f
    lea rcx, [rax + 1]
    jmp 3f
21: inc rax
    jmp 2b
101: inc r8d
    inc rcx
    jmp 1b
102: dec r8d
    inc rcx
    jmp 1b
105: # skip entire JSON string starting at rcx ('"')
    inc rcx
106: cmp rcx, r15
    jae 8f
    movzx eax, byte ptr [rcx]
    cmp al, '\\'
    jne 107f
    add rcx, 2
    jmp 106b
107: inc rcx
    cmp al, '"'
    jne 106b
    jmp 1b
11: inc rcx
    jmp 1b
3:  # Skip whitespace before value
    cmp rcx, r15
    jae 8f
    movzx eax, byte ptr [rcx]
    cmp al, ' '
    je 31f
    cmp al, 9
    je 31f
    cmp al, 10
    je 31f
    cmp al, 13
    je 31f
    jmp 4f
31: inc rcx
    jmp 3b
4:  mov rax, rcx                      # value start
    movzx edx, byte ptr [rcx]
    cmp dl, '"'
    je .Lval_str
    cmp dl, '{'
    je .Lval_comp
    cmp dl, '['
    je .Lval_comp
    # primitive (number/bool/null)
41: cmp rcx, r15
    jae 5f
    movzx edx, byte ptr [rcx]
    cmp dl, ','
    je 5f
    cmp dl, '}'
    je 5f
    cmp dl, ']'
    je 5f
    cmp dl, ' '
    je 5f
    cmp dl, 9
    je 5f
    cmp dl, 10
    je 5f
    cmp dl, 13
    je 5f
    inc rcx
    jmp 41b
.Lval_str:
    inc rcx
42: cmp rcx, r15
    jae 8f
    movzx edx, byte ptr [rcx]
    cmp dl, '\\'
    jne 43f
    add rcx, 2
    jmp 42b
43: inc rcx
    cmp dl, '"'
    jne 42b
    jmp 5f
.Lval_comp:
    xor r8d, r8d                      # depth
    xor r9d, r9d                      # in_str
44: cmp rcx, r15
    jae 8f
    movzx edx, byte ptr [rcx]
    test r9d, r9d
    jz 45f
    cmp dl, '\\'
    jne 441f
    add rcx, 2
    jmp 44b
441: cmp dl, '"'
    jne 46f
    xor r9d, r9d
    jmp 46f
45: cmp dl, '"'
    jne 451f
    mov r9d, 1
    jmp 46f
451: cmp dl, '{'
    je 452f
    cmp dl, '['
    jne 453f
452: inc r8d
    jmp 46f
453: cmp dl, '}'
    je 454f
    cmp dl, ']'
    jne 46f
454: dec r8d
    jz 47f
46: inc rcx
    jmp 44b
47: inc rcx
5:  mov rdx, rcx
    sub rdx, rax
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Route handler: route "POST", "/rpc", av_jsonrpc_dispatch
.globl av_jsonrpc_dispatch
av_jsonrpc_dispatch:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 80                       # [0..15]=id raw, [16..31]=params raw, [32..55]=capture, [56..63]=method_p, [64..71]=method_l
    call av_json_header
    mov qword ptr [rip + rpc_err_code], 0
    mov qword ptr [rip + rpc_err_msg], 0
    call av_body
    mov r12, rax                      # body_p
    mov r13, rdx                      # body_l
    test r13, r13
    jz .Lrpc_parse_err
    # Extract id (default "null")
    cstr rdi, "id"
    mov rsi, r12
    mov rdx, r13
    call json_raw_field
    test rax, rax
    jnz 1f
    strlit rax, rdx, "null"
1:  mov [rsp], rax
    mov [rsp + 8], rdx
    # Validate jsonrpc == "2.0"
    cstr rdi, "jsonrpc"
    mov rsi, r12
    mov rdx, r13
    call json_raw_field
    test rax, rax
    jz .Lrpc_invalid_req
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "\"2.0\""
    call av_streq_cstr
    test eax, eax
    jz .Lrpc_invalid_req
    # Extract method (quoted string)
    cstr rdi, "method"
    mov rsi, r12
    mov rdx, r13
    call json_raw_field
    cmp rdx, 2
    jb .Lrpc_invalid_req
    cmp byte ptr [rax], '"'
    jne .Lrpc_invalid_req
    inc rax
    sub rdx, 2
    mov [rsp + 56], rax
    mov [rsp + 64], rdx
    # Extract optional params
    cstr rdi, "params"
    mov rsi, r12
    mov rdx, r13
    call json_raw_field
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    # Lookup method in asmvel_rpc_methods section
    lea rbx, [rip + __start_asmvel_rpc_methods]
    lea r14, [rip + __stop_asmvel_rpc_methods]
2:  cmp rbx, r14
    jae .Lrpc_not_found
    mov rdi, [rsp + 56]
    mov rsi, [rsp + 64]
    mov rdx, [rbx]
    call av_streq_cstr
    test eax, eax
    jnz 3f
    add rbx, 16
    jmp 2b
3:  # Capture handler JSON result so we can wrap cleanly or emit error
    lea rdi, [rsp + 32]
    call av_json_capture_begin
    mov rdi, [rsp + 16]
    mov rsi, [rsp + 24]
    call qword ptr [rbx + 8]
    lea rdi, [rsp + 32]
    call av_json_capture_end
    mov r14, rax                      # result JSON ptr
    mov r15, rdx                      # result JSON len
    cmp qword ptr [rip + rpc_err_code], 0
    jne .Lrpc_handler_err
    # Emit {"jsonrpc":"2.0","result":<captured>,"id":<id>}
    call av_json_begin_obj
    cstr rdi, "jsonrpc"
    call av_json_key
    strlit rdi, rsi, "2.0"
    call av_json_str
    cstr rdi, "result"
    call av_json_key
    test r15, r15
    jz 4f
    mov rdi, r14
    mov rsi, r15
    call av_json_raw
    jmp 5f
4:  call av_json_null
5:  cstr rdi, "id"
    call av_json_key
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call av_json_raw
    call av_json_end_obj
    jmp .Lrpc_done

.Lrpc_parse_err:
    strlit rax, rdx, "null"
    mov [rsp], rax
    mov [rsp + 8], rdx
    mov rdi, -32700
    cstr rsi, "Parse error"
    jmp .Lrpc_emit_err
.Lrpc_invalid_req:
    mov rdi, -32600
    cstr rsi, "Invalid Request"
    jmp .Lrpc_emit_err
.Lrpc_not_found:
    mov rdi, -32601
    cstr rsi, "Method not found"
    jmp .Lrpc_emit_err
.Lrpc_handler_err:
    mov rdi, [rip + rpc_err_code]
    mov rsi, [rip + rpc_err_msg]
.Lrpc_emit_err:
    mov r14, rdi
    mov r15, rsi
    call av_json_begin_obj
    cstr rdi, "jsonrpc"
    call av_json_key
    strlit rdi, rsi, "2.0"
    call av_json_str
    cstr rdi, "error"
    call av_json_key
    call av_json_begin_obj
    cstr rdi, "code"
    call av_json_key
    mov rdi, r14
    call av_json_int
    cstr rdi, "message"
    call av_json_key
    mov rdi, r15
    call av_strlen
    mov rdi, r15
    mov rsi, rax
    call av_json_str
    call av_json_end_obj
    cstr rdi, "id"
    call av_json_key
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call av_json_raw
    call av_json_end_obj
.Lrpc_done:
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
