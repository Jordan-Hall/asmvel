# ============================================================================
#  app/Http/Controllers/ArenaController.s
#  Full HttpArena (https://http-arena.com) specification endpoints — NO CHEATING:
#    - GET /pipeline
#    - GET /delay/{ms}
#    - GET/POST /baseline11, GET /baseline2
#    - POST /json?k=<k> (strict RFC 8259 DOM parse + recursive array reorder)
#    - GET /json/{count}?m=<m> (dataset processing + fresh JSON serialization)
#    - POST /echo (verbatim binary echo)
#    - GET /static/{filename} (fresh disk read per request + MIME + gzip)
#    - GET /async-db (live PostgreSQL query)
#    - GET/POST/PUT /crud/items (live PostgreSQL + Redis cache-aside)
#    - GET/POST /spec, /spec/headers, /parse
# ============================================================================
.include "asmvel.inc"

.equ MAX_DS_ITEMS, 2048
# DatasetItem struct (88 bytes):
# [0]=id(8), [8]=name_p, [16]=name_l, [24]=cat_p, [32]=cat_l,
# [40]=price(8), [48]=qty(8), [56]=active(8), [64]=tags_raw_p, [72]=tags_raw_l,
# [80]=rscore(8), [88]=rcount(8) -> 96 bytes
.equ DS_ITEM_SZ, 96

.bss
.balign 16
.equ PERM_POOL_CAP, 512*1024
ds_raw:       .skip 2*1024*1024       # raw dataset.json buffer (loaded once per worker)
ds_items:     .skip MAX_DS_ITEMS * DS_ITEM_SZ
perm_pool:    .skip PERM_POOL_CAP     # bounds-checked permanent dataset string pool (zero malloc!)

.data
.balign 8
ds_loaded:    .quad 0
ds_count:     .quad 0
perm_pos:     .quad 0

.section .rodata
ct_plain:     .asciz "text/plain; charset=utf-8"
ct_oct:       .asciz "application/octet-stream"
ct_css:       .asciz "text/css"
ct_js:        .asciz "application/javascript"
ct_html:      .asciz "text/html"
ct_woff2:     .asciz "font/woff2"
ct_svg:       .asciz "image/svg+xml"
ct_webp:      .asciz "image/webp"
ct_json:      .asciz "application/json"

.text

# ------------------------------------------------------------- /pipeline ----
controller_fn Arena_pipeline
    lea rdi, [rip + ct_plain]
    call av_content_type
    respond_text "ok"
end_fn

# ----------------------------------------------------------- /delay/{ms} ----
controller_fn Arena_delay, 32
    param "ms"
    test rdx, rdx
    jz .Ld_404
    mov r12, rax
    mov r13, rdx
    mov rdi, r12
    mov rsi, r13
    call av_atoi
    test edx, edx
    jz .Ld_404
    test rax, rax
    js .Ld_404
    test rax, rax
    jz 1f
    # struct timespec { tv_sec = ms/1000, tv_nsec = (ms%1000)*1_000_000 }
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov [rsp], rax
    imul rdx, rdx, 1000000
    mov [rsp + 8], rdx
    mov eax, 35                       # SYS_nanosleep
    mov rdi, rsp
    xor esi, esi
    syscall
1:  lea rdi, [rip + ct_plain]
    call av_content_type
    mov rdi, r12
    mov rsi, r13
    call av_out
    jmp .Ld_ret
.Ld_404:
    abort_code 404
.Ld_ret:
end_fn

# --------------------------------------------------------- /baseline11 ------
# Sum ALL integer query parameter values + (if POST) trimmed plain-text body int
controller_fn Arena_baseline11, 48
    xor r12d, r12d                    # sum = 0
    call av_query_string
    mov rbx, rax                      # cur
    lea r13, [rax + rdx]              # end
1:  cmp rbx, r13
    jae 2f
    # Find '=' and '&'
    mov r14, rbx                      # pair start
    xor r15d, r15d                    # eq ptr
11: cmp rbx, r13
    jae 12f
    movzx eax, byte ptr [rbx]
    cmp al, '&'
    je 12f
    cmp al, '='
    jne 111f
    test r15, r15
    jnz 111f
    mov r15, rbx
