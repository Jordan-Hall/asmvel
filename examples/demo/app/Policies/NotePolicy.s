# app/Policies/NotePolicy.s - who may do what with a note (Gate::define)
.include "asmvel.inc"

gate "delete-note", NotePolicy_delete

# eax = 1 if user (rdi,rsi) owns note (rdx,rcx)
NotePolicy_delete:
    push rbx
    sub rsp, 32
    mov [rsp], rdx
    mov [rsp + 8], rcx
    mov [rsp + 16], rdi
    mov [rsp + 24], rsi
    cstr rdi, "SELECT 1 FROM notes WHERE id = ? AND user_id = ?"
    mov rsi, rsp
    mov edx, 2
    call av_db_value
    xor ebx, ebx
    test rax, rax
    setnz bl
    mov eax, ebx
    add rsp, 32
    pop rbx
    ret
