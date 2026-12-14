# ============================================================================
#  db.s - SQLite access, Eloquent-style models, migrations, seeding
#  Binds are arrays of {ptr, len} pairs; ptr = 0 binds NULL.
# ============================================================================
.include "asmvel.inc"

.weak av_otel_db_span_begin
.weak av_otel_db_span_end

.equ MAX_COLS,  16
.equ MAX_MIGRATIONS, 256
.equ DB_DRV_SQLITE, 0
.equ DB_DRV_MYSQL,  1
.equ DB_DRV_PGSQL,  2
.equ RES_DRIVER,    0
.equ RES_NCOLS,     8
.equ RES_NROWS,     16
.equ RES_CUR,       24
.equ RES_NAMES,     32
.equ RES_TYPES,     40
.equ RES_CELLS,     48

.bss
.balign 16
dents:      .skip 32768
mig_names:  .skip MAX_MIGRATIONS * 8
col_ptrs:   .skip MAX_COLS * 16
binds_buf:  .skip (MAX_COLS + 1) * 16

.data
.balign 8
db_handle:          .quad 0
db_drv:             .quad -1          # -1 = uninitialized, 0=sqlite, 1=mysql, 2=pgsql
db_sqlite_override: .quad 0           # non-zero when av_db_use() selects a named/dynamic SQLite path
.globl av_db_last_error
av_db_last_error: .quad empty_str

.section .rodata
empty_str: .asciz ""
mig_table_sql:
    .asciz "CREATE TABLE IF NOT EXISTS migrations (id INTEGER PRIMARY KEY AUTOINCREMENT, migration TEXT NOT NULL UNIQUE, batch INTEGER NOT NULL)"
mig_table_mysql:
    .asciz "CREATE TABLE IF NOT EXISTS migrations (id BIGINT AUTO_INCREMENT PRIMARY KEY, migration VARCHAR(255) NOT NULL UNIQUE, batch INT NOT NULL)"
mig_table_pgsql:
    .asciz "CREATE TABLE IF NOT EXISTS migrations (id SERIAL PRIMARY KEY, migration VARCHAR(255) NOT NULL UNIQUE, batch INTEGER NOT NULL)"
mig_dir:    .asciz "database/migrations"

.text
# ---------------------------------------------------------- driver detect --
# rax = 0 (sqlite) | 1 (mysql) | 2 (pgsql)
.globl av_db_driver
av_db_driver:
    mov rax, [rip + db_drv]
    test rax, rax
    jns 9f
    push rbx
    push r12
    sub rsp, 8
    cstr rdi, "DB_CONNECTION"
    call av_env
    test rdx, rdx
    jz .Ldd_url
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "mysql"
    call av_streq_cstr
    test eax, eax
    jnz .Ldd_mysql
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "mariadb"
    call av_streq_cstr
    test eax, eax
    jnz .Ldd_mysql
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "pgsql"
    call av_streq_cstr
    test eax, eax
    jnz .Ldd_pgsql
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "postgres"
    call av_streq_cstr
    test eax, eax
    jnz .Ldd_pgsql
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "postgresql"
    call av_streq_cstr
    test eax, eax
    jnz .Ldd_pgsql
    jmp .Ldd_sqlite
.Ldd_url:
    cstr rdi, "DATABASE_URL"
    call av_env
    test rdx, rdx
    jz .Ldd_sqlite
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "mysql://"
    call av_starts_with
    test eax, eax
    jnz .Ldd_mysql
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "postgres://"
    call av_starts_with
    test eax, eax
    jnz .Ldd_pgsql
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "postgresql://"
    call av_starts_with
    test eax, eax
    jnz .Ldd_pgsql
.Ldd_sqlite:
    mov qword ptr [rip + db_drv], DB_DRV_SQLITE
    xor eax, eax
    jmp .Ldd_done
.Ldd_mysql:
    mov qword ptr [rip + db_drv], DB_DRV_MYSQL
    mov eax, DB_DRV_MYSQL
    jmp .Ldd_done
.Ldd_pgsql:
    mov qword ptr [rip + db_drv], DB_DRV_PGSQL
    mov eax, DB_DRV_PGSQL