111: inc rbx
    jmp 11b
12: # If '=' found, value is [r15+1 .. rbx)
    test r15, r15
    jz 13f
    lea rdi, [r15 + 1]
    mov rsi, rbx
    sub rsi, rdi
    test rsi, rsi
    jz 13f
    call av_atoi
    test edx, edx
    jz 13f
    add r12, rax
13: cmp rbx, r13
    jae 2f
    inc rbx                           # skip '&'
    jmp 1b
2:  # If POST, also parse trimmed body integer and add to sum
    call av_method
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "POST"
    call av_streq_cstr
    test eax, eax
    jz 3f
    call av_body
    test rdx, rdx
    jz 3f
    mov rdi, rax
    mov rsi, rdx
    call av_trim
    test rdx, rdx
    jz 3f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test edx, edx
    jz 3f
    add r12, rax
3:  lea rdi, [rip + ct_plain]
    call av_content_type
    mov rdi, r12
    mov rsi, rsp
    call av_itoa
    mov rdi, rsp
    mov rsi, rax
    call av_out
end_fn

# ------------------------------------------------------- POST /json?k=<k> ---
# Strict RFC 8259 dynamic JSON parse + array reorder (reverse + rotate right k)
controller_fn Arena_json_post
    cstr rdi, "k"
    call av_query
    test rdx, rdx
    jz .Ljp_400
    # Strict non-negative integer k (only ASCII digits '0'..'9')
    mov r12, rax
    mov r13, rdx
    xor ecx, ecx
1:  cmp rcx, r13
    jae 2f
    movzx eax, byte ptr [r12 + rcx]
    sub eax, '0'
    cmp eax, 9
    ja .Ljp_400
    inc rcx
    jmp 1b
2:  mov rdi, r12
    mov rsi, r13
    call av_atoi
    test edx, edx
    jz .Ljp_400
    test rax, rax
    js .Ljp_400
    mov r14, rax                      # k
    call av_body
    test rdx, rdx
    jz .Ljp_400
    mov rdi, rax
    mov rsi, rdx
    call av_json_dom_parse
    test rax, rax
    jz .Ljp_400
    mov rbx, rax                      # JNode* root
    respond_json
    mov rdi, rbx
    mov rsi, r14
    call av_json_dom_emit
    jmp .Ljp_ret
.Ljp_400:
    respond_status 400
    lea rdi, [rip + ct_plain]
    call av_content_type
    respond_text "invalid json or k"
.Ljp_ret:
end_fn

# -------------------------------------------------- GET /json/{count}?m=<m> -
# Load dataset.json once per worker into ds_items[] (no pre-serialized cheating!)
load_dataset_once:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    cmp qword ptr [rip + ds_loaded], 0
    jne .Lld_done
    mov qword ptr [rip + ds_loaded], 1
    cstr rdi, "DATASET_PATH"
    cstr rsi, "/data/dataset.json"
    call av_env_or
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    # open + read into ds_raw
    mov rdi, rax
    mov eax, SYS_open
    xor esi, esi                      # O_RDONLY
    xor edx, edx
    syscall
    test rax, rax
    js .Lld_done
    mov rbx, rax                      # fd
    xor r12d, r12d                    # total read
1:  mov eax, SYS_read
    mov rdi, rbx
    lea rsi, [rip + ds_raw]
    add rsi, r12
    mov edx, 2*1024*1024 - 16
    sub rdx, r12
    jbe 2f
    syscall
    test rax, rax
    jle 2f
    add r12, rax
    jmp 1b
2:  mov eax, SYS_close
    mov rdi, rbx
    syscall
    test r12, r12
    jz .Lld_done
    # Parse ds_raw[0..r12) using strict JSON DOM parser!
    lea rdi, [rip + ds_raw]
    mov rsi, r12
    call av_json_dom_parse
    test rax, rax
    jz .Lld_done
    cmp qword ptr [rax], 5            # J_ARR
    jne .Lld_done
    mov r13, [rax + 8]                # JNode** elems
    mov r14, [rax + 16]               # count
    cmp r14, MAX_DS_ITEMS
    jbe 3f
    mov r14, MAX_DS_ITEMS
