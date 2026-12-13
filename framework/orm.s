# ============================================================================
#  orm.s - Eloquent-style models: query builder, pagination, relationships,
#  timestamps, soft deletes, owner checks, resource controllers, transactions
#
#  Builder (Post::query()->where(...)->latest()->paginate()):
#    av_model_query(model)                     -> builder
#    av_q_where(b, col, op, val p, val l)      op: = != <> < > <= >= like
#                                                  "not like" "is null" "is not null"
#    av_q_where_eq(b, col, val p, val l)
#    av_q_order_by(b, col, desc)  av_q_latest(b)  av_q_limit(b, n)  av_q_offset(b, n)
#    av_q_with_trashed(b)  av_q_with(b, "author,posts")
#    av_q_get_json(b)  av_q_first_json(b) -> found  av_q_paginate_json(b, per_page)
#    av_q_count(b)  av_q_value(b, col) -> (p,l)  av_q_stmt(b) -> sqlite stmt
#    av_q_delete(b) -> rows (soft deletes when the model has them)
#    av_q_update_one(b, col, val p, val l) -> rows
#    av_view_paginate(name, b, per_page)       @forelse($name as $x) + $name->links()
#  Transactions: av_db_begin / av_db_commit / av_db_rollback,
#    av_db_transaction(fn) - commit when fn returns eax = 0, else roll back
# ============================================================================
.include "asmvel.inc"

.equ M_TABLE, 0
.equ M_FILL, 8
.equ M_HIDDEN, 16
.equ M_FLAGS, 24
.equ M_OWNER, 32
.equ M_PERPAGE, 40
.equ M_RULES, 48
.equ M_SORT, 56
.equ M_CLASS, 64
.equ F_TIMESTAMPS, 1
.equ F_SOFT, 2

.equ B_MODEL, 0
.equ B_NCOND, 8
.equ B_ORDER, 16
.equ B_DESC, 24
.equ B_LIMIT, 32
.equ B_OFFSET, 40
.equ B_TRASHED, 48
.equ B_WITH, 56
.equ B_CONDS, 64
.equ MAX_CONDS, 8
.equ B_SIZE, 64 + MAX_CONDS * 32

.equ R_MODEL, 0
.equ R_NAME, 8
.equ R_TARGET, 16
.equ R_FK, 24
.equ R_KIND, 32
.equ R_SIZE, 40

.equ MAX_FIELDS, 24

.weak __start_asmvel_relations
.weak __stop_asmvel_relations

.bss
.balign 8
pg_page:   .skip 8
pg_per:    .skip 8
pg_total:  .skip 8
pg_last:   .skip 8
pg_offset: .skip 8
pg_base_p: .skip 8
pg_base_l: .skip 8

.section .rodata
binary_ops: .asciz "=,!=,<>,<,>,<=,>=,like,not like"

.text
# ------------------------------------------------------------- builder ----
.globl av_model_query
av_model_query:
    push rbx
    mov rbx, rdi
    mov edi, B_SIZE
    call av_alloc
    mov rdx, rax
    mov rdi, rax
    xor eax, eax
    mov ecx, B_SIZE
    rep stosb
    mov rax, rdx
    mov [rax + B_MODEL], rbx
    mov qword ptr [rax + B_LIMIT], -1
    pop rbx
    ret

# av_q_where(rdi = b, rsi = column, rdx = operator, rcx,r8 = value) -> rax = b
.globl av_q_where
av_q_where:
    mov rax, [rdi + B_NCOND]
    cmp rax, MAX_CONDS
    jae 1f
    shl rax, 5
    lea r9, [rdi + B_CONDS + rax]
    mov [r9], rsi
    mov [r9 + 8], rdx
    mov [r9 + 16], rcx
    mov [r9 + 24], r8
    inc qword ptr [rdi + B_NCOND]
    mov rax, rdi
    ret
1:  cstr rdi, "too many where clauses"
    jmp av_panic

# av_q_where_eq(rdi = b, rsi = column, rdx,rcx = value)
.globl av_q_where_eq
av_q_where_eq:
    mov r8, rcx
    mov rcx, rdx
    cstr rdx, "="
    jmp av_q_where

.globl av_q_order_by
av_q_order_by:
    mov [rdi + B_ORDER], rsi
    mov [rdi + B_DESC], rdx
    mov rax, rdi
    ret

.globl av_q_latest
av_q_latest:
    cstr rsi, "created_at"
    mov edx, 1
    jmp av_q_order_by

.globl av_q_limit
av_q_limit:
    mov [rdi + B_LIMIT], rsi
    mov rax, rdi
    ret

.globl av_q_offset
av_q_offset:
    mov [rdi + B_OFFSET], rsi
    mov rax, rdi
    ret

.globl av_q_with_trashed
av_q_with_trashed:
    mov qword ptr [rdi + B_TRASHED], 1
    mov rax, rdi
    ret

# eager-load relations: rsi = comma list C string
.globl av_q_with
av_q_with:
    mov [rdi + B_WITH], rsi
    mov rax, rdi
    ret

# panic unless C string rdi is a column name ([A-Za-z0-9_.]+)
check_ident:
    mov rax, rdi
    cmp byte ptr [rax], 0
    je 8f
1:  movzx ecx, byte ptr [rax]
    test ecx, ecx
    jz 9f
    inc rax
    cmp ecx, '_'
    je 1b
    cmp ecx, '.'
    je 1b
    lea edx, [rcx - '0']
    cmp edx, 9
    jbe 1b
    or ecx, 0x20
    sub ecx, 'a'
    cmp ecx, 25
    jbe 1b
8:  cstr rdi, "invalid column name in query"
    jmp av_panic
9:  ret

# build_sql(rdi = b, rsi = select list, rdx = mode: 1 order, 2 limit)
# -> rax = SQL, rdx = binds, rcx = bind count
build_sql:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov [rsp], rdx
    mov qword ptr [rsp + 8], 0
    mov r14, [rbx + B_MODEL]
    mov edi, MAX_CONDS * 16 + 16
    call av_alloc
    mov rbp, rax
    call av_sb_reset
    cstr rdi, "SELECT "
    call av_sb_cstr
    mov rdi, r12
    call av_sb_cstr
    cstr rdi, " FROM "
    call av_sb_cstr
    mov rdi, [r14 + M_TABLE]
    call av_sb_cstr
    cstr rdi, " WHERE 1 = 1"
    call av_sb_cstr
    test qword ptr [r14 + M_FLAGS], F_SOFT
    jz 1f
    cmp qword ptr [rbx + B_TRASHED], 0
    jne 1f
    cstr rdi, " AND deleted_at IS NULL"
    call av_sb_cstr