.Ldd_done:
    add rsp, 8
    pop r12
    pop rbx
9:  ret

# ---------------------------------------------------- unified AVStmt API --
# av_stmt_step(rdi = AVStmt*) -> eax = SQLITE_ROW (100) or SQLITE_DONE (101)
.globl av_stmt_step
av_stmt_step:
    cmp qword ptr [rdi + RES_DRIVER], 0
    jne 1f
    mov rdi, [rdi + RES_NCOLS]        # wrapped sqlite3_stmt*
    jmp sqlite3_step@PLT
1:  mov rax, [rdi + RES_CUR]
    inc rax
    mov [rdi + RES_CUR], rax
    cmp rax, [rdi + RES_NROWS]
    jb 2f
    mov eax, SQLITE_DONE
    ret
2:  mov eax, SQLITE_ROW
    ret

.globl av_stmt_finalize
av_stmt_finalize:
    test rdi, rdi
    jz 1f
    cmp qword ptr [rdi + RES_DRIVER], 0
    jne 1f
    mov rdi, [rdi + RES_NCOLS]
    jmp sqlite3_finalize@PLT
1:  ret

.globl av_stmt_col_count
av_stmt_col_count:
    cmp qword ptr [rdi + RES_DRIVER], 0
    jne 1f
    mov rdi, [rdi + RES_NCOLS]
    jmp sqlite3_column_count@PLT
1:  mov rax, [rdi + RES_NCOLS]
    ret

.globl av_stmt_col_name
av_stmt_col_name:
    cmp qword ptr [rdi + RES_DRIVER], 0
    jne 1f
    mov rdi, [rdi + RES_NCOLS]
    jmp sqlite3_column_name@PLT
1:  mov rax, [rdi + RES_NAMES]
    movsxd rcx, esi
    mov rax, [rax + rcx*8]
    ret

.globl av_stmt_col_type
av_stmt_col_type:
    cmp qword ptr [rdi + RES_DRIVER], 0
    jne 1f
    mov rdi, [rdi + RES_NCOLS]
    jmp sqlite3_column_type@PLT
1:  mov rax, [rdi + RES_CUR]
    imul rax, [rdi + RES_NCOLS]
    movsxd rcx, esi
    add rax, rcx
    shl rax, 4
    add rax, [rdi + RES_CELLS]
    cmp qword ptr [rax], 0
    je 2f
    mov rdx, [rdi + RES_TYPES]
    movzx eax, byte ptr [rdx + rcx]
    ret
2:  mov eax, 5                        # NULL
    ret

.globl av_stmt_col_text
av_stmt_col_text:
    cmp qword ptr [rdi + RES_DRIVER], 0
    jne 1f
    mov rdi, [rdi + RES_NCOLS]
    jmp sqlite3_column_text@PLT
1:  mov rax, [rdi + RES_CUR]
    imul rax, [rdi + RES_NCOLS]
    movsxd rcx, esi
    add rax, rcx
    shl rax, 4
    add rax, [rdi + RES_CELLS]
    mov rax, [rax]
    ret

.globl av_stmt_col_bytes
av_stmt_col_bytes:
    cmp qword ptr [rdi + RES_DRIVER], 0
    jne 1f
    mov rdi, [rdi + RES_NCOLS]
    jmp sqlite3_column_bytes@PLT
1:  mov rax, [rdi + RES_CUR]
    imul rax, [rdi + RES_NCOLS]
    movsxd rcx, esi
    add rax, rcx
    shl rax, 4
    add rax, [rdi + RES_CELLS]
    mov rax, [rax + 8]
    ret

.globl av_stmt_col_int64
av_stmt_col_int64:
    cmp qword ptr [rdi + RES_DRIVER], 0
    jne 1f
    mov rdi, [rdi + RES_NCOLS]
    jmp sqlite3_column_int64@PLT
1:  mov rax, [rdi + RES_CUR]
    imul rax, [rdi + RES_NCOLS]
    movsxd rcx, esi
    add rax, rcx
    shl rax, 4
    add rax, [rdi + RES_CELLS]
    mov rdi, [rax]
    mov rsi, [rax + 8]
    test rdi, rdi
    jz 2f
    jmp av_atoi