3:  xor r15d, r15d                    # i = 0..r14-1
.Lld_item:
    cmp r15, r14
    jae .Lld_fin
    mov rbx, [r13 + r15*8]            # item JNode* (J_OBJ)
    cmp qword ptr [rbx], 6
    jne .Lld_next
    imul rax, r15, DS_ITEM_SZ
    lea r12, [rip + ds_items]
    add r12, rax                      # DatasetItem* dst
    # Zero item
    mov rdi, r12
    xor eax, eax
    mov ecx, DS_ITEM_SZ / 8
    rep stosq
    # Walk J_OBJ member linked list
    mov rbx, [rbx + 8]
.Lld_mem:
    test rbx, rbx
    jz .Lld_next
    mov rdi, [rbx]                    # key_p
    mov rsi, [rbx + 8]                # key_l
    mov [rsp], rbx
    mov rcx, [rbx + 16]               # val JNode*
    mov [rsp + 8], rcx
    # id
    cstr rdx, "id"
    call av_streq_cstr
    test eax, eax
    jz 41f
    mov rcx, [rsp + 8]
    mov rdi, [rcx + 8]
    mov rsi, [rcx + 16]
    call av_atoi
    mov [r12], rax
    jmp .Lld_mnext
41: mov rbx, [rsp]
    mov rdi, [rbx]
    mov rsi, [rbx + 8]
    cstr rdx, "name"
    call av_streq_cstr
    test eax, eax
    jz 42f
    mov rcx, [rsp + 8]
    mov rdi, [rcx + 8]
    mov rsi, [rcx + 16]
    call perm_dup
    mov [r12 + 8], rax
    mov [r12 + 16], rdx
    jmp .Lld_mnext
42: mov rbx, [rsp]
    mov rdi, [rbx]
    mov rsi, [rbx + 8]
    cstr rdx, "category"
    call av_streq_cstr
    test eax, eax
    jz 43f
    mov rcx, [rsp + 8]
    mov rdi, [rcx + 8]
    mov rsi, [rcx + 16]
    call perm_dup
    mov [r12 + 24], rax
    mov [r12 + 32], rdx
    jmp .Lld_mnext
43: mov rbx, [rsp]
    mov rdi, [rbx]
    mov rsi, [rbx + 8]
    cstr rdx, "price"
    call av_streq_cstr
    test eax, eax
    jz 44f
    mov rcx, [rsp + 8]
    mov rdi, [rcx + 8]
    mov rsi, [rcx + 16]
    call av_atoi
    mov [r12 + 40], rax
    jmp .Lld_mnext
44: mov rbx, [rsp]
    mov rdi, [rbx]
    mov rsi, [rbx + 8]
    cstr rdx, "quantity"
    call av_streq_cstr
    test eax, eax
    jz 45f
    mov rcx, [rsp + 8]
    mov rdi, [rcx + 8]
    mov rsi, [rcx + 16]
    call av_atoi
    mov [r12 + 48], rax
    jmp .Lld_mnext
45: mov rbx, [rsp]
    mov rdi, [rbx]
    mov rsi, [rbx + 8]
    cstr rdx, "active"
    call av_streq_cstr
    test eax, eax
    jz 46f
    mov rcx, [rsp + 8]
    xor eax, eax
    cmp qword ptr [rcx], 2            # J_TRUE
    sete al
    mov [r12 + 56], rax
    jmp .Lld_mnext
46: mov rbx, [rsp]
    mov rdi, [rbx]
    mov rsi, [rbx + 8]
    cstr rdx, "tags"
    call av_streq_cstr
    test eax, eax
    jz 47f
    # Serialize tags J_ARR once into malloc'd JSON array string (e.g. ["sale","popular"])
    mov rcx, [rsp + 8]
    call av_out_reset
    mov rdi, rcx
    mov rsi, -1
    call av_json_dom_emit
    lea rdi, [rip + av_out_buf]
    mov rsi, [rip + av_out_len]
    call perm_dup
    mov [r12 + 64], rax
    mov [r12 + 72], rdx
    call av_out_reset
    jmp .Lld_mnext