1:  xor r15d, r15d
2:  cmp r15, [rbx + B_NCOND]
    jae 5f
    mov rax, r15
    shl rax, 5
    lea r13, [rbx + B_CONDS + rax]
    mov rdi, [r13]
    call check_ident
    cstr rdi, " AND "
    call av_sb_cstr
    mov rdi, [r13]
    call av_sb_cstr
    mov rdi, [r13 + 8]
    cstr rsi, "is null"
    call strcmp@PLT
    test eax, eax
    jnz 3f
    cstr rdi, " IS NULL"
    call av_sb_cstr
    jmp 4f
3:  mov rdi, [r13 + 8]
    cstr rsi, "is not null"
    call strcmp@PLT
    test eax, eax
    jnz 31f
    cstr rdi, " IS NOT NULL"
    call av_sb_cstr
    jmp 4f
31: mov rdi, [r13 + 8]
    call av_strlen
    mov rdx, rax
    mov rsi, [r13 + 8]
    lea rdi, [rip + binary_ops]
    call av_list_contains
    test eax, eax
    jnz 32f
    cstr rdi, "invalid operator in query"
    call av_panic
32: mov dil, ' '
    call av_sb_char
    mov rdi, [r13 + 8]
    call av_sb_cstr
    cstr rdi, " ?"
    call av_sb_cstr
    mov rax, [rsp + 8]
    shl rax, 4
    mov rcx, [r13 + 16]
    mov [rbp + rax], rcx
    mov rcx, [r13 + 24]
    mov [rbp + rax + 8], rcx
    inc qword ptr [rsp + 8]
4:  inc r15
    jmp 2b
5:  test qword ptr [rsp], 1
    jz 7f
    cstr rdi, " ORDER BY "
    call av_sb_cstr
    mov r13, [rbx + B_ORDER]
    test r13, r13
    jz 6f
    mov rdi, r13
    call check_ident
    mov rdi, r13
    call av_sb_cstr
    call sb_dir
    mov rdi, r13
    cstr rsi, "id"
    call strcmp@PLT
    test eax, eax
    jz 7f
    cstr rdi, ", "
    call av_sb_cstr
6:  cstr rdi, "id"                    # id breaks ties, like a stable sort
    call av_sb_cstr
    call sb_dir
7:  test qword ptr [rsp], 2
    jz 8f
    cmp qword ptr [rbx + B_LIMIT], 0
    jl 8f
    cstr rdi, " LIMIT "
    call av_sb_cstr
    mov rdi, [rbx + B_LIMIT]
    call av_sb_int
    cmp qword ptr [rbx + B_OFFSET], 0
    je 8f
    cstr rdi, " OFFSET "
    call av_sb_cstr
    mov rdi, [rbx + B_OFFSET]
    call av_sb_int
8:  call av_sb_finish
    mov rdx, rbp
    mov rcx, [rsp + 8]
    add rsp, 24
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# " DESC" when the builder (rbx) sorts descending
sb_dir:
    cmp qword ptr [rbx + B_DESC], 0
    je 1f
    cstr rdi, " DESC"
    jmp av_sb_cstr
1:  ret

# rax = prepared "SELECT *" statement for builder rdi
.globl av_q_stmt
av_q_stmt:
    sub rsp, 8
    cstr rsi, "*"
    mov edx, 3
    call build_sql
    mov rdi, rax
    mov rsi, rdx
    mov rdx, rcx
    call av_db_prepare
    add rsp, 8
    ret

# rax = number of matching rows (ignores limit / order)
.globl av_q_count
av_q_count:
    sub rsp, 8
    cstr rsi, "COUNT(*)"
    xor edx, edx
    call build_sql
    mov rdi, rax
    mov rsi, rdx
    mov rdx, rcx
    call av_db_value
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    add rsp, 8
    ret

# (rax,rdx) = column rsi (C string) of the first match, or (0,0)
.globl av_q_value
av_q_value:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov rdi, rsi
    call check_ident
    mov qword ptr [rbx + B_LIMIT], 1
    mov rdi, rbx
    mov rsi, r12
    mov edx, 3
    call build_sql
    mov rdi, rax
    mov rsi, rdx
    mov rdx, rcx
    call av_db_value
    add rsp, 8
    pop r12
    pop rbx
    ret

# ---------------------------------------------------------- JSON output ---
# write builder rdi's rows: rsi = 0 an array, 1 the first row only
# rax = rows written
q_json:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    test r12, r12
    jz 1f
    mov qword ptr [rbx + B_LIMIT], 1
1:  mov rdi, rbx
    call av_q_stmt
    mov r13, rax
    xor r14d, r14d
    test r12, r12
    jnz 2f
    call av_json_begin_arr
2:  mov rdi, r13
    call sqlite3_step@PLT
    cmp eax, SQLITE_ROW
    jne 3f
    mov rdi, rbx
    mov rsi, r13
    call write_model_row
    inc r14
    test r12, r12
    jz 2b
3:  test r12, r12
    jnz 4f
    call av_json_end_arr
4:  mov rdi, r13
    call sqlite3_finalize@PLT
    mov rax, r14
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

.globl av_q_get_json
av_q_get_json:
    xor esi, esi
    jmp q_json

.globl av_q_first_json
av_q_first_json:
    mov esi, 1
    jmp q_json

# one row of stmt rsi as an object, with the builder's (rdi) eager loads
write_model_row:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    call av_json_begin_obj
    mov rax, [rbx + B_MODEL]
    mov rdi, r12
    mov rsi, [rax + M_HIDDEN]
    call row_fields
    mov r13, [rbx + B_WITH]
    test r13, r13
    jz 9f
1:  cmp byte ptr [r13], 0
    je 9f
    mov rdi, r13
    call list_next
    mov r13, rcx
    test rdx, rdx
    jz 1b
    mov r14, rax
    mov r15, rdx
    mov rdi, [rbx + B_MODEL]
    mov rsi, r14
    mov rdx, r15
    call find_relation
    test rax, rax
    jz 1b
    push rax
    sub rsp, 8
    mov rdi, r14
    mov rsi, r15
    call av_json_key_n
    add rsp, 8
    pop rdi
    mov rsi, r12
    call write_relation
    jmp 1b