2:  xor eax, eax
    ret

# Create migrations table using driver-appropriate DDL
ensure_mig_table:
    sub rsp, 8
    call av_db_driver
    cmp eax, DB_DRV_MYSQL
    je 1f
    cmp eax, DB_DRV_PGSQL
    je 2f
    lea rdi, [rip + mig_table_sql]
    jmp 3f
1:  lea rdi, [rip + mig_table_mysql]
    jmp 3f
2:  lea rdi, [rip + mig_table_pgsql]
3:  call av_db_exec
    add rsp, 8
    ret
# ---------------------------------------------------------- connection ----
.globl av_db
av_db:
    mov rax, [rip + db_handle]
    test rax, rax
    jz 1f
    ret
1:  push rbx
    push r12
    push r13
    mov rax, [rip + db_sqlite_override]
    test rax, rax
    jnz .Ldb_have_path
    cstr rdi, "DB_DATABASE"
    cstr rsi, "database/database.sqlite"
    call av_env_or
.Ldb_have_path:
    mov rbx, rax                      # db path C-string
    # Ensure parent directory exists if path contains '/' (e.g. database/database.sqlite)
    mov rdi, rbx
    call av_strlen
    mov r12, rax                      # len
    mov r13, r12
10: test r13, r13
    jz 12f
    dec r13
    cmp byte ptr [rbx + r13], '/'
    jne 10b
    test r13, r13
    jz 12f
    mov rdi, rbx
    mov rsi, r13
    call av_dup                       # NUL-terminated parent dir in arena
    mov rdi, rax
    call av_mkdir_p
12: mov rdi, rbx
    lea rsi, [rip + db_handle]
    mov edx, 6                        # READWRITE | CREATE
    xor ecx, ecx
    call sqlite3_open_v2@PLT
    test eax, eax
    jnz 2f
    mov rdi, [rip + db_handle]
    mov esi, 5000
    call sqlite3_busy_timeout@PLT
    cstr rdi, "PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON; PRAGMA synchronous=NORMAL;"
    call av_db_exec
    mov rax, [rip + db_handle]
    pop r13
    pop r12
    pop rbx
    ret
2:  cstr rdi, "cannot open the SQLite database"
    jmp av_panic

# Swap active DB driver, SQLite handle, and SQLite path override without .env.
# rdi = new_drv (-1=auto/env, 0=sqlite, 1=mysql, 2=pgsql), rsi = new_sqlite_handle,
# rdx = sqlite_path_override (C-string or 0) -> rax = previous sqlite3* handle.
.globl av_db_swap_state
av_db_swap_state:
    mov rax, [rip + db_handle]
    mov [rip + db_drv], rdi
    mov [rip + db_handle], rsi
    mov [rip + db_sqlite_override], rdx
    ret

# forget an inherited connection after fork() (the child opens its own)
.globl av_db_forget
av_db_forget:
    sub rsp, 8
    mov qword ptr [rip + db_handle], 0
    call av_mysql_forget
    call av_pgsql_forget
.weak av_redis_forget
    lea rax, [rip + av_redis_forget]
    test rax, rax
    jz 1f
    call rax
1:  add rsp, 8
    ret

# copy sqlite3_errmsg into av_db_last_error
save_error:
    push rbx
    call av_db
    mov rdi, rax
    call sqlite3_errmsg@PLT
    mov rbx, rax
    mov rdi, rax
    call av_strlen
    mov rsi, rax
    mov rdi, rbx
    call av_dup
    mov [rip + av_db_last_error], rax
    pop rbx
    ret

# rax = 0 ok / error code  <- av_db_exec(rdi = SQL C string, may hold several statements)
.globl av_db_exec
av_db_exec:
    push rbx
    push r12
    push r13
    sub rsp, 16                       # [0]=errmsg, [8]=otel_start_us
    mov rbx, rdi
    mov qword ptr [rsp + 8], 0
    mov rax, [rip + av_otel_db_span_begin@GOTPCREL]
    test rax, rax
    jz 99f
    cstr rdi, "db.sql"
    call rax
    mov [rsp + 8], rax
