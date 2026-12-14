# ============================================================================
#  packages/database/db_extras.s
#  Native Multi-Database & Multi-Tenant Power Helpers (SQLite, MySQL 8.4, PostgreSQL)
#  - Dynamic Multi-Connection Registry (zero .env lock-in! SaaS per-tenant DBs,
#    read replicas, sharded SQLite/MySQL/Postgres connections simultaneously)
#  - Nested Savepoints (SAVEPOINT / ROLLBACK TO / RELEASE)
#  - Raw Native SQL -> JSON Array Streaming (CTEs, Window Functions, JSON1/JSONB,
#    FTS5, pgvector <=>, MySQL FULLTEXT, RETURNING *)
# ============================================================================
.include "asmvel.inc"

.equ DB_MAX_CONNS,  32
.equ DB_CONN_NAME,  0                 # char[64]
.equ DB_CONN_DRV,   64                # qword (0=sqlite, 1=mysql, 2=pgsql)
.equ DB_CONN_HDL,   72                # qword (cached sqlite3* handle)
.equ DB_CONN_DSN,   80                # char[304] (path or mysql:// / postgres:// URL)
.equ DB_CONN_SIZE,  384

.bss
.balign 16
db_conns:        .skip DB_MAX_CONNS * DB_CONN_SIZE

.data
.balign 8
db_conn_count:   .quad 0
db_active_idx:   .quad -1             # -1 = default (.env), 0..N-1 = named slot
db_default_hdl:  .quad 0              # cached default SQLite handle when switched away

.section .rodata
db_def_name:     .asciz "default"
db_dyn_name:     .asciz "__dynamic__"

.text

# Internal helper: copy C-string rsi -> rdi (max rdx bytes including NUL)
dbe_strcpy:
    test rdx, rdx
    jz 9f
    dec rdx
1:  test rdx, rdx
    jz 2f
    mov al, [rsi]
    mov [rdi], al
    test al, al
    jz 9f
    inc rdi
    inc rsi
    dec rdx
    jmp 1b
2:  mov byte ptr [rdi], 0
9:  ret

# Internal helper: compare two C-strings rdi, rsi -> eax = 1 equal, 0 not
dbe_streq:
1:  mov al, [rdi]
    cmp al, [rsi]
    jne 2f
    test al, al
    jz 3f
    inc rdi
    inc rsi
    jmp 1b
2:  xor eax, eax
    ret
3:  mov eax, 1
    ret

# Internal helper: parse driver C-string rdi -> rax (0=sqlite, 1=mysql, 2=pgsql)
dbe_parse_drv:
    push rbx
    mov rbx, rdi
    cstr rsi, "mysql"
    call dbe_streq
    test eax, eax
    jnz 1f
    mov rdi, rbx
    cstr rsi, "mariadb"
    call dbe_streq
    test eax, eax
    jnz 1f
    mov rdi, rbx
    cstr rsi, "pgsql"
    call dbe_streq
    test eax, eax
    jnz 2f
    mov rdi, rbx
    cstr rsi, "postgres"
    call dbe_streq
    test eax, eax
    jnz 2f
    mov rdi, rbx
    cstr rsi, "postgresql"
    call dbe_streq
    test eax, eax
    jnz 2f
    xor eax, eax                      # sqlite
    pop rbx
    ret
1:  mov eax, 1                        # mysql
    pop rbx
    ret
2:  mov eax, 2                        # pgsql
    pop rbx
    ret

# Internal helper: find slot index by name C-string rdi -> rax = idx or -1
dbe_find:
    push rbx
    push r12
    push r13
    mov r12, rdi
    xor r13d, r13d
    lea rbx, [rip + db_conns]
1:  cmp r13, [rip + db_conn_count]
    jae 8f
    mov rdi, rbx
    mov rsi, r12
    call dbe_streq
    test eax, eax
    jnz 2f
    add rbx, DB_CONN_SIZE
    inc r13
    jmp 1b
2:  mov rax, r13
    jmp 9f
8:  mov rax, -1
9:  pop r13
    pop r12
    pop rbx
    ret

### Register (or update) a named database connection at runtime without .env.
### rdi = name C-str ("analytics", "tenant_42"), rsi = driver ("sqlite"|"mysql"|"pgsql"),
### rdx = DSN/path ("database/t42.sqlite", "mysql://...", "postgres://...") -> rax = 0 ok / -1 full.
.globl av_db_register
av_db_register:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12, rdi                      # name
    mov r13, rsi                      # driver
    mov r14, rdx                      # dsn
    mov rdi, r12
    call dbe_find
    test rax, rax
    jns 1f
    mov rax, [rip + db_conn_count]
    cmp rax, DB_MAX_CONNS
    jae 8f
    inc qword ptr [rip + db_conn_count]
1:  imul rcx, rax, DB_CONN_SIZE
    lea rbx, [rip + db_conns]
    add rbx, rcx
    # Copy name
    lea rdi, [rbx + DB_CONN_NAME]
    mov rsi, r12
    mov edx, 64
    call dbe_strcpy
    # Parse & store driver
    mov rdi, r13
    call dbe_parse_drv
    mov [rbx + DB_CONN_DRV], rax
    # If DSN changed on an existing slot, reset cached SQLite handle
    lea rdi, [rbx + DB_CONN_DSN]
    mov rsi, r14
    call dbe_streq
    test eax, eax
    jnz 2f
    mov qword ptr [rbx + DB_CONN_HDL], 0
    lea rdi, [rbx + DB_CONN_DSN]
    mov rsi, r14
    mov edx, 304
    call dbe_strcpy
2:  xor eax, eax
    jmp 9f
