# app/Http/Controllers/ApiController.s
.include "asmvel.inc"

controller ApiController_health
    sub rsp, 8
    json_literal "{\"status\":\"ok\",\"framework\":\"asmvel\"}"
    add rsp, 8
    ret

# POST /api/tokens  {email, password} -> {token}
controller ApiController_token
    push rbx
    push r12
    push r13
    input "email"
    mov rbx, rax
    mov r12, rdx
    input "password"
    mov rcx, rdx
    mov rdx, rax
    mov rdi, rbx
    mov rsi, r12
    call av_auth_validate
    test rax, rax
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_auth_issue_token
    mov rbx, rax
    mov r12, rdx
    mov edi, 201
    call av_status
    call av_json_header
    call av_json_begin_obj
    cstr rdi, "token"
    call av_json_key
    mov rdi, rbx
    mov rsi, r12
    call av_json_str
    cstr rdi, "token_type"
    call av_json_key
    strlit rdi, rsi, "Bearer"
    call av_json_str
    call av_json_end_obj
    jmp 9f
1:  mov edi, 422
    call av_status
    json_literal "{\"message\":\"The provided credentials are incorrect.\"}"
9:  pop r13
    pop r12
    pop rbx
    ret

# GET /api/user  (auth:token)
controller ApiController_user
    sub rsp, 24
    call av_auth_id
    mov [rsp], rax
    mov [rsp + 8], rdx
    call av_json_header
    cstr rdi, "SELECT id, name, email, created_at FROM users WHERE id = ?"
    mov rsi, rsp
    mov edx, 1
    mov ecx, 1
    xor r8d, r8d
    call av_db_json
    add rsp, 24
    ret