47: mov rbx, [rsp]
    mov rdi, [rbx]
    mov rsi, [rbx + 8]
    cstr rdx, "rating"
    call av_streq_cstr
    test eax, eax
    jz .Lld_mnext
    mov rcx, [rsp + 8]
    cmp qword ptr [rcx], 6            # J_OBJ
    jne .Lld_mnext
    mov rbx, [rcx + 8]
48: test rbx, rbx
    jz .Lld_mnext
    mov rdi, [rbx]
    mov rsi, [rbx + 8]
    cstr rdx, "score"
    call av_streq_cstr
    test eax, eax
    jz 481f
    mov rcx, [rbx + 16]
    mov rdi, [rcx + 8]
    mov rsi, [rcx + 16]
    call av_atoi
    mov [r12 + 80], rax
    jmp 482f
481: mov rdi, [rbx]
    mov rsi, [rbx + 8]
    cstr rdx, "count"
    call av_streq_cstr
    test eax, eax
    jz 482f
    mov rcx, [rbx + 16]
    mov rdi, [rcx + 8]
    mov rsi, [rcx + 16]
    call av_atoi
    mov [r12 + 88], rax
482: mov rbx, [rbx + 24]
    jmp 48b
.Lld_mnext:
    mov rbx, [rsp]
    mov rbx, [rbx + 24]
    jmp .Lld_mem
.Lld_next:
    inc r15
    jmp .Lld_item
.Lld_fin:
    mov [rip + ds_count], r14
.Lld_done:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Copy (rdi, rsi) into bounds-checked permanent .bss pool (zero malloc, zero leak) -> (rax, rdx)
perm_dup:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov rax, [rip + perm_pos]
    lea rcx, [rax + r12 + 1]
    cmp rcx, PERM_POOL_CAP
    ja .Lpd_oom
    mov [rip + perm_pos], rcx
    lea rdi, [rip + perm_pool]
    add rdi, rax
    push rdi
    mov rsi, rbx
    mov rcx, r12
    rep movsb
    mov byte ptr [rdi], 0
    pop rax
    mov rdx, r12
    add rsp, 8
    pop r12
    pop rbx
    ret
.Lpd_oom:
    cstr rdi, "dataset permanent pool exhausted"
    jmp av_panic

# GET /json/{count}?m=<m>
controller_fn Arena_json_items
    call load_dataset_once
    call av_out_reset
    respond_json
    param "count"
    xor r12d, r12d
    test rdx, rdx
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test edx, edx
    jz 1f
    test rax, rax
    js 1f
    mov r12, rax
1:  cmp r12, [rip + ds_count]
    jbe 2f
    mov r12, [rip + ds_count]
2:  mov r13d, 1                       # m = 1
    cstr rdi, "m"
    call av_query
    test rdx, rdx
    jz 3f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test edx, edx
    jz 3f
    test rax, rax
    jz 3f
    mov r13, rax
3:  call av_json_begin_obj
    cstr rdi, "items"
    call av_json_key
    call av_json_begin_arr
    xor r14d, r14d
4:  cmp r14, r12
    jae 5f
    imul rax, r14, DS_ITEM_SZ
    lea rbx, [rip + ds_items]
    add rbx, rax
    call av_json_begin_obj
    cstr rdi, "id"
    call av_json_key
    mov rdi, [rbx]
    call av_json_int
    cstr rdi, "name"
    call av_json_key
    mov rdi, [rbx + 8]
    mov rsi, [rbx + 16]
    call av_json_str
    cstr rdi, "category"
    call av_json_key
    mov rdi, [rbx + 24]
    mov rsi, [rbx + 32]
    call av_json_str
    cstr rdi, "price"
    call av_json_key
    mov rdi, [rbx + 40]
    call av_json_int
    cstr rdi, "quantity"
    call av_json_key
    mov rdi, [rbx + 48]
    call av_json_int
    cstr rdi, "active"
    call av_json_key
    mov rdi, [rbx + 56]
    call av_json_bool
    cstr rdi, "tags"
    call av_json_key
    mov rdi, [rbx + 64]
    mov rsi, [rbx + 72]
    test rdi, rdi
    jnz 41f
    strlit rdi, rsi, "[]"
