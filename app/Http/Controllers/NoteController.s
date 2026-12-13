# app/Http/Controllers/NoteController.s
.include "asmvel.inc"

# POST /notes
controller NoteController_store
    sub rsp, 40
    input "body"
    mov rdi, rax
    mov rsi, rdx
    call av_trim
    test rdx, rdx
    jz 1f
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
    jmp 2f
1:  flash "error", "A note cannot be empty."
2:  redirect_to "/dashboard"
    add rsp, 40
    ret

# DELETE /notes/{id}   (only the owner's notes)
controller NoteController_destroy
    sub rsp, 40
    param "id"
    mov [rsp], rax
    mov [rsp + 8], rdx
    call av_auth_id
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    cstr rdi, "DELETE FROM notes WHERE id = ? AND user_id = ?"
    mov rsi, rsp
    mov edx, 2
    call av_db_run
    test rdx, rdx
    jz 1f
    flash "status", "Note deleted."
    redirect_to "/dashboard"
    jmp 9f
1:  mov edi, 404
    call av_abort
9:  add rsp, 40
    ret
