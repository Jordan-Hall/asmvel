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

# GET /inertia-demo (official Inertia.js v1/v2 protocol demo)
controller_fn HomeController_inertia
    inertia_lit "Dashboard", "{\"user\":\"Alice\",\"role\":\"admin\"}"
end_fn

# PUT /inertia-demo (verifies 302 -> 303 See Other redirect conversion under X-Inertia)
controller_fn HomeController_inertia_update
    redirect_to "/inertia-demo"
end_fn