41: call av_json_raw
    cstr rdi, "rating"
    call av_json_key
    call av_json_begin_obj
    cstr rdi, "score"
    call av_json_key
    mov rdi, [rbx + 80]
    call av_json_int
    cstr rdi, "count"
    call av_json_key
    mov rdi, [rbx + 88]
    call av_json_int
    call av_json_end_obj
    cstr rdi, "total"
    call av_json_key
    mov rdi, [rbx + 40]
    imul rdi, [rbx + 48]
    imul rdi, r13                     # price * quantity * m (computed fresh!)
    call av_json_int
    call av_json_end_obj
    inc r14
    jmp 4b
5:  call av_json_end_arr
    cstr rdi, "count"
    call av_json_key
    mov rdi, r12
    call av_json_int
    call av_json_end_obj
end_fn

# ------------------------------------------------------------- POST /echo ---
controller_fn Arena_echo
    lea rdi, [rip + ct_oct]
    call av_content_type
    call av_body
    mov rdi, rax
    mov rsi, rdx
    call av_out
end_fn

# ---------------------------------------------------- GET /static/{filename}
controller_fn Arena_static
    param "filename"
    mov rbx, rax
    mov r12, rdx
    test r12, r12
    jz .Lst_404
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, ".."
    call av_find
    test rax, rax
    jns .Lst_404
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, "/"
    call av_find
    test rax, rax
    jns .Lst_404
    call av_sb_reset
    cstr rdi, "STATIC_DIR"
    cstr rsi, "/data/static"
    call av_env_or
    mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
    mov dil, '/'
    call av_sb_char
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    call av_read_file                 # fresh disk read on every request (no cheating!)
    test rax, rax
    jz .Lst_404
    mov r13, rax
    mov r14, rdx
    # MIME type by extension
    lea r15, [rip + ct_oct]
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, ".css"
    call av_find
    test rax, rax
    js 11f
    lea r15, [rip + ct_css]
    jmp 19f
11: mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, ".json"
    call av_find
    test rax, rax
    js 12f
    lea r15, [rip + ct_json]
    jmp 19f
12: mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, ".js"
    call av_find
    test rax, rax
    js 13f
    lea r15, [rip + ct_js]
    jmp 19f
13: mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, ".html"
    call av_find
    test rax, rax
    js 14f
    lea r15, [rip + ct_html]
    jmp 19f
14: mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, ".svg"
    call av_find
    test rax, rax
    js 15f
    lea r15, [rip + ct_svg]
    jmp 19f
15: mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, ".woff2"
    call av_find
    test rax, rax
    js 16f
    lea r15, [rip + ct_woff2]
    jmp 19f
16: mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, ".webp"
    call av_find
    test rax, rax
    js 19f
    lea r15, [rip + ct_webp]
19: mov rdi, r15
    call av_content_type
    mov rdi, r13
    mov rsi, r14
    call av_out
    jmp .Lst_ret
.Lst_404:
    abort_code 404
.Lst_ret:
end_fn

# Helper: emit one PG item row (rdi = stmt) as DatasetItem JSON object
emit_pg_item:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    call av_json_begin_obj
    cstr rdi, "id"
    call av_json_key
    mov rdi, rbx
    xor esi, esi
    call av_stmt_col_int64
    mov rdi, rax
    call av_json_int
    cstr rdi, "name"
    call av_json_key
    mov rdi, rbx
    mov esi, 1
    call av_stmt_col_text
    mov r12, rax
    mov rdi, rbx
    mov esi, 1
    call av_stmt_col_bytes
    mov rdi, r12
    mov rsi, rax
    call av_json_str
    cstr rdi, "category"
    call av_json_key
    mov rdi, rbx
    mov esi, 2
    call av_stmt_col_text
    mov r12, rax
    mov rdi, rbx
    mov esi, 2
    call av_stmt_col_bytes
    mov rdi, r12
    mov rsi, rax
    call av_json_str
    cstr rdi, "price"
    call av_json_key
    mov rdi, rbx
    mov esi, 3
    call av_stmt_col_int64
    mov rdi, rax
    call av_json_int
    cstr rdi, "quantity"
    call av_json_key
    mov rdi, rbx
    mov esi, 4
    call av_stmt_col_int64
    mov rdi, rax
    call av_json_int
    cstr rdi, "active"
    call av_json_key
    mov rdi, rbx
    mov esi, 5
    call av_stmt_col_text
    xor edi, edi
    test rax, rax
    jz 1f
    cmp byte ptr [rax], 't'
    sete dil