9:  call av_json_end_obj
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# list_next(rdi = cursor in a comma list) -> (rax,rdx) trimmed item,
# rcx = cursor after it
list_next:
    push rbx
    mov rcx, rdi
1:  movzx eax, byte ptr [rcx]
    test eax, eax
    jz 2f
    cmp eax, ','
    je 2f
    inc rcx
    jmp 1b
2:  mov rbx, rcx
    cmp byte ptr [rbx], ','
    jne 3f
    inc rbx
3:  mov rsi, rcx
    sub rsi, rdi
    call av_trim
    mov rcx, rbx
    pop rbx
    ret

# rax = relation of model rdi named (rsi,rdx), or 0
find_relation:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    lea rbx, [rip + __start_asmvel_relations]
1:  lea rax, [rip + __stop_asmvel_relations]
    cmp rbx, rax
    jae 8f
    cmp [rbx + R_MODEL], r12
    jne 2f
    mov rdi, r13
    mov rsi, r14
    mov rdx, [rbx + R_NAME]
    call av_streq_cstr
    test eax, eax
    jnz 3f
2:  add rbx, R_SIZE
    jmp 1b
3:  mov rax, rbx
    jmp 9f
8:  xor eax, eax
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# relation rdi for the current row of stmt rsi
write_relation:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    cmp qword ptr [rbx + R_KIND], 0
    jne 5f
    mov rdi, r12                      # belongs_to: target.id = row.fk
    mov rsi, [rbx + R_FK]
    call av_stmt_column
    test rax, rax
    jz 8f
    push rax
    push rdx
    mov rdi, [rbx + R_TARGET]
    call av_model_query
    mov r13, rax
    pop rcx
    pop rdx
    mov rdi, r13
    cstr rsi, "id"
    call av_q_where_eq
    mov rdi, r13
    mov esi, 1
    call q_json
    test rax, rax
    jnz 9f
8:  call av_json_null
    jmp 9f
5:  mov rdi, r12                      # has_many: target.fk = row.id
    cstr rsi, "id"
    call av_stmt_column
    push rax
    push rdx
    mov rdi, [rbx + R_TARGET]
    call av_model_query
    mov r13, rax
    pop rcx
    pop rdx
    mov rdi, r13
    mov rsi, [rbx + R_FK]
    call av_q_where_eq
    mov rdi, r13
    xor esi, esi
    call q_json
9:  pop r13
    pop r12
    pop rbx
    ret

# (rax,rdx) = column named by C string rsi in the current row of stmt rdi
# (arena copy), or (0,0) when NULL / missing
.globl av_stmt_column
av_stmt_column:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    call sqlite3_column_count@PLT
    mov r13d, eax
1:  test r13d, r13d
    jz 8f
    dec r13d
    mov rdi, rbx
    mov esi, r13d
    call sqlite3_column_name@PLT
    mov rdi, rax
    mov rsi, r12
    call strcmp@PLT
    test eax, eax
    jnz 1b
    mov rdi, rbx
    mov esi, r13d
    call sqlite3_column_text@PLT
    test rax, rax
    jz 8f
    mov r14, rax
    mov rdi, rbx
    mov esi, r13d
    call sqlite3_column_bytes@PLT
    movsxd rsi, eax
    mov rdi, r14
    call av_dup
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# columns of the current row of stmt rdi as JSON members, skipping hidden
# ones (rsi = comma list). "*_at" timestamps are serialized like Laravel:
# 2026-01-02T03:04:05.000000Z
row_fields:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov rdi, rbx
    call sqlite3_column_count@PLT
    mov r13d, eax
    xor r14d, r14d
1:  cmp r14d, r13d
    jae 9f
    mov rdi, rbx
    mov esi, r14d
    call sqlite3_column_name@PLT
    mov r15, rax
    test r12, r12
    jz 2f
    mov rdi, r15
    call av_strlen
    mov rdx, rax
    mov rsi, r15
    mov rdi, r12
    call av_list_contains
    test eax, eax
    jnz 8f
2:  mov rdi, r15
    call av_json_key
    mov rdi, rbx
    mov esi, r14d
    call sqlite3_column_type@PLT
    cmp eax, 5
    je 5f
    cmp eax, 3
    jae 4f
    mov rdi, rbx                      # INTEGER / FLOAT: raw number
    mov esi, r14d
    call sqlite3_column_text@PLT
    push rax
    sub rsp, 8
    mov rdi, rbx
    mov esi, r14d
    call sqlite3_column_bytes@PLT
    add rsp, 8
    pop rdi
    movsxd rsi, eax
    call av_json_raw
    jmp 8f
4:  mov rdi, rbx
    mov esi, r14d
    call sqlite3_column_text@PLT
    push rax
    sub rsp, 8
    mov rdi, rbx
    mov esi, r14d
    call sqlite3_column_bytes@PLT
    add rsp, 8
    pop rdi
    movsxd rsi, eax
    mov rdx, r15
    call json_text_or_date
    jmp 8f
5:  call av_json_null
8:  inc r14d
    jmp 1b
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# write text (rdi,rsi) for column C string rdx, ISO-8601 for timestamps
json_text_or_date:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    cmp r12, 19
    jne 8f
    cmp byte ptr [rbx + 4], '-'
    jne 8f
    cmp byte ptr [rbx + 10], ' '
    jne 8f
    mov rdi, r13
    call av_strlen
    cmp rax, 3
    jb 8f
    cmp byte ptr [r13 + rax - 3], '_'
    jne 8f
    cmp word ptr [r13 + rax - 2], 0x7461    # "at"
    jne 8f
    mov edi, 32
    call av_alloc
    mov rdi, rax
    mov rsi, rbx
    mov ecx, 19
    rep movsb
    mov byte ptr [rax + 10], 'T'
    mov rcx, 0x30303030302e         # ".00000"
    mov [rax + 19], rcx
    mov word ptr [rax + 25], 0x5a30   # "0Z"
    mov rdi, rax
    mov esi, 27
    call av_json_str
    jmp 9f
8:  mov rdi, rbx
    mov rsi, r12
    call av_json_str
9:  pop r13
    pop r12
    pop rbx
    ret

