# app/Http/Controllers/DashboardController.s
.include "asmvel.inc"

controller DashboardController_index
    push rbx
    push r12
    sub rsp, 24
    call av_auth_id
    mov rbx, rax
    mov r12, rdx
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "SELECT name FROM users WHERE id = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    view_with "user_name", rax, rdx
    view_collection_bind "notes", "SELECT id, body, created_at FROM notes WHERE user_id = ? ORDER BY id DESC", rbx, r12
    view "dashboard"
    add rsp, 24
    pop r12
    pop rbx
    ret