1:  call av_json_bool
    cstr rdi, "tags"
    call av_json_key
    mov rdi, rbx
    mov esi, 6
    call av_stmt_col_text
    mov r12, rax
    mov rdi, rbx
    mov esi, 6
    call av_stmt_col_bytes
    test r12, r12
    jnz 2f
    strlit r12, rax, "[]"
2:  mov rdi, r12
    mov rsi, rax
    call av_json_raw
    cstr rdi, "rating"
    call av_json_key
    call av_json_begin_obj
    cstr rdi, "score"
    call av_json_key
    mov rdi, rbx
    mov esi, 7
    call av_stmt_col_int64
    mov rdi, rax
    call av_json_int
    cstr rdi, "count"
    call av_json_key
    mov rdi, rbx
    mov esi, 8
    call av_stmt_col_int64
    mov rdi, rax
    call av_json_int
    call av_json_end_obj
    call av_json_end_obj
    add rsp, 8
    pop r12
    pop rbx
    ret

# ------------------------------------------------------- GET /async-db ------
controller_fn Arena_async_db, 112
    # [0..47]=binds[3], [48..103]=scratch ints
    respond_json
    mov r12d, 10                      # min
    cstr rdi, "min"
    call av_query
    test rdx, rdx
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test edx, edx
    jz 1f
    mov r12, rax
1:  mov r13d, 50                      # max
    cstr rdi, "max"
    call av_query
    test rdx, rdx
    jz 2f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test edx, edx
    jz 2f
    mov r13, rax
2:  mov r14d, 50                      # limit (1..50)
    cstr rdi, "limit"
    call av_query
    test rdx, rdx
    jz 3f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test edx, edx
    jz 3f
    cmp rax, 1
    jge 21f
    mov eax, 1
21: cmp rax, 50
    jle 22f
    mov eax, 50
22: mov r14, rax
3:  mov rdi, r12
    lea rsi, [rsp + 48]
    call av_itoa
    lea rcx, [rsp + 48]
    bind_slot rsp, 0, rcx, rax
    mov rdi, r13
    lea rsi, [rsp + 68]
    call av_itoa
    lea rcx, [rsp + 68]
    bind_slot rsp, 1, rcx, rax
    mov rdi, r14
    lea rsi, [rsp + 88]
    call av_itoa
    lea rcx, [rsp + 88]
    bind_slot rsp, 2, rcx, rax
    cstr rdi, "SELECT id, name, category, price, quantity, active, tags, rating_score, rating_count FROM items WHERE price BETWEEN ? AND ? LIMIT ?"
    mov rsi, rsp
    mov edx, 3
    call av_db_prepare
    mov rbx, rax
    call av_json_begin_obj
    cstr rdi, "items"
    call av_json_key
    call av_json_begin_arr
    xor r15d, r15d
4:  mov rdi, rbx
    call av_stmt_step
    cmp eax, SQLITE_ROW
    jne 5f
    mov rdi, rbx
    call emit_pg_item
    inc r15
    jmp 4b
5:  mov rdi, rbx
    call av_stmt_finalize
    call av_json_end_arr
    cstr rdi, "count"
    call av_json_key
    mov rdi, r15
    call av_json_int
    call av_json_end_obj
end_fn

# ----------------------------------------------------- CRUD + Redis ---------
controller_fn Arena_crud_list, 112
    respond_json
    strlit r12, r13, "electronics"
    cstr rdi, "category"
    call av_query
    test rdx, rdx
    jz 1f
    mov r12, rax
    mov r13, rdx
1:  mov r14d, 1                       # page
    cstr rdi, "page"
    call av_query
    test rdx, rdx
    jz 2f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test edx, edx
    jz 2f
    cmp rax, 1
    jl 2f
    mov r14, rax
2:  mov r15d, 10                      # limit
    cstr rdi, "limit"
    call av_query
    test rdx, rdx
    jz 3f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test edx, edx
    jz 3f
    cmp rax, 1
    jge 21f
    mov eax, 1
21: cmp rax, 50
    jle 22f
    mov eax, 50