99: call av_db_driver
    cmp eax, DB_DRV_MYSQL
    jne 10f
    mov rdi, rbx
    call av_mysql_exec
    mov r12, rax
    jmp 9f
10: cmp eax, DB_DRV_PGSQL
    jne 11f
    mov rdi, rbx
    call av_pgsql_exec
    mov r12, rax
    jmp 9f
11: call av_db
    mov rdi, rax
    mov rsi, rbx
    xor edx, edx
    xor ecx, ecx
    lea r8, [rsp]
    mov qword ptr [rsp], 0
    call sqlite3_exec@PLT
    mov r12, rax
    test eax, eax
    jz 9f
    mov rdi, [rsp]
    test rdi, rdi
    jz 9f
    call av_strlen
    mov rsi, rax
    mov rdi, [rsp]
    call av_dup
    mov [rip + av_db_last_error], rax
    cstr rdi, "  SQL error: "
    call av_eprint_cstr
    mov rdi, [rip + av_db_last_error]
    call av_eprint_cstr
    cstr rdi, "\n"
    call av_eprint_cstr
    mov rdi, [rsp]
    call sqlite3_free@PLT
9:  mov rax, [rip + av_otel_db_span_end@GOTPCREL]
    test rax, rax
    jz 98f
    mov rdi, [rsp + 8]
    call rax
98: mov rax, r12
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret

# rax = AVStmt*  <- av_db_prepare(rdi = SQL, rsi = binds, rdx = count)
.globl av_db_prepare
av_db_prepare:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call av_db_driver
    cmp eax, DB_DRV_MYSQL
    jne 10f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call av_mysql_prepare
    jmp 41f
10: cmp eax, DB_DRV_PGSQL
    jne 11f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call av_pgsql_prepare
    jmp 41f
11: call av_db
    mov rdi, rax
    mov rsi, rbx
    mov edx, -1
    lea rcx, [rsp]
    xor r8d, r8d
    call sqlite3_prepare_v2@PLT
    test eax, eax
    jnz 8f
    mov r14, [rsp]
    xor r15d, r15d
1:  cmp r15, r13
    jae 4f
    mov rax, r15
    shl rax, 4
    add rax, r12
    mov rdx, [rax]
    mov rcx, [rax + 8]
    lea esi, [r15 + 1]
    mov rdi, r14
    test rdx, rdx
    jz 2f
    mov r8, -1                        # SQLITE_TRANSIENT
    call sqlite3_bind_text@PLT
    jmp 3f
2:  call sqlite3_bind_null@PLT
3:  inc r15
    jmp 1b
4:  mov edi, 16
    call av_alloc
    mov qword ptr [rax], DB_DRV_SQLITE
    mov [rax + 8], r14
41: add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
8:  call save_error
    call av_sb_reset
    cstr rdi, "SQL prepare failed: "
    call av_sb_cstr
    mov rdi, [rip + av_db_last_error]
    call av_sb_cstr
    cstr rdi, " -- "
    call av_sb_cstr
    mov rdi, rbx
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    jmp av_panic

# rax = 0 ok / error code, rdx = changed rows
# av_db_run(rdi = SQL, rsi = binds, rdx = count)
.globl av_db_run
av_db_run:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call av_db_driver
    cmp eax, DB_DRV_MYSQL
    jne 10f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call av_mysql_run
    jmp 9f
10: cmp eax, DB_DRV_PGSQL
    jne 11f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call av_pgsql_run
    jmp 9f
11: mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call av_db_prepare
    mov rbx, rax
    mov rdi, rbx
    call av_stmt_step
    mov r12, rax
    cmp r12d, SQLITE_DONE
    je 1f
    cmp r12d, SQLITE_ROW
    je 1f
    call save_error
    mov rdi, rbx
    call av_stmt_finalize
    mov rax, r12
    xor edx, edx
    jmp 9f
1:  mov rdi, rbx
    call av_stmt_finalize
    mov rdi, [rip + db_handle]
    call sqlite3_changes@PLT
    movsxd rdx, eax
    xor eax, eax
9:  pop r13
    pop r12
    pop rbx
    ret

