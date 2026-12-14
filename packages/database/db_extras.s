# ============================================================================
#  packages/database/db_extras.s
#  Native Multi-Database Power Helpers (SQLite, MySQL 8.4, PostgreSQL)
#  - Nested Savepoints (SAVEPOINT / ROLLBACK TO / RELEASE)
#  - Raw Native SQL -> JSON Array Streaming (CTEs, Window Functions, JSON1/JSONB,
#    FTS5, pgvector <=>, MySQL FULLTEXT, RETURNING *)
#  - Driver-specific JSON & Vector Search helpers
# ============================================================================
.include "asmvel.inc"

.text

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
