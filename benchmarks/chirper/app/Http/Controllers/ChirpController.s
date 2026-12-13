# app/Http/Controllers/ChirpController.s
# 1:1 match to laravel-framework-benchmarking-2026 (Laravel Go & Laravel Rust):
#   GET /api/v1/chirps         -> Chirp::with('author')->latest('id')->paginate(50)
#   GET /api/v1/chirps/{chirp} -> Chirp::with('author')->findOrFail($chirp)
.include "asmvel.inc"

controller_fn ChirpController_index
    respond_json
    query           Chirp
    mov             rbx, rax
    q_with          rbx, "author"
    q_order_by      rbx, "id", 1
    q_paginate_json rbx, 50
end_fn

controller_fn ChirpController_show
    respond_json
    param           "chirp"
    mov             r12, rax
    mov             r13, rdx
    test            r13, r13
    jz              .Lnot_found
    query           Chirp
    mov             rbx, rax
    q_with          rbx, "author"
    q_where_eq      rbx, "id", r12, r13
    q_first_json    rbx
    test            eax, eax
    jnz             .Ldone
.Lnot_found:
    abort_code      404
.Ldone:
end_fn