.globl av_db_last_id
av_db_last_id:
    sub rsp, 8
    call av_db_driver
    cmp eax, DB_DRV_MYSQL
    jne 1f
    call av_mysql_last_id
    add rsp, 8
    ret
1:  cmp eax, DB_DRV_PGSQL
    jne 2f
    call av_pgsql_last_id
    add rsp, 8
    ret
2:  call av_db
    mov rdi, rax
    call sqlite3_last_insert_rowid@PLT
    add rsp, 8
    ret

# (rax,rdx) = first column of first row (arena copy) or (0,0)
# av_db_value(rdi = SQL, rsi = binds, rdx = count)
.globl av_db_value
av_db_value:
    push rbx
    push r12
    push r13
    call av_db_prepare
    mov rbx, rax
    mov rdi, rbx
    call av_stmt_step
    cmp eax, SQLITE_ROW
    jne 8f
    mov rdi, rbx
    xor esi, esi
    call av_stmt_col_type
    cmp eax, 5                        # NULL
    je 8f
    mov rdi, rbx
    xor esi, esi
    call av_stmt_col_text
    mov r12, rax
    mov rdi, rbx
    xor esi, esi
    call av_stmt_col_bytes
    movsxd rsi, eax
    mov rdi, r12
    call av_dup
    mov r12, rax
    mov r13, rdx
    mov rdi, rbx
    call av_stmt_finalize
    mov rax, r12
    mov rdx, r13
    jmp 9f
8:  mov rdi, rbx
    call av_stmt_finalize
    xor eax, eax
    xor edx, edx
9:  pop r13
    pop r12
    pop rbx
    ret

# Write the current row of stmt rdi as a JSON object, skipping hidden
# columns (rsi = comma list C string or 0)
.globl av_db_row_json
av_db_row_json:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    call av_json_begin_obj
    mov rdi, rbx
    call av_stmt_col_count
    mov r13d, eax
    xor r14d, r14d
1:  cmp r14d, r13d
    jae 9f
    mov rdi, rbx
    mov esi, r14d
    call av_stmt_col_name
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
    call av_stmt_col_type
    cmp eax, 5
    je 5f
    cmp eax, 3
    jae 4f
    # INTEGER / FLOAT -> raw number
    mov rdi, rbx
    mov esi, r14d
    call av_stmt_col_text
    mov r15, rax
    mov rdi, rbx
    mov esi, r14d
    call av_stmt_col_bytes
    movsxd rsi, eax
    mov rdi, r15
    call av_json_raw
    jmp 8f
4:  mov rdi, rbx
    mov esi, r14d
    call av_stmt_col_text
    mov r15, rax
    mov rdi, rbx
    mov esi, r14d
    call av_stmt_col_bytes
    movsxd rsi, eax
    mov rdi, r15
    call av_json_str
    jmp 8f
5:  call av_json_null
8:  inc r14d
    jmp 1b
9:  call av_json_end_obj
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = rows written. rcx = 0: JSON array of rows; rcx = 1: first row only
# av_db_json(rdi = SQL, rsi = binds, rdx = count, rcx = mode, r8 = hidden)
.globl av_db_json
av_db_json:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rcx
    mov r13, r8
    call av_db_prepare
    mov rbx, rax
    xor r14d, r14d
    test r12, r12
    jnz 1f
    call av_json_begin_arr
1:  mov rdi, rbx
    call av_stmt_step
    cmp eax, SQLITE_ROW
    jne 3f
    mov rdi, rbx
    mov rsi, r13
    call av_db_row_json
    inc r14
    test r12, r12
    jz 1b
3:  test r12, r12
    jnz 4f
    call av_json_end_arr
4:  mov rdi, rbx
    call av_stmt_finalize
    mov rax, r14
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ========================================================== migrations ====
# C string compare: rax <0, 0, >0
cstrcmp:
1:  movzx eax, byte ptr [rdi]
    movzx ecx, byte ptr [rsi]
    cmp eax, ecx
    jne 2f
    test eax, eax
    jz 2f
    inc rdi
    inc rsi
    jmp 1b
2:  sub eax, ecx
    ret