# ----------------------------------------------------------- pagination ---
# (rax,rdx) = pg_base + "?page=" + rdi   (no string builder)
page_url:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov rdi, [rip + pg_base_l]
    add rdi, 32
    call av_alloc
    mov r12, rax
    mov rdi, rax
    mov rsi, [rip + pg_base_p]
    mov rcx, [rip + pg_base_l]
    rep movsb
    mov dword ptr [rdi], 0x6761703f      # "?pag"
    mov word ptr [rdi + 4], 0x3d65       # "e="
    lea rsi, [rdi + 6]
    mov rdi, rbx
    call av_itoa
    mov rdx, [rip + pg_base_l]
    lea rdx, [rdx + rax + 6]
    mov byte ptr [r12 + rdx], 0
    mov rax, r12
    add rsp, 8
    pop r12
    pop rbx
    ret

# work out page, per page, total, last page and offset for builder rdi
# (rsi = per page; 0 = the model's, ?per_page= may override up to 100)
paginate_calc:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    test r12, r12
    jnz 1f
    mov rax, [rbx + B_MODEL]
    mov r12, [rax + M_PERPAGE]
1:  cstr rdi, "per_page"
    call av_query
    test rax, rax
    jz 2f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test rax, rax
    jle 2f
    mov r12, rax
    cmp r12, 100
    jbe 2f
    mov r12d, 100
2:  test r12, r12
    jg 21f
    mov r12d, 15
21: mov [rip + pg_per], r12
    cstr rdi, "page"
    call av_query
    xor ecx, ecx
    test rax, rax
    jz 3f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    mov rcx, rax
3:  cmp rcx, 1
    jge 4f
    mov ecx, 1
4:  mov [rip + pg_page], rcx
    mov rdi, rbx
    call av_q_count
    mov [rip + pg_total], rax
    add rax, r12
    dec rax
    xor edx, edx
    div r12
    cmp rax, 1
    jge 5f
    mov eax, 1
5:  mov [rip + pg_last], rax
    mov rax, [rip + pg_page]
    dec rax
    imul rax, r12
    mov [rip + pg_offset], rax
    mov [rbx + B_OFFSET], rax
    mov [rbx + B_LIMIT], r12
    call av_path
    mov rdi, rax
    mov rsi, rdx
    call av_url
    mov [rip + pg_base_p], rax
    mov [rip + pg_base_l], rdx
    add rsp, 8
    pop r12
    pop rbx
    ret

# rax = 1 if page rdi belongs in the links window (both ends + current +-3)
in_window:
    mov rax, [rip + pg_last]
    cmp rax, 13
    jbe 1f
    cmp rdi, 2
    jbe 1f
    lea rcx, [rax - 1]
    cmp rdi, rcx
    jae 1f
    mov rax, rdi
    sub rax, [rip + pg_page]
    cqo
    xor rax, rdx
    sub rax, rdx
    cmp rax, 3
    jbe 1f
    xor eax, eax
    ret
1:  mov eax, 1
    ret

# json url for page rdi, or null when rdi is out of range
json_page_url:
    sub rsp, 8
    cmp rdi, 1
    jl 1f
    cmp rdi, [rip + pg_last]
    jg 1f
    call page_url
    mov rdi, rax
    mov rsi, rdx
    call av_json_str
    add rsp, 8
    ret
1:  call av_json_null
    add rsp, 8
    ret

# {"url": .., "label": .., "active": ..}   rdi = page (or 0 = none),
# rsi,rdx = label, rcx = active
json_link:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    call av_json_begin_obj
    cstr rdi, "url"
    call av_json_key
    mov rdi, rbx
    test rbx, rbx
    jnz 1f
    xor edi, edi
1:  call json_page_url
    cstr rdi, "label"
    call av_json_key
    mov rdi, r12
    mov rsi, r13
    call av_json_str
    cstr rdi, "active"
    call av_json_key
    mov rdi, r14
    call av_json_bool
    call av_json_end_obj
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Laravel's LengthAwarePaginator JSON for builder rdi, rsi = per page
.globl av_q_paginate_json
av_q_paginate_json:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    call paginate_calc
    call av_json_begin_obj
    cstr rdi, "current_page"
    call av_json_key
    mov rdi, [rip + pg_page]
    call av_json_int
    cstr rdi, "data"
    call av_json_key
    mov rdi, rbx
    xor esi, esi
    call q_json
    mov r12, rax                      # rows on this page
    cstr rdi, "first_page_url"
    call av_json_key
    mov edi, 1
    call json_page_url
    cstr rdi, "from"
    call av_json_key
    test r12, r12
    jz 1f
    mov rdi, [rip + pg_offset]
    inc rdi
    call av_json_int
    jmp 2f
1:  call av_json_null
2:  cstr rdi, "last_page"
    call av_json_key
    mov rdi, [rip + pg_last]
    call av_json_int
    cstr rdi, "last_page_url"
    call av_json_key
    mov rdi, [rip + pg_last]
    call json_page_url
    cstr rdi, "links"
    call av_json_key
    call av_json_begin_arr
    mov rdi, [rip + pg_page]          # &laquo; Previous
    dec rdi
    strlit rsi, rdx, "&laquo; Previous"
    xor ecx, ecx
    call json_link
    mov r13d, 1
    xor r15d, r15d                    # 1 after a "..." was written
3:  cmp r13, [rip + pg_last]
    jg 5f
    mov rdi, r13
    call in_window
    test eax, eax
    jnz 4f
    test r15d, r15d
    jnz 31f
    mov r15d, 1
    xor edi, edi
    strlit rsi, rdx, "..."
    xor ecx, ecx
    call json_link
31: inc r13
    jmp 3b
4:  xor r15d, r15d
    mov rdi, r13
    lea rsi, [rsp]
    call av_itoa
    mov rdi, rsp
    mov rsi, rax
    call av_dup
    mov rsi, rax
    xor ecx, ecx
    cmp r13, [rip + pg_page]
    sete cl
    mov rdi, r13
    call json_link
    inc r13
    jmp 3b
