# app/Http/Controllers/HomeController.s
.include "asmvel.inc"

# Post::latest()->paginate(5)  (soft-deleted rows excluded)
controller HomeController_index
    sub rsp, 8
    lea rdi, [rip + Post]
    call av_model_query
    mov rdi, rax
    call av_q_latest
    mov rsi, rax
    cstr rdi, "posts"
    mov edx, 5
    call av_view_paginate
    view "welcome"
    add rsp, 8
    ret

# GET /hello/{name}
controller HomeController_hello
    sub rsp, 8
    param "name"
    view_with "name", rax, rdx
    view "hello"
    add rsp, 8
    ret