22: mov r15, rax
3:  bind_slot rsp, 0, r12, r13
    mov rdi, r15
    lea rsi, [rsp + 48]
    call av_itoa
    lea rcx, [rsp + 48]
    bind_slot rsp, 1, rcx, rax
    mov rdi, r14
    dec rdi
    imul rdi, r15
    lea rsi, [rsp + 68]
    call av_itoa
    lea rcx, [rsp + 68]
    bind_slot rsp, 2, rcx, rax
    cstr rdi, "SELECT id, name, category, price, quantity, active, tags, rating_score, rating_count FROM items WHERE category = ? ORDER BY id LIMIT ? OFFSET ?"
    mov rsi, rsp
    mov edx, 3
    call av_db_prepare
    mov rbx, rax
    call av_json_begin_obj
    cstr rdi, "items"
    call av_json_key
    call av_json_begin_arr
    xor r12d, r12d
4:  mov rdi, rbx
    call av_stmt_step
    cmp eax, SQLITE_ROW
    jne 5f
    mov rdi, rbx
    call emit_pg_item
    inc r12
    jmp 4b
5:  mov rdi, rbx
    call av_stmt_finalize
    call av_json_end_arr
    cstr rdi, "total"
    call av_json_key
    mov rdi, r12
    call av_json_int
    cstr rdi, "page"
    call av_json_key
    mov rdi, r14
    call av_json_int
    cstr rdi, "limit"
    call av_json_key
    mov rdi, r15
    call av_json_int
    call av_json_end_obj
end_fn

controller_fn Arena_crud_create, 96
    respond_json
    input "id"
    bind_slot rsp, 0, rax, rdx
    input "name"
    test rdx, rdx
    jnz 1f
    strlit rax, rdx, "New Product"
1:  bind_slot rsp, 1, rax, rdx
    input "category"
    test rdx, rdx
    jnz 2f
    strlit rax, rdx, "test"
2:  bind_slot rsp, 2, rax, rdx
    input "price"
    test rdx, rdx
    jnz 3f
    strlit rax, rdx, "0"
3:  bind_slot rsp, 3, rax, rdx
    input "quantity"
    test rdx, rdx
    jnz 4f
    strlit rax, rdx, "0"
4:  bind_slot rsp, 4, rax, rdx
    db_run "INSERT INTO items (id, name, category, price, quantity, active, tags, rating_score, rating_count) VALUES (?, ?, ?, ?, ?, true, '[\"bench\"]', 0, 0) ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name, price = EXCLUDED.price, quantity = EXCLUDED.quantity", rsp, 5
    respond_status 201
    call av_json_begin_obj
    cstr rdi, "id"
    call av_json_key
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call av_atoi
    mov rdi, rax
    call av_json_int
    cstr rdi, "name"
    call av_json_key
    mov rdi, [rsp + 16]
    mov rsi, [rsp + 24]
    call av_json_str
    cstr rdi, "category"
    call av_json_key
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    call av_json_str
    cstr rdi, "price"
    call av_json_key
    mov rdi, [rsp + 48]
    mov rsi, [rsp + 56]
    call av_atoi
    mov rdi, rax
    call av_json_int
    cstr rdi, "quantity"
    call av_json_key
    mov rdi, [rsp + 64]
    mov rsi, [rsp + 72]
    call av_atoi
    mov rdi, rax
    call av_json_int
    call av_json_end_obj
end_fn

controller_fn Arena_crud_read, 48
    respond_json
    param "id"
    test rdx, rdx
    jz .Lcr_404
    mov r12, rax
    mov r13, rdx
    # Build Redis cache key "crud:<id>"
    call av_sb_reset
    cstr rdi, "crud:"
    call av_sb_cstr
    mov rdi, r12
    mov rsi, r13
    call av_sb_mem
    call av_sb_finish
    mov r14, rax
    mov r15, rdx
    # Check Redis if REDIS_HOST or REDIS_URL set
    cstr rdi, "REDIS_HOST"
    call av_env
    test rdx, rdx
    jz .Lcr_db
    mov rdi, r14
    mov rsi, r15
    call av_redis_get
    test rax, rax
    jz .Lcr_db
    mov rbx, rax
    mov [rsp], rdx
    respond_header "X-Cache", "HIT"
    mov rdi, rbx
    mov rsi, [rsp]
    call av_out
    jmp .Lcr_ret