8:  mov rax, -1
9:  add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Switch active database connection by registered name (or "default" for .env).
### Caches open SQLite handles per slot for O(1) multi-tenant switching!
### rdi = connection name C-str -> rax = 0 ok / -1 not found.
.globl av_db_use
av_db_use:
    push rbx
    push r12
    push r13
    mov r12, rdi
    # Check if switching back to "default"
    lea rsi, [rip + db_def_name]
    call dbe_streq
    test eax, eax
    jnz .Ldu_default
    mov rdi, r12
    call dbe_find
    test rax, rax
    js .Ldu_err
    mov r13, rax                      # target slot idx
    imul rcx, r13, DB_CONN_SIZE
    lea rbx, [rip + db_conns]
    add rbx, rcx
    # Prepare target state
    mov rdi, [rbx + DB_CONN_DRV]
    mov rsi, [rbx + DB_CONN_HDL]
    lea rdx, [rbx + DB_CONN_DSN]
    cmp rdi, 0
    je 1f
    xor edx, edx                      # sqlite override = 0 for mysql/pgsql
1:  call av_db_swap_state             # rax = previous active sqlite3* handle
    # Save previous active handle back into its slot
    mov rcx, [rip + db_active_idx]
    test rcx, rcx
    js 2f
    imul rcx, rcx, DB_CONN_SIZE
    lea rdx, [rip + db_conns]
    mov [rdx + rcx + DB_CONN_HDL], rax
    jmp 3f
2:  mov [rip + db_default_hdl], rax
3:  mov [rip + db_active_idx], r13
    # If mysql or pgsql, configure runtime URL override
    mov rax, [rbx + DB_CONN_DRV]
    cmp rax, 1
    jne 4f
    lea rdi, [rbx + DB_CONN_DSN]
    call av_mysql_use_url
    jmp .Ldu_ok
4:  cmp rax, 2
    jne .Ldu_ok
    lea rdi, [rbx + DB_CONN_DSN]
    call av_pgsql_use_url
    jmp .Ldu_ok

.Ldu_default:
    mov rdi, -1                       # auto detect from .env
    mov rsi, [rip + db_default_hdl]
    xor edx, edx                      # sqlite override = 0
    call av_db_swap_state             # rax = previous active sqlite3* handle
    mov rcx, [rip + db_active_idx]
    test rcx, rcx
    js 5f
    imul rcx, rcx, DB_CONN_SIZE
    lea rdx, [rip + db_conns]
    mov [rdx + rcx + DB_CONN_HDL], rax
5:  mov qword ptr [rip + db_active_idx], -1
    xor edi, edi
    call av_mysql_use_url
    xor edi, edi
    call av_pgsql_use_url
.Ldu_ok:
    xor eax, eax
    jmp .Ldu_ret
.Ldu_err:
    mov rax, -1
.Ldu_ret:
    pop r13
    pop r12
    pop rbx
    ret

### Dynamically connect to any database DSN at runtime (e.g. per-request SaaS tenant DB)
### without pre-registering or touching .env.
### rdi = driver C-str ("sqlite"|"mysql"|"pgsql"), rsi = DSN/path C-str -> rax = 0 ok.
.globl av_db_use_dsn
av_db_use_dsn:
    push rbx
    mov rdx, rsi                      # dsn
    mov rsi, rdi                      # driver
    lea rdi, [rip + db_dyn_name]
    call av_db_register
    test rax, rax
    jnz 9f
    lea rdi, [rip + db_dyn_name]
    call av_db_use
9:  pop rbx
    ret

### Return C-string name of currently active database connection ("default" or registered name).
.globl av_db_current
av_db_current:
    mov rax, [rip + db_active_idx]
    test rax, rax
    js 1f
    imul rcx, rax, DB_CONN_SIZE
    lea rax, [rip + db_conns]
    add rax, rcx
    ret
1:  lea rax, [rip + db_def_name]
    ret

### Create a nested SQL savepoint (rdi = savepoint name C-string) -> rax = 0 ok.
.globl av_db_savepoint
av_db_savepoint:
    push rbx
    mov rbx, rdi
    call av_sb_reset
    strlit rdi, rsi, "SAVEPOINT "
    call av_sb_mem
    mov rdi, rbx
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov rdi, rax
    call av_db_exec
    pop rbx
    ret

### Roll back to a named SQL savepoint (rdi = savepoint name C-string) -> rax = 0 ok.
.globl av_db_rollback_to
av_db_rollback_to:
    push rbx
    mov rbx, rdi
    call av_sb_reset
    strlit rdi, rsi, "ROLLBACK TO SAVEPOINT "
    call av_sb_mem
    mov rdi, rbx
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov rdi, rax
    call av_db_exec
    pop rbx
    ret

### Release (commit) a named SQL savepoint (rdi = savepoint name C-string) -> rax = 0 ok.
.globl av_db_release_savepoint
av_db_release_savepoint:
    push rbx
    mov rbx, rdi
    call av_sb_reset
    strlit rdi, rsi, "RELEASE SAVEPOINT "
    call av_sb_mem
    mov rdi, rbx
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov rdi, rax
    call av_db_exec
    pop rbx
    ret

### Stream ANY native SQL query (CTEs, window funcs, JSON1/JSONB, FTS5, pgvector,
### MySQL FULLTEXT) directly into the response buffer as a JSON array of objects!
### rdi = SQL C-string -> rax = row count written.
.globl av_db_raw_json
av_db_raw_json:
    xor esi, esi                      # 0 binds
    xor edx, edx                      # count = 0
    xor ecx, ecx                      # mode = 0 (JSON array)
    xor r8d, r8d                      # hidden = NULL
    jmp av_db_json