# rax = count, rdx = array of sorted *.sql names in database/migrations
# (C strings); creates the migrations table first
.globl av_migration_files
av_migration_files:
    sub rsp, 8
    call ensure_mig_table
    call list_migrations
    lea rdx, [rip + mig_names]
    add rsp, 8
    ret

# Recursively collect *.sql relative paths under database/migrations/<subpath>
# rdi = rel prefix C string ("" at root), rsi = depth (max 8); r12 = count in mig_names
scan_mig_dir:
    push rbx
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 4128                     # [0..4095] local dents, [4096] rel, [4104] depth, [4112] fd
    cmp rsi, 8
    jae .Lsmd_ret
    mov [rsp + 4096], rdi
    mov [rsp + 4104], rsi
    # build full dir path: "database/migrations" or "database/migrations/" + rel
    call av_sb_reset
    lea rdi, [rip + mig_dir]
    call av_sb_cstr
    mov rax, [rsp + 4096]
    cmp byte ptr [rax], 0
    je 1f
    mov dil, '/'
    call av_sb_char
    mov rdi, [rsp + 4096]
    call av_sb_cstr
1:  call av_sb_finish
    mov rdi, rax
    mov eax, SYS_open
    mov esi, O_RDONLY | O_DIRECTORY
    xor edx, edx
    syscall
    test rax, rax
    js .Lsmd_ret
    mov [rsp + 4112], rax
.Lsmd_read:
    mov eax, SYS_getdents64
    mov rdi, [rsp + 4112]
    mov rsi, rsp
    mov edx, 4096
    syscall
    test rax, rax
    jle .Lsmd_close
    mov r13, rsp
    lea r14, [rsp + rax]
.Lsmd_ent:
    cmp r13, r14
    jae .Lsmd_read
    lea r15, [r13 + 19]               # d_name
    # skip "." and ".."
    cmp byte ptr [r15], '.'
    jne 2f
    cmp byte ptr [r15 + 1], 0
    je .Lsmd_next
    cmp byte ptr [r15 + 1], '.'
    jne 2f
    cmp byte ptr [r15 + 2], 0
    je .Lsmd_next
2:  # build relpath = (rel ? rel + "/" : "") + d_name
    call av_sb_reset
    mov rax, [rsp + 4096]
    cmp byte ptr [rax], 0
    je 21f
    mov rdi, rax
    call av_sb_cstr
    mov dil, '/'
    call av_sb_char
21: mov rdi, r15
    call av_sb_cstr
    call av_sb_finish
    mov rbp, rax                      # relpath C string (arena)
    mov rbx, rdx                      # relpath len
    movzx eax, byte ptr [r13 + 18]    # d_type
    cmp al, 4                         # DT_DIR
    je .Lsmd_subdir
    cmp al, 0                         # DT_UNKNOWN -> try opendir via recurse if no .sql
    jne 3f
    cmp rbx, 4
    jbe .Lsmd_subdir
3:  cmp rbx, 4
    jbe .Lsmd_next
    lea rdi, [rbp + rbx - 4]
    cstr rsi, ".sql"
    call cstrcmp
    test eax, eax
    jnz .Lsmd_next
    cmp r12, MAX_MIGRATIONS
    jae .Lsmd_next
    lea rcx, [rip + mig_names]
    mov [rcx + r12*8], rbp
    inc r12
    jmp .Lsmd_next
.Lsmd_subdir:
    mov rdi, rbp
    mov rsi, [rsp + 4104]
    inc rsi
    call scan_mig_dir
.Lsmd_next:
    movzx eax, word ptr [r13 + 16]    # d_reclen
    add r13, rax
    jmp .Lsmd_ent
.Lsmd_close:
    mov eax, SYS_close
    mov rdi, [rsp + 4112]
    syscall
.Lsmd_ret:
    add rsp, 4128
    pop rbp
    pop r15
    pop r14
    pop r13
    pop rbx
    ret

# rax = sorted count of *.sql names in database/migrations (recursive, into mig_names)
list_migrations:
    push rbx
    push r12
    push r13
    push r14
    push r15
    xor r12d, r12d                    # count
    lea rdi, [rip + empty_str]
    xor esi, esi
    call scan_mig_dir
    # insertion sort
    mov r13, 1