5:  mov rdi, [rip + pg_page]          # Next &raquo;
    inc rdi
    strlit rsi, rdx, "Next &raquo;"
    xor ecx, ecx
    call json_link
    call av_json_end_arr
    cstr rdi, "next_page_url"
    call av_json_key
    mov rdi, [rip + pg_page]
    inc rdi
    call json_page_url
    cstr rdi, "path"
    call av_json_key
    mov rdi, [rip + pg_base_p]
    mov rsi, [rip + pg_base_l]
    call av_json_str
    cstr rdi, "per_page"
    call av_json_key
    mov rdi, [rip + pg_per]
    call av_json_int
    cstr rdi, "prev_page_url"
    call av_json_key
    mov rdi, [rip + pg_page]
    dec rdi
    call json_page_url
    cstr rdi, "to"
    call av_json_key
    test r12, r12
    jz 6f
    mov rdi, [rip + pg_offset]
    add rdi, r12
    call av_json_int
    jmp 7f
6:  call av_json_null
7:  cstr rdi, "total"
    call av_json_key
    mov rdi, [rip + pg_total]
    call av_json_int
    call av_json_end_obj
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ------------------------------------------------------ view pagination ---
# view var "<pg name>.<suffix>" = (rsi,rdx); rdi = suffix C string; r15 = name
set_pvar:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call av_sb_reset
    mov rdi, r15
    call av_sb_cstr
    mov dil, '.'
    call av_sb_char
    mov rdi, rbx
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    mov rsi, r12
    mov rdx, r13
    call av_view_with
    pop r13
    pop r12
    pop rbx
    ret

set_pvar_int:     # rdi = suffix, rsi = number
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov edi, 24
    call av_alloc
    push rax
    sub rsp, 8
    mov rdi, r12
    mov rsi, rax
    call av_itoa
    mov rdx, rax
    add rsp, 8
    pop rsi
    mov rdi, rbx
    call set_pvar
    add rsp, 8
    pop r12
    pop rbx
    ret

set_pvar_bool:    # rdi = suffix, esi = flag
    lea rdx, [rip + one_txt]
    xor ecx, ecx
    test esi, esi
    cmovz rdx, rcx
    mov rsi, rdx
    setnz dl
    movzx edx, dl
    jmp set_pvar

set_pvar_url:     # rdi = suffix, rsi = page (null when out of range)
    push rbx
    mov rbx, rdi
    cmp rsi, 1
    jl 1f
    cmp rsi, [rip + pg_last]
    jg 1f
    mov rdi, rsi
    call page_url
    mov rsi, rax
    mov rdi, rbx
    pop rbx
    jmp set_pvar
1:  mov rdi, rbx
    xor esi, esi
    xor edx, edx
    pop rbx
    jmp set_pvar

.section .rodata
one_txt: .ascii "1"
.text

# av_view_paginate(rdi = collection name, rsi = builder, rdx = per page)
# The page's rows become collection <name>; $name->total(), currentPage(),
# lastPage(), perPage(), firstItem(), lastItem(), hasPages(), hasMorePages(),
# onFirstPage(), nextPageUrl(), previousPageUrl() and {!! $name->links() !!}
.globl av_view_paginate
av_view_paginate:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov r15, rdi
    mov rbx, rsi
    mov rdi, rsi
    mov rsi, rdx
    call paginate_calc
    mov rdi, rbx
    cstr rsi, "*"
    mov edx, 3
    call build_sql
    mov rsi, rax
    mov rdi, r15
    call av_view_collection_binds
    # rows on this page
    mov r12, [rip + pg_total]
    sub r12, [rip + pg_offset]
    jge 1f
    xor r12d, r12d
1:  cmp r12, [rip + pg_per]
    jbe 2f
    mov r12, [rip + pg_per]
2:  cstr rdi, "total"
    mov rsi, [rip + pg_total]
    call set_pvar_int
    cstr rdi, "currentPage"
    mov rsi, [rip + pg_page]
    call set_pvar_int
    cstr rdi, "lastPage"
    mov rsi, [rip + pg_last]
    call set_pvar_int
    cstr rdi, "perPage"
    mov rsi, [rip + pg_per]
    call set_pvar_int
    cstr rdi, "count"
    mov rsi, r12
    call set_pvar_int
    test r12, r12
    jz 3f
    cstr rdi, "firstItem"
    mov rsi, [rip + pg_offset]
    inc rsi
    call set_pvar_int
    cstr rdi, "lastItem"
    mov rsi, [rip + pg_offset]
    add rsi, r12
    call set_pvar_int
3:  xor esi, esi
    cmp qword ptr [rip + pg_last], 1
    setg sil
    cstr rdi, "hasPages"
    call set_pvar_bool
    mov rax, [rip + pg_page]
    xor esi, esi
    cmp rax, [rip + pg_last]
    setl sil
    cstr rdi, "hasMorePages"
    call set_pvar_bool
    xor esi, esi
    cmp qword ptr [rip + pg_page], 1
    setle sil
    cstr rdi, "onFirstPage"
    call set_pvar_bool
    cstr rdi, "nextPageUrl"
    mov rsi, [rip + pg_page]
    inc rsi
    call set_pvar_url
    cstr rdi, "previousPageUrl"
    mov rsi, [rip + pg_page]
    dec rsi
    call set_pvar_url
    # links(): a small <nav> (empty when everything fits on one page)
    cmp qword ptr [rip + pg_last], 1
    jle 9f
    call av_sb_reset
    cstr rdi, "<nav role=\"navigation\" aria-label=\"Pagination Navigation\" class=\"pagination\">"
    call av_sb_cstr
    mov rdi, [rip + pg_page]
    dec rdi
    cstr rsi, "&laquo; Previous"
    call sb_page_link
    mov r13d, 1
    xor r14d, r14d
4:  cmp r13, [rip + pg_last]
    jg 6f
    mov rdi, r13
    call in_window
    test eax, eax
    jnz 5f
    test r14d, r14d
    jnz 41f
    mov r14d, 1
    cstr rdi, "<span aria-disabled=\"true\">...</span>"
    call av_sb_cstr
41: inc r13
    jmp 4b
5:  xor r14d, r14d
    cmp r13, [rip + pg_page]
    jne 51f
    cstr rdi, "<span aria-current=\"page\">"
    call av_sb_cstr
    mov rdi, r13
    call av_sb_int
    cstr rdi, "</span>"
    call av_sb_cstr
    jmp 52f
51: mov rdi, r13
    xor esi, esi
    call sb_page_link
52: inc r13
    jmp 4b
