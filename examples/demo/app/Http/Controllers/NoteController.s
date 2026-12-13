# app/Http/Controllers/NoteController.s
.include "asmvel.inc"

# POST /notes
controller NoteController_store
    sub rsp, 40
    validate "body:required|string|max:2000", 9f
    input "body"
    mov rdi, rax
    mov rsi, rdx
    call av_trim
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    call av_auth_id
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "INSERT INTO notes (user_id, body) VALUES (?, ?)"
    mov rsi, rsp
    mov edx, 2
    call av_db_run
    log_info "note created"
    flash "status", "Note saved."
    redirect_route "dashboard"
9:  add rsp, 40
    ret

# DELETE /notes/{id}: 404 if missing, 403 unless the NotePolicy allows it
controller NoteController_destroy
    push rbx
    push r12
    sub rsp, 24
    param "id"
    mov rbx, rax
    mov r12, rdx
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "SELECT 1 FROM notes WHERE id = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    test rax, rax
    jz 8f
    authorize "delete-note", rbx, r12, 9f
    cstr rdi, "DELETE FROM notes WHERE id = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_run
    flash "status", "Note deleted."
    redirect_route "dashboard"
    jmp 9f
8:  mov edi, 404
    call av_abort
9:  add rsp, 24
    pop r12
    pop rbx
    ret