6:  cmp r13, r12
    jae 7f
    lea r15, [rip + mig_names]
    mov rbx, [r15 + r13*8]            # key
    mov r14, r13
61: test r14, r14
    jz 62f
    mov rdi, [r15 + r14*8 - 8]
    mov rsi, rbx
    call cstrcmp
    test eax, eax
    jle 62f
    mov rax, [r15 + r14*8 - 8]
    mov [r15 + r14*8], rax
    dec r14
    jmp 61b
62: mov [r15 + r14*8], rbx
    inc r13
    jmp 6b
7:  mov rax, r12
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# (rax,rdx) = up or down section of migration file rdi; rsi = 0 up, 1 down
migration_section:
    push rbx
    push r12
    push r13
    mov r12, rsi
    mov rbx, rdi
    call av_sb_reset
    lea rdi, [rip + mig_dir]
    call av_sb_cstr
    mov dil, '/'
    call av_sb_char
    mov rdi, rbx
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_read_file
    test rax, rax
    jz 9f
    mov rbx, rax
    mov r13, rdx
    mov rdi, rbx
    mov rsi, r13
    strlit rdx, rcx, "-- @down"
    call av_find
    test r12, r12
    jnz 2f
    # up: everything before the marker
    test rax, rax
    js 1f
    mov byte ptr [rbx + rax], 0
    mov rdx, rax
    mov rax, rbx
    jmp 9f
1:  mov rax, rbx
    mov rdx, r13
    jmp 9f
2:  test rax, rax
    js 3f
    lea rax, [rbx + rax + 8]
    mov rdx, rbx
    add rdx, r13
    sub rdx, rax
    jmp 9f
3:  lea rax, [rbx + r13]              # no down section: empty
    xor edx, edx
9:  pop r13
    pop r12
    pop rbx
    ret

# `app migrate`
.globl av_migrate
av_migrate:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    call ensure_mig_table
    test eax, eax
    jnz .Lmig_fail
    cstr rdi, "SELECT COALESCE(MAX(batch), 0) + 1 FROM migrations"
    xor esi, esi
    xor edx, edx
    call av_db_value
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov [rsp + 16], rax               # batch (text)
    mov [rsp + 24], rdx
    call list_migrations
    mov r12, rax
    xor r13d, r13d
    xor r15d, r15d                    # migrated count
1:  cmp r13, r12
    jae 5f
    lea rax, [rip + mig_names]
    mov rbx, [rax + r13*8]
    mov rdi, rbx
    call av_strlen
    mov [rsp], rbx
    mov [rsp + 8], rax
    cstr rdi, "SELECT 1 FROM migrations WHERE migration = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    test rax, rax
    jnz 4f
    mov rdi, rbx
    xor esi, esi
    call migration_section
    test rax, rax
    jz 4f
    mov r14, rax
    cstr rdi, "BEGIN"
    call av_db_exec
    mov rdi, r14
    call av_db_exec
    test eax, eax
    jz 2f
    cstr rdi, "ROLLBACK"
    call av_db_exec
    cstr rdi, "  FAIL  "
    call av_eprint_cstr
    mov rdi, rbx
    call av_eprint_cstr
    cstr rdi, "\n"
    call av_eprint_cstr
    jmp .Lmig_fail
2:  cstr rdi, "INSERT INTO migrations (migration, batch) VALUES (?, ?)"
    mov rsi, rsp
    mov edx, 2
    call av_db_run
    cstr rdi, "COMMIT"
    call av_db_exec
    cstr rdi, "  DONE  "
    call av_print_cstr
    mov rdi, rbx
    call av_print_cstr
    cstr rdi, "\n"
    call av_print_cstr
    inc r15
4:  inc r13
    jmp 1b
5:  test r15, r15
    jnz 6f
    cstr rdi, "  INFO  Nothing to migrate.\n"
    call av_print_cstr
6:  xor eax, eax
    jmp 9f
.Lmig_fail:
    mov eax, 1