6:  mov rdi, [rip + pg_page]
    inc rdi
    cstr rsi, "Next &raquo;"
    call sb_page_link
    cstr rdi, "</nav>"
    call av_sb_cstr
    call av_sb_finish
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "links"
    mov rsi, [rsp]
    mov rdx, [rsp + 8]
    call set_pvar
9:  add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# append <a href="page url">label</a> (rsi = label C string, 0 = the page
# number) or a disabled <span> when page rdi is out of range
sb_page_link:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    cmp rbx, 1
    jl 8f
    cmp rbx, [rip + pg_last]
    jg 8f
    cstr rdi, "<a href=\""
    call av_sb_cstr
    mov rdi, rbx
    call page_url
    mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
    cstr rdi, "\">"
    call av_sb_cstr
    test r12, r12
    jz 1f
    mov rdi, r12
    call av_sb_cstr
    jmp 2f
1:  mov rdi, rbx
    call av_sb_int
2:  cstr rdi, "</a>"
    call av_sb_cstr
    jmp 9f
8:  cstr rdi, "<span aria-disabled=\"true\">"
    call av_sb_cstr
    mov rdi, r12
    call av_sb_cstr
    cstr rdi, "</span>"
    call av_sb_cstr
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# ------------------------------------------------------- writes ----------
# rax = rows changed. Soft-deleting models get deleted_at set instead.
.globl av_q_delete
av_q_delete:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r15, [rbx + B_MODEL]
    mov rdi, rbx
    cstr rsi, "id"
    mov edx, 3
    call build_sql
    mov r12, rax
    mov r13, rdx
    mov r14, rcx
    call av_sb_reset
    test qword ptr [r15 + M_FLAGS], F_SOFT
    jz 1f
    cstr rdi, "UPDATE "
    call av_sb_cstr
    mov rdi, [r15 + M_TABLE]
    call av_sb_cstr
    cstr rdi, " SET deleted_at = CURRENT_TIMESTAMP"
    call av_sb_cstr
    jmp 2f
1:  cstr rdi, "DELETE FROM "
    call av_sb_cstr
    mov rdi, [r15 + M_TABLE]
    call av_sb_cstr
2:  cstr rdi, " WHERE id IN ("
    call av_sb_cstr
    mov rdi, r12
    call av_sb_cstr
    mov dil, ')'
    call av_sb_char
    call av_sb_finish
    mov rdi, rax
    mov rsi, r13
    mov rdx, r14
    call av_db_run
    mov rax, rdx
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_q_update_one(rdi = b, rsi = column, rdx,rcx = value) -> rax = rows
# (also touches updated_at on models with timestamps)
.globl av_q_update_one
av_q_update_one:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov [rsp], rdx
    mov [rsp + 8], rcx
    mov rdi, rsi
    call check_ident
    mov rdi, rbx
    cstr rsi, "id"
    mov edx, 3
    call build_sql
    mov r13, rax
    mov r14, rdx
    mov r15, rcx
    lea rdi, [rcx * 8 + 8]            # binds: the value, then the query's
    shl rdi, 1
    call av_alloc
    mov rbp, rax
    mov rcx, [rsp]
    mov [rbp], rcx
    mov rcx, [rsp + 8]
    mov [rbp + 8], rcx
    lea rdi, [rbp + 16]
    mov rsi, r14
    mov rcx, r15
    shl rcx, 4
    rep movsb
    call av_sb_reset
    cstr rdi, "UPDATE "
    call av_sb_cstr
    mov rax, [rbx + B_MODEL]
    mov rdi, [rax + M_TABLE]
    call av_sb_cstr
    cstr rdi, " SET "
    call av_sb_cstr
    mov rdi, r12
    call av_sb_cstr
    cstr rdi, " = ?"
    call av_sb_cstr
    mov rax, [rbx + B_MODEL]
    test qword ptr [rax + M_FLAGS], F_TIMESTAMPS
    jz 1f
    cstr rdi, ", updated_at = CURRENT_TIMESTAMP"
    call av_sb_cstr
1:  cstr rdi, " WHERE id IN ("
    call av_sb_cstr
    mov rdi, r13
    call av_sb_cstr
    mov dil, ')'
    call av_sb_char
    call av_sb_finish
    mov rdi, rax
    mov rsi, rbp
    lea rdx, [r15 + 1]
    call av_db_run
    mov rax, rdx
    add rsp, 24
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# --------------------------------------------------------- transactions ---
.globl av_db_begin
av_db_begin:
    cstr rdi, "BEGIN IMMEDIATE"
    jmp av_db_exec
.globl av_db_commit
av_db_commit:
    cstr rdi, "COMMIT"
    jmp av_db_exec
.globl av_db_rollback
av_db_rollback:
    cstr rdi, "ROLLBACK"
    jmp av_db_exec

# DB::transaction: call rdi; COMMIT if it returns eax = 0, else ROLLBACK.
# Returns the callback's eax.
.globl av_db_transaction
av_db_transaction:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    call av_db_begin
    call rbx
    mov r12d, eax
    test eax, eax
    jnz 1f
    call av_db_commit
    jmp 2f
1:  call av_db_rollback
2:  mov eax, r12d
    add rsp, 8
    pop r12
    pop rbx
    ret

# ----------------------------------------------- resource controllers -----
# 422 {"message": <last SQL error>}
db_error_422:
    sub rsp, 8
    mov edi, 422
    call av_status
    call av_out_reset
    call av_json_header
    call av_json_begin_obj
    cstr rdi, "message"
    call av_json_key
    mov rdi, [rip + av_db_last_error]
    call av_strlen
    mov rsi, rax
    mov rdi, [rip + av_db_last_error]
    call av_json_str
    call av_json_end_obj
    add rsp, 8
    ret

# 404 "No query results for model [App\Models\Post] 5"
not_found:
    push rbx
    mov rbx, rdi
    call av_sb_reset
    cstr rdi, "No query results for model ["
    call av_sb_cstr
    mov rdi, [rbx + M_CLASS]
    call av_sb_cstr
    cstr rdi, "] "
    call av_sb_cstr
    cstr rdi, "id"
    call av_param
    mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
    call av_sb_finish
    mov rsi, rax
    mov edi, 404
    call av_abort_msg
    pop rbx
    ret

# builder for model rdi narrowed to route parameter {id}
find_by_param:
    push rbx
    mov rbx, rdi
    call av_model_query
    mov rbx, rax
    cstr rdi, "id"
    call av_param
    mov rcx, rdx
    mov rdx, rax
    mov rdi, rbx
    cstr rsi, "id"
    call av_q_where_eq
    mov rax, rbx
    pop rbx
    ret