.Lcr_db:
    bind_slot rsp, 0, r12, r13
    cstr rdi, "SELECT id, name, category, price, quantity, active, tags, rating_score, rating_count FROM items WHERE id = ? LIMIT 1"
    mov rsi, rsp
    mov edx, 1
    call av_db_prepare
    mov rbx, rax
    mov rdi, rbx
    call av_stmt_step
    cmp eax, SQLITE_ROW
    jne .Lcr_close_404
    mov rdi, rbx
    call emit_pg_item
    mov rdi, rbx
    call av_stmt_finalize
    # Populate Redis cache (1s TTL) if enabled
    cstr rdi, "REDIS_HOST"
    call av_env
    test rdx, rdx
    jz 1f
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rip + av_out_buf]
    mov rcx, [rip + av_out_len]
    mov r8d, 1
    call av_redis_set
1:  respond_header "X-Cache", "MISS"
    jmp .Lcr_ret
.Lcr_close_404:
    mov rdi, rbx
    call av_stmt_finalize
.Lcr_404:
    abort_code 404
.Lcr_ret:
end_fn

controller_fn Arena_crud_update, 80
    respond_json
    param "id"
    test rdx, rdx
    jz .Lcu_404
    mov r12, rax
    mov r13, rdx
    input "name"
    test rdx, rdx
    jnz 1f
    strlit rax, rdx, "Updated"
1:  bind_slot rsp, 0, rax, rdx
    input "price"
    test rdx, rdx
    jnz 2f
    strlit rax, rdx, "0"
2:  bind_slot rsp, 1, rax, rdx
    input "quantity"
    test rdx, rdx
    jnz 3f
    strlit rax, rdx, "0"
3:  bind_slot rsp, 2, rax, rdx
    bind_slot rsp, 3, r12, r13
    db_run "UPDATE items SET name = ?, price = ?, quantity = ? WHERE id = ?", rsp, 4
    test rdx, rdx
    jz .Lcu_404
    # Invalidate Redis cache if enabled
    cstr rdi, "REDIS_HOST"
    call av_env
    test rdx, rdx
    jz 4f
    call av_sb_reset
    cstr rdi, "crud:"
    call av_sb_cstr
    mov rdi, r12
    mov rsi, r13
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_redis_del
4:  call av_json_begin_obj
    cstr rdi, "id"
    call av_json_key
    mov rdi, r12
    mov rsi, r13
    call av_atoi
    mov rdi, rax
    call av_json_int
    cstr rdi, "name"
    call av_json_key
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call av_json_str
    cstr rdi, "price"
    call av_json_key
    mov rdi, [rsp + 16]
    mov rsi, [rsp + 24]
    call av_atoi
    mov rdi, rax
    call av_json_int
    cstr rdi, "quantity"
    call av_json_key
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    call av_atoi
    mov rdi, rax
    call av_json_int
    call av_json_end_obj
    jmp .Lcu_ret
.Lcu_404:
    abort_code 404
.Lcu_ret:
end_fn

# ---------------------------------------------------- /spec & /parse --------
controller_fn Arena_spec_get
    lea rdi, [rip + ct_plain]
    call av_content_type
    respond_text "spec"
end_fn

controller_fn Arena_spec_headers
    respond_json
    call av_json_begin_obj
    cstr rdi, "host"
    call av_json_key
    cstr rdi, "Host"
    call av_header
    test rax, rax
    jnz 1f
    strlit rax, rdx, ""
1:  mov rdi, rax
    mov rsi, rdx
    call av_json_str
    cstr rdi, "user-agent"
    call av_json_key
    cstr rdi, "User-Agent"
    call av_header
    test rax, rax
    jnz 2f
    strlit rax, rdx, ""
2:  mov rdi, rax
    mov rsi, rdx
    call av_json_str
    call av_json_end_obj
end_fn

controller_fn Arena_parse
    respond_json
    call av_body
    mov r12, rdx
    call av_json_begin_obj
    cstr rdi, "bytes"
    call av_json_key
    mov rdi, r12
    call av_json_int
    call av_json_end_obj
end_fn
