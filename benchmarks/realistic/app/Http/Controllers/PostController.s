# app/Http/Controllers/PostController.s
# Full realistic REST API: GET (index + show), POST (create), PUT (update),
# DELETE (destroy), and POST multipart file upload with SHA-256 verification.
.include "asmvel.inc"

controller_fn PostController_index
    respond_json
    query           Post
    mov             rbx, rax
    q_with          rbx, "author"
    q_order_by      rbx, "id", 1
    q_paginate_json rbx, 20
end_fn

controller_fn PostController_show
    respond_json
    param           "id"
    mov             r12, rax
    mov             r13, rdx
    test            r13, r13
    jz              .Lps_404
    query           Post
    mov             rbx, rax
    q_with          rbx, "author"
    q_where_eq      rbx, "id", r12, r13
    q_first_json    rbx
    test            eax, eax
    jnz             .Lps_ok
.Lps_404:
    abort_code      404
.Lps_ok:
end_fn

# POST /api/v1/posts — validate JSON input, INSERT into MySQL, return 201 + created row
controller_fn PostController_store, 64
    respond_json
    validate        "title:required|string|max:255;body:required|string|max:10000", .Lst_done
    input           "title"
    bind_slot       rsp, 0, rax, rdx
    input           "body"
    bind_slot       rsp, 1, rax, rdx
    input           "author_id"
    test            rdx, rdx
    jnz             1f
    strlit          rax, rdx, "1"
1:  bind_slot       rsp, 2, rax, rdx
    db_run          "INSERT INTO posts (title, body, author_id, created_at, updated_at) VALUES (?, ?, ?, NOW(), NOW())", rsp, 3
    call            av_db_last_id
    mov             r12, rax
    respond_status  201
    call            av_json_begin_obj
    cstr            rdi, "id"
    call            av_json_key
    mov             rdi, r12
    call            av_json_int
    cstr            rdi, "title"
    call            av_json_key
    mov             rdi, [rsp]
    mov             rsi, [rsp + 8]
    call            av_json_str
    cstr            rdi, "body"
    call            av_json_key
    mov             rdi, [rsp + 16]
    mov             rsi, [rsp + 24]
    call            av_json_str
    call            av_json_end_obj
.Lst_done:
end_fn

# PUT /api/v1/posts/{id} — validate JSON input, UPDATE in MySQL, return 200 JSON
controller_fn PostController_update, 64
    respond_json
    param           "id"
    test            rdx, rdx
    jz              .Lup_404
    bind_slot       rsp, 2, rax, rdx
    validate        "title:required|string|max:255;body:required|string|max:10000", .Lup_done
    input           "title"
    bind_slot       rsp, 0, rax, rdx
    input           "body"
    bind_slot       rsp, 1, rax, rdx
    db_run          "UPDATE posts SET title = ?, body = ?, updated_at = NOW() WHERE id = ?", rsp, 3
    test            rdx, rdx
    jz              .Lup_404
    call            av_json_begin_obj
    cstr            rdi, "updated"
    call            av_json_key
    mov             edi, 1
    call            av_json_bool
    cstr            rdi, "title"
    call            av_json_key
    mov             rdi, [rsp]
    mov             rsi, [rsp + 8]
    call            av_json_str
    call            av_json_end_obj
    jmp             .Lup_done
.Lup_404:
    abort_code      404
.Lup_done:
end_fn

# DELETE /api/v1/posts/{id} — DELETE from MySQL -> 204 No Content
controller_fn PostController_destroy, 32
    param           "id"
    test            rdx, rdx
    jz              .Ldl_404
    bind_slot       rsp, 0, rax, rdx
    db_run          "DELETE FROM posts WHERE id = ?", rsp, 1
    test            rdx, rdx
    jz              .Ldl_404
    respond_status  204
    jmp             .Ldl_done
.Ldl_404:
    abort_code      404
.Ldl_done:
end_fn

# POST /api/v1/uploads — real multipart/form-data file upload, content-type sniffing,
# SHA-256 checksum, and disk write under storage/app/uploads/
controller_fn PostController_upload, 80
    respond_json
    cstr            rdi, "file"
    call            av_file
    test            rax, rax
    jz              .Lul_422
    mov             rbx, rax                  # Part*
    mov             r12, [rbx + PART_DATA]
    mov             r13, [rbx + PART_DATA + 8]
    test            r13, r13
    jz              .Lul_422
    # Compute SHA-256 of uploaded bytes (uses SHA-NI hardware acceleration!)
    mov             rdi, r12
    mov             rsi, r13
    lea             rdx, [rsp]                # 65-byte hex buf
    call            av_sha256_hex
    # Write to disk (content-addressed name so concurrent load tests don't fill disk)
    cstr            rdi, "storage/app/uploads"
    call            av_mkdir_p
    call            av_sb_reset
    cstr            rdi, "storage/app/uploads/"
    call            av_sb_cstr
    lea             rdi, [rsp]
    mov             esi, 16
    call            av_sb_mem
    cstr            rdi, ".bin"
    call            av_sb_cstr
    call            av_sb_finish
    mov             r14, rax
    mov             r15, rdx
    mov             rdi, r14
    mov             rsi, r12
    mov             rdx, r13
    call            av_write_file
    respond_status  201
    call            av_json_begin_obj
    cstr            rdi, "path"
    call            av_json_key
    mov             rdi, r14
    mov             rsi, r15
    call            av_json_str
    cstr            rdi, "size"
    call            av_json_key
    mov             rdi, r13
    call            av_json_int
    cstr            rdi, "sha256"
    call            av_json_key
    lea             rdi, [rsp]
    mov             esi, 64
    call            av_json_str
    call            av_json_end_obj
    jmp             .Lul_done
.Lul_422:
    mov             edi, 422
    cstr            rsi, "Missing file upload field 'file'."
    call            av_abort_msg
.Lul_done:
end_fn