# ?include=author,posts -> eager loads. eax = 0 (400 sent) for unknown ones
apply_includes:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    cstr rdi, "include"
    call av_query
    test rax, rax
    jz 8f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov r12, rax
    mov r13, rax
1:  cmp byte ptr [r13], 0
    je 7f
    mov rdi, r13
    call list_next
    mov r13, rcx
    test rdx, rdx
    jz 1b
    mov r14, rax
    mov r15, rdx
    mov rdi, [rbx + B_MODEL]
    mov rsi, rax
    call find_relation
    test rax, rax
    jnz 1b
    call av_sb_reset                  # RelationNotFoundException
    cstr rdi, "Call to undefined relationship ["
    call av_sb_cstr
    mov rdi, r14
    mov rsi, r15
    call av_sb_mem
    cstr rdi, "] on model ["
    call av_sb_cstr
    mov rax, [rbx + B_MODEL]
    mov rdi, [rax + M_CLASS]
    call av_sb_cstr
    cstr rdi, "]."
    call av_sb_cstr
    call av_sb_finish
    mov rsi, rax
    mov edi, 400
    call av_abort_msg
    xor eax, eax
    jmp 9f
7:  mov [rbx + B_WITH], r12
8:  mov eax, 1
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ?sort=title / ?sort=-created_at among the model's sortable columns
apply_sort:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    cstr rdi, "sort"
    call av_query
    test rax, rax
    jz 8f
    xor ecx, ecx
    test rdx, rdx
    jz 8f
    cmp byte ptr [rax], '-'
    jne 1f
    inc rax
    dec rdx
    mov ecx, 1
1:  mov [rbx + B_DESC], rcx
    mov r12, rax
    mov r13, rdx
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "id"
    call av_streq_cstr
    test eax, eax
    jnz 2f
    mov rax, [rbx + B_MODEL]
    mov rdi, [rax + M_SORT]
    mov rsi, r12
    mov rdx, r13
    call av_list_contains
    test eax, eax
    jz 7f
2:  mov rdi, r12
    mov rsi, r13
    call av_dup
    mov [rbx + B_ORDER], rax
    jmp 8f
7:  call av_sb_reset
    cstr rdi, "Invalid sort column ["
    call av_sb_cstr
    mov rdi, r12
    mov rsi, r13
    call av_sb_mem
    cstr rdi, "]."
    call av_sb_cstr
    call av_sb_finish
    mov rsi, rax
    mov edi, 400
    call av_abort_msg
    xor eax, eax
    jmp 9f
8:  mov eax, 1
9:  pop r13
    pop r12
    pop rbx
    ret

# eax = 1 if the model has no owner column or the row (builder rdi) belongs
# to the current user; otherwise a 403 is made and eax = 0
owner_check:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov rax, [rbx + B_MODEL]
    mov rsi, [rax + M_OWNER]
    cmp byte ptr [rsi], 0
    je 8f
    call av_q_value
    test rax, rax
    jz 7f
    mov r12, rax
    mov r13, rdx
    call av_auth_id
    test rax, rax
    jz 7f
    mov rdi, rax
    mov rsi, rdx
    mov rdx, r12
    mov rcx, r13
    call av_streq
    test eax, eax
    jnz 8f
7:  mov edi, 403
    cstr rsi, "This action is unauthorized."
    call av_abort_msg
    xor eax, eax
    jmp 9f
8:  mov eax, 1
9:  pop r13
    pop r12
    pop rbx
    ret

# GET /resource  -> paginated JSON (?page, ?per_page, ?sort, ?include)
.globl av_model_index
av_model_index:
    push rbx
    call av_json_header
    call av_model_query
    mov rbx, rax
    mov rdi, rax
    call apply_includes
    test eax, eax
    jz 9f
    mov rdi, rbx
    call apply_sort
    test eax, eax
    jz 9f
    mov rdi, rbx
    xor esi, esi
    call av_q_paginate_json
9:  pop rbx
    ret

# GET /resource/{id}
.globl av_model_show
av_model_show:
    push rbx
    push r12
    sub rsp, 8
    mov r12, rdi
    call av_json_header
    mov rdi, r12
    call find_by_param
    mov rbx, rax
    mov rdi, rax
    call apply_includes
    test eax, eax
    jz 9f
    mov rdi, rbx
    call av_q_first_json
    test rax, rax
    jnz 9f
    mov rdi, r12
    call not_found
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# rules for PATCH: every field gets "sometimes|" so absent ones are skipped
sometimes_rules:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12d, 1
    call av_sb_reset
1:  movzx edi, byte ptr [rbx]
    test dil, dil
    jz 9f
    call av_sb_char
    movzx eax, byte ptr [rbx]
    inc rbx
    cmp al, ';'
    jne 2f
    mov r12d, 1
    jmp 1b
2:  cmp al, ':'
    jne 1b
    test r12d, r12d
    jz 1b
    xor r12d, r12d
    cstr rdi, "sometimes|"
    call av_sb_cstr
    jmp 1b
9:  call av_sb_finish
    add rsp, 8
    pop r12
    pop rbx
    ret

# collect fillable columns present in the input: rdi = model, rsi = names
# out (C string ptrs), rdx = binds out -> rax = count
collect_fillable:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 8
    mov rbx, rsi
    mov rbp, rdx
    mov r13, [rdi + M_FILL]
    xor r12d, r12d
1:  cmp byte ptr [r13], 0
    je 9f
    cmp r12, MAX_FIELDS - 2
    jae 9f
    mov rdi, r13
    call list_next
    mov r13, rcx
    test rdx, rdx
    jz 1b
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov r14, rax
    mov rdi, rax
    call check_ident
    mov rdi, r14
    call av_input
    test rax, rax
    jz 1b
    mov [rbx + r12*8], r14
    mov rcx, r12
    shl rcx, 4
    mov [rbp + rcx], rax
    mov [rbp + rcx + 8], rdx
    inc r12
    jmp 1b
9:  mov rax, r12
    add rsp, 8
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# POST /resource
.globl av_model_store
av_model_store:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 8
    mov rbx, rdi
    call av_json_header
    mov rdi, [rbx + M_RULES]
    cmp byte ptr [rdi], 0
    je 1f
    call av_validate
    test eax, eax
    jz .Lst_ret