9:  add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# `app migrate:rollback` - undo the last batch
.globl av_migrate_rollback
av_migrate_rollback:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    call ensure_mig_table
    cstr rdi, "SELECT MAX(batch) FROM migrations"
    xor esi, esi
    xor edx, edx
    call av_db_value
    test rax, rax
    jz 7f
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "SELECT migration FROM migrations WHERE batch = ? ORDER BY id DESC"
    mov rsi, rsp
    mov edx, 1
    call av_db_prepare
    mov rbx, rax
    xor r12d, r12d
1:  mov rdi, rbx
    call av_stmt_step
    cmp eax, SQLITE_ROW
    jne 2f
    cmp r12, MAX_MIGRATIONS
    jae 2f
    mov rdi, rbx
    xor esi, esi
    call av_stmt_col_text
    mov r13, rax
    mov rdi, rax
    call av_strlen
    mov rsi, rax
    mov rdi, r13
    call av_dup
    lea rcx, [rip + mig_names]
    mov [rcx + r12*8], rax
    inc r12
    jmp 1b
2:  mov rdi, rbx
    call av_stmt_finalize
    xor r13d, r13d
3:  cmp r13, r12
    jae 6f
    lea rax, [rip + mig_names]
    mov rbx, [rax + r13*8]
    mov rdi, rbx
    mov esi, 1
    call migration_section
    mov r14, rax
    cstr rdi, "BEGIN"
    call av_db_exec
    test r14, r14
    jz 4f
    mov rdi, r14
    call av_db_exec
    test eax, eax
    jz 4f
    cstr rdi, "ROLLBACK"
    call av_db_exec
    mov eax, 1
    jmp 9f
4:  mov rdi, rbx
    call av_strlen
    mov [rsp], rbx
    mov [rsp + 8], rax
    cstr rdi, "DELETE FROM migrations WHERE migration = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_run
    cstr rdi, "COMMIT"
    call av_db_exec
    cstr rdi, "  DONE  Rolled back "
    call av_print_cstr
    mov rdi, rbx
    call av_print_cstr
    cstr rdi, "\n"
    call av_print_cstr
    inc r13
    jmp 3b
6:  xor eax, eax
    jmp 9f
7:  cstr rdi, "  INFO  Nothing to rollback.\n"
    call av_print_cstr
    xor eax, eax
9:  add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# `app migrate:fresh` - drop all tables (or unlink SQLite db) and migrate again
.globl av_migrate_fresh
av_migrate_fresh:
    sub rsp, 8
    call av_db_driver
    cmp eax, DB_DRV_MYSQL
    jne 1f
    call av_mysql_drop_all
    jmp 3f
1:  cmp eax, DB_DRV_PGSQL
    jne 2f
    call av_pgsql_drop_all
    jmp 3f
2:  cstr rdi, "DB_DATABASE"
    cstr rsi, "database/database.sqlite"
    call av_env_or
    push rax
    sub rsp, 8
    mov rdi, rax
    mov eax, 87                       # unlink db, then its -wal and -shm files
    syscall
    call av_sb_reset
    mov rdi, [rsp + 8]
    call av_sb_cstr
    cstr rdi, "-wal"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    mov eax, 87
    syscall
    call av_sb_reset
    mov rdi, [rsp + 8]
    call av_sb_cstr
    cstr rdi, "-shm"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    mov eax, 87
    syscall
    add rsp, 16
3:  cstr rdi, "  INFO  Dropped the database.\n"
    call av_print_cstr
    call av_migrate
    add rsp, 8
    ret

# `app db:seed` - run database/seeders/DatabaseSeeder.sql
.globl av_db_seed
av_db_seed:
    sub rsp, 8
    call av_sb_reset
    cstr rdi, "database/seeders/"
    call av_sb_cstr
    cstr rdi, "--class"
    call av_option
    test rdx, rdx
    jnz 3f
    cstr rax, "DatabaseSeeder"
    mov edx, 14
3:  mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
    cstr rdi, ".sql"
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    call av_read_file
    test rax, rax
    jz 1f
    mov rdi, rax
    call av_db_exec
    test eax, eax
    jnz 2f
    cstr rdi, "  INFO  Database seeded.\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 8
    ret
1:  cstr rdi, "  ERROR  Seeder not found.\n"
    call av_eprint_cstr
    mov eax, 1
    add rsp, 8
    ret
2:  mov eax, 1
    add rsp, 8
    ret