1:  mov edi, MAX_FIELDS * 8
    call av_alloc
    mov r13, rax                      # column names
    mov edi, MAX_FIELDS * 16
    call av_alloc
    mov rbp, rax                      # binds
    mov rdi, rbx
    mov rsi, r13
    mov rdx, rbp
    call collect_fillable
    mov r12, rax
    mov rax, [rbx + M_OWNER]          # the owner is the current user
    cmp byte ptr [rax], 0
    je 2f
    call av_auth_id
    test rax, rax
    jz 2f
    mov rcx, [rbx + M_OWNER]
    mov [r13 + r12*8], rcx
    mov rcx, r12
    shl rcx, 4
    mov [rbp + rcx], rax
    mov [rbp + rcx + 8], rdx
    inc r12
2:  call av_sb_reset
    cstr rdi, "INSERT INTO "
    call av_sb_cstr
    mov rdi, [rbx + M_TABLE]
    call av_sb_cstr
    mov r14, [rbx + M_FLAGS]
    and r14, F_TIMESTAMPS
    test r12, r12
    jnz 3f
    test r14, r14
    jnz 3f
    cstr rdi, " DEFAULT VALUES"
    call av_sb_cstr
    jmp 6f
3:  cstr rdi, " ("
    call av_sb_cstr
    xor r15d, r15d
31: cmp r15, r12
    jae 32f
    test r15, r15
    jz 311f
    cstr rdi, ", "
    call av_sb_cstr
311:mov rdi, [r13 + r15*8]
    call av_sb_cstr
    inc r15
    jmp 31b
32: test r14, r14
    jz 33f
    test r12, r12
    jz 321f
    cstr rdi, ", "
    call av_sb_cstr
321:cstr rdi, "created_at, updated_at"
    call av_sb_cstr
33: cstr rdi, ") VALUES ("
    call av_sb_cstr
    xor r15d, r15d
4:  cmp r15, r12
    jae 5f
    test r15, r15
    jz 41f
    cstr rdi, ", "
    call av_sb_cstr
41: mov dil, '?'
    call av_sb_char
    inc r15
    jmp 4b
5:  test r14, r14
    jz 51f
    test r12, r12
    jz 50f
    cstr rdi, ", "
    call av_sb_cstr
50: cstr rdi, "CURRENT_TIMESTAMP, CURRENT_TIMESTAMP"
    call av_sb_cstr
51: mov dil, ')'
    call av_sb_char
6:  call av_sb_finish
    mov rdi, rax
    mov rsi, rbp
    mov rdx, r12
    call av_db_run
    test rax, rax
    jz 7f
    call db_error_422
    jmp .Lst_ret
7:  mov edi, 201
    call av_status
    call av_db_last_id
    mov r12, rax
    mov edi, 24
    call av_alloc
    mov r13, rax
    mov rdi, r12
    mov rsi, rax
    call av_itoa
    mov r14, rax
    mov rdi, rbx
    call av_model_query
    mov r15, rax
    mov rdi, rax
    cstr rsi, "id"
    mov rdx, r13
    mov rcx, r14
    call av_q_where_eq
    mov rdi, r15
    call av_q_first_json
.Lst_ret:
    add rsp, 8
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# PUT/PATCH /resource/{id}  (only fillable columns present in the input)
.globl av_model_update
av_model_update:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 8
    mov rbx, rdi
    call av_json_header
    mov rdi, rbx
    call find_by_param
    mov r15, rax
    mov rdi, rax
    call av_q_count
    test rax, rax
    jnz 1f
    mov rdi, rbx
    call not_found
    jmp .Lup_ret
1:  mov rdi, r15
    call owner_check
    test eax, eax
    jz .Lup_ret
    mov rdi, [rbx + M_RULES]
    cmp byte ptr [rdi], 0
    je 2f
    call sometimes_rules
    mov rdi, rax
    call av_validate
    test eax, eax
    jz .Lup_ret
2:  mov edi, MAX_FIELDS * 8
    call av_alloc
    mov r13, rax
    mov edi, MAX_FIELDS * 16
    call av_alloc
    mov rbp, rax
    mov rdi, rbx
    mov rsi, r13
    mov rdx, rbp
    call collect_fillable
    mov r12, rax
    test r12, r12
    jz 8f                             # nothing dirty: nothing to save
    call av_sb_reset
    cstr rdi, "UPDATE "
    call av_sb_cstr
    mov rdi, [rbx + M_TABLE]
    call av_sb_cstr
    cstr rdi, " SET "
    call av_sb_cstr
    xor r14d, r14d
3:  cmp r14, r12
    jae 4f
    test r14, r14
    jz 31f
    cstr rdi, ", "
    call av_sb_cstr
31: mov rdi, [r13 + r14*8]
    call av_sb_cstr
    cstr rdi, " = ?"
    call av_sb_cstr
    inc r14
    jmp 3b
4:  test qword ptr [rbx + M_FLAGS], F_TIMESTAMPS
    jz 5f
    cstr rdi, ", updated_at = CURRENT_TIMESTAMP"
    call av_sb_cstr
5:  cstr rdi, " WHERE id = ?"
    call av_sb_cstr
    cstr rdi, "id"
    call av_param
    mov rcx, r12
    shl rcx, 4
    mov [rbp + rcx], rax
    mov [rbp + rcx + 8], rdx
    call av_sb_finish
    mov rdi, rax
    mov rsi, rbp
    lea rdx, [r12 + 1]
    call av_db_run
    test rax, rax
    jz 8f
    call db_error_422
    jmp .Lup_ret
8:  mov rdi, rbx
    call find_by_param
    mov rdi, rax
    call av_q_first_json
.Lup_ret:
    add rsp, 8
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# DELETE /resource/{id} -> 204 (soft delete when the model has deleted_at)
.globl av_model_destroy
av_model_destroy:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    call av_json_header
    mov rdi, rbx
    call find_by_param
    mov r12, rax
    mov rdi, rax
    call av_q_count
    test rax, rax
    jnz 1f
    mov rdi, rbx
    call not_found
    jmp 9f
1:  mov rdi, r12
    call owner_check
    test eax, eax
    jz 9f
    mov rdi, r12
    call av_q_delete
    mov edi, 204
    call av_status
9:  add rsp, 8
    pop r12
    pop rbx
    ret
