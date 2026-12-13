# ============================================================================
#  cache.s - database (SQLite/MySQL/PostgreSQL) & Redis cache store + rate limiter
#  (Laravel's Cache facade, RateLimiter, and ThrottleRequests middleware)
#
#  CACHE_DRIVER=database (default) | redis
#  Values are text; ttl is in seconds (0 = forever).
# ============================================================================
.include "asmvel.inc"

.equ FOREVER, 9999999999

.bss
.balign 16
cbinds:  .skip 16 * 5
ttl_buf: .skip 24
n_buf:   .skip 24
now_buf: .skip 24

.text
# eax = 1 if CACHE_DRIVER == "redis"
cache_is_redis:
    sub rsp, 8
    cstr rdi, "CACHE_DRIVER"
    call av_env
    test rdx, rdx
    jz 8f
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "redis"
    call av_streq_cstr
    add rsp, 8
    ret
8:  xor eax, eax
    add rsp, 8
    ret

# fill bind slot rdi with (rsi,rdx)
setb:
    shl rdi, 4
    lea rax, [rip + cbinds]
    mov [rax + rdi], rsi
    mov [rax + rdi + 8], rdx
    ret

# bind slot rdi = decimal text of rsi (slot 1 -> ttl_buf, slot 2 -> n_buf, slot 3 -> now_buf)
setb_int:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov rdi, rsi
    lea rsi, [rip + ttl_buf]
    cmp rbx, 1
    je 1f
    lea rsi, [rip + n_buf]
    cmp rbx, 2
    je 1f
    lea rsi, [rip + now_buf]
1:  mov r12, rsi
    call av_itoa
    mov rdi, rbx
    mov rsi, r12
    mov rdx, rax
    call setb
    add rsp, 8
    pop r12
    pop rbx
    ret

# bind slot rdi = current unix epoch seconds
bind_now:
    push rbx
    mov rbx, rdi
    call av_now
    mov rdi, rbx
    mov rsi, rax
    call setb_int
    pop rbx
    ret

# bind ?3 = absolute expiration for ttl r15
ttl_bind:
    sub rsp, 8
    mov rsi, FOREVER
    test r15, r15
    jle 1f
    call av_now
    lea rsi, [rax + r15]
1:  mov edi, 2
    call setb_int
    add rsp, 8
    ret

# (rax,rdx) = cached value for key (rdi,rsi), or (0,0) when missing/expired
.globl av_cache_get
av_cache_get:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call cache_is_redis
    test eax, eax
    jz 1f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "cache:"
    call av_redis_key
    mov rdi, rax
    mov rsi, rdx
    call av_redis_get
    jmp 9f
1:  xor edi, edi
    mov rsi, rbx
    mov rdx, r12
    call setb
    mov edi, 1
    call bind_now
    call av_db_driver
    cmp eax, 1                        # MySQL
    je 2f
    cstr rdi, "SELECT value FROM cache WHERE key = ? AND expiration > CAST(? AS BIGINT)"
    cmp eax, 2                        # PG
    je 3f
    cstr rdi, "SELECT value FROM cache WHERE key = ? AND expiration > CAST(? AS INTEGER)"
    jmp 3f
2:  cstr rdi, "SELECT value FROM cache WHERE `key` = ? AND expiration > CAST(? AS SIGNED)"
3:  lea rsi, [rip + cbinds]
    mov edx, 2
    call av_db_value
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# rax = 1 if key (rdi,rsi) holds an unexpired value
.globl av_cache_has
av_cache_has:
    sub rsp, 8
    call av_cache_get
    test rax, rax
    setnz al
    movzx eax, al
    add rsp, 8
    ret

# av_cache_put(key rdi,rsi, value rdx,rcx, r8 = ttl seconds, 0 = forever)
.globl av_cache_put
av_cache_put:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8
    test r13, r13
    jnz 0f
    cstr r13, ""
    xor r14d, r14d
0:  call cache_is_redis
    test eax, eax
    jz 1f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "cache:"
    call av_redis_key
    mov rdi, rax
    mov rsi, rdx
    mov rdx, r13
    mov rcx, r14
    mov r8, r15
    xor r9d, r9d
    call av_redis_set
    jmp 9f
1:  xor edi, edi
    mov rsi, rbx
    mov rdx, r12
    call setb
    mov edi, 1
    mov rsi, r13
    mov rdx, r14
    call setb
    call ttl_bind
    call av_db_driver
    cmp eax, 1
    je 2f
    cmp eax, 2
    je 21f
    cstr rdi, "INSERT INTO cache (key, value, expiration) VALUES (?1, ?2, ?3) ON CONFLICT (key) DO UPDATE SET value = excluded.value, expiration = excluded.expiration"
    jmp 3f
21: cstr rdi, "INSERT INTO cache (key, value, expiration) VALUES (?1, ?2, CAST(?3 AS BIGINT)) ON CONFLICT (key) DO UPDATE SET value = excluded.value, expiration = excluded.expiration"
    jmp 3f
2:  cstr rdi, "INSERT INTO cache (`key`, value, expiration) VALUES (?1, ?2, ?3) ON DUPLICATE KEY UPDATE value = VALUES(value), expiration = VALUES(expiration)"
3:  lea rsi, [rip + cbinds]
    mov edx, 3
    call av_db_run
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = 1 if stored. Only stores when the key is missing or expired (atomic)
# av_cache_add(key rdi,rsi, value rdx,rcx, r8 = ttl)
.globl av_cache_add
av_cache_add:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8
    test r13, r13
    jnz 0f
    cstr r13, ""
    xor r14d, r14d
0:  call cache_is_redis
    test eax, eax
    jz 1f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "cache:"
    call av_redis_key
    mov rdi, rax
    mov rsi, rdx
    mov rdx, r13
    mov rcx, r14
    mov r8, r15
    mov r9d, 1                        # NX
    call av_redis_set
    jmp 9f
1:  xor edi, edi
    mov rsi, rbx
    mov rdx, r12
    call setb
    mov edi, 1
    mov rsi, r13
    mov rdx, r14
    call setb
    call ttl_bind
    mov edi, 3
    call bind_now
    call av_db_driver
    cmp eax, 1
    je 2f
    cmp eax, 2
    je 21f
    cstr rdi, "INSERT INTO cache (key, value, expiration) VALUES (?1, ?2, ?3) ON CONFLICT (key) DO UPDATE SET value = excluded.value, expiration = excluded.expiration WHERE cache.expiration <= CAST(?4 AS INTEGER)"
    jmp 3f
21: cstr rdi, "INSERT INTO cache (key, value, expiration) VALUES (?1, ?2, CAST(?3 AS BIGINT)) ON CONFLICT (key) DO UPDATE SET value = excluded.value, expiration = excluded.expiration WHERE cache.expiration <= CAST(?4 AS BIGINT)"
    jmp 3f
2:  # MySQL: delete if expired, then INSERT IGNORE
    cstr rdi, "DELETE FROM cache WHERE `key` = ?1 AND expiration <= CAST(?4 AS SIGNED)"
    lea rsi, [rip + cbinds]
    mov edx, 4
    call av_db_run
    cstr rdi, "INSERT IGNORE INTO cache (`key`, value, expiration) VALUES (?1, ?2, ?3)"
    lea rsi, [rip + cbinds]
    mov edx, 3
    call av_db_run
    xor eax, eax
    test rdx, rdx
    setnz al
    jmp 9f
3:  lea rsi, [rip + cbinds]
    mov edx, 4
    call av_db_run
    xor eax, eax
    test rdx, rdx
    setnz al
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = 1 if key (rdi,rsi) was removed
.globl av_cache_forget
av_cache_forget:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call cache_is_redis
    test eax, eax
    jz 1f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "cache:"
    call av_redis_key
    mov rdi, rax
    mov rsi, rdx
    call av_redis_del
    test rax, rax
    setnz al
    movzx eax, al
    jmp 9f
1:  xor edi, edi
    mov rsi, rbx
    mov rdx, r12
    call setb
    call av_db_driver
    cmp eax, 1
    je 2f
    cstr rdi, "DELETE FROM cache WHERE key = ?"
    jmp 3f
2:  cstr rdi, "DELETE FROM cache WHERE `key` = ?"
3:  lea rsi, [rip + cbinds]
    mov edx, 1
    call av_db_run
    xor eax, eax
    test rdx, rdx
    setnz al
9:  add rsp, 8
    pop r12
    pop rbx
    ret

.globl av_cache_flush
av_cache_flush:
    sub rsp, 8
    call cache_is_redis
    test eax, eax
    jz 1f
    call av_redis_flushdb
    add rsp, 8
    ret
1:  cstr rdi, "DELETE FROM cache"
    xor esi, esi
    xor edx, edx
    call av_db_run
    add rsp, 8
    ret

# rax = new value. av_cache_increment(key rdi,rsi, rdx = amount, rcx = ttl for new key)
.globl av_cache_increment
av_cache_increment:
    push rbx
    push r12
    push r13
    push r15
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r15, rcx
    call cache_is_redis
    test eax, eax
    jz 1f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "cache:"
    call av_redis_key
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call av_redis_incrby
    push rax
    cmp rax, r13                      # newly created key -> set TTL if > 0
    jne 10f
    test r15, r15
    jle 10f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r15
    call av_redis_expire
10: pop rax
    jmp 9f
1:  xor edi, edi
    mov rsi, rbx
    mov rdx, r12
    call setb
    mov edi, 1
    mov rsi, r13
    call setb_int
    call ttl_bind
    mov edi, 3
    call bind_now
    call av_db_driver
    cmp eax, 1
    je 2f
    cmp eax, 2
    je 21f
    cstr rdi, "INSERT INTO cache (key, value, expiration) VALUES (?1, CAST(?2 AS INTEGER), ?3) ON CONFLICT (key) DO UPDATE SET value = CASE WHEN cache.expiration > CAST(?4 AS INTEGER) THEN CAST(cache.value AS INTEGER) + CAST(?2 AS INTEGER) ELSE CAST(?2 AS INTEGER) END, expiration = CASE WHEN cache.expiration > CAST(?4 AS INTEGER) THEN cache.expiration ELSE excluded.expiration END RETURNING CAST(value AS INTEGER)"
    jmp 3f
21: cstr rdi, "INSERT INTO cache (key, value, expiration) VALUES (?1, CAST(?2 AS BIGINT)::text, CAST(?3 AS BIGINT)) ON CONFLICT (key) DO UPDATE SET value = (CASE WHEN cache.expiration > CAST(?4 AS BIGINT) THEN CAST(cache.value AS BIGINT) + CAST(?2 AS BIGINT) ELSE CAST(?2 AS BIGINT) END)::text, expiration = CASE WHEN cache.expiration > CAST(?4 AS BIGINT) THEN cache.expiration ELSE excluded.expiration END RETURNING CAST(value AS BIGINT)"
    jmp 3f
2:  cstr rdi, "INSERT INTO cache (`key`, value, expiration) VALUES (?1, ?2, ?3) ON DUPLICATE KEY UPDATE value = IF(expiration > CAST(?4 AS SIGNED), CAST(value AS SIGNED) + CAST(?2 AS SIGNED), CAST(?2 AS SIGNED)), expiration = IF(expiration > CAST(?4 AS SIGNED), expiration, VALUES(expiration))"
    lea rsi, [rip + cbinds]
    mov edx, 4
    call av_db_run
    cstr rdi, "SELECT value FROM cache WHERE `key` = ?1"
    lea rsi, [rip + cbinds]
    mov edx, 1
    call av_db_value
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    jmp 9f
3:  lea rsi, [rip + cbinds]
    mov edx, 4
    call av_db_value
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
9:  add rsp, 8
    pop r15
    pop r13
    pop r12
    pop rbx
    ret

# (rax,rdx) = cached value, or the result of calling rdx (fn -> rax,rdx),
# which is stored for rcx seconds. av_cache_remember(key rdi,rsi, fn rdx, ttl rcx)
.globl av_cache_remember
av_cache_remember:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    call av_cache_get
    test rax, rax
    jnz 9f
    call r13
    test rax, rax
    jz 9f
    mov r13, rax
    mov r15, rdx
    mov rdi, rbx
    mov rsi, r12
    mov rdx, rax
    mov rcx, r15
    mov r8, r14
    call av_cache_put
    mov rax, r13
    mov rdx, r15
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ------------------------------------------------------------ rate limiter --
# av_rate_hit(key rdi,rsi, rdx = max, rcx = decay seconds) -> (rax = attempts, rdx = seconds left)
.globl av_rate_hit
av_rate_hit:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r15, rcx
    call cache_is_redis
    test eax, eax
    jz 1f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "cache:"
    call av_redis_key
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    mov edx, 1
    call av_redis_incrby
    mov r14, rax                      # attempts
    cmp r14, 1
    jne 10f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r15
    call av_redis_expire
    mov rdx, r15
    mov rax, r14
    jmp 9f
10: mov rdi, rbx
    mov rsi, r12
    call av_redis_ttl
    test rax, rax
    jg 11f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r15
    call av_redis_expire
    mov rax, r15
11: mov rdx, rax
    mov rax, r14
    jmp 9f
1:  xor edi, edi
    mov rsi, rbx
    mov rdx, r12
    call setb
    mov edi, 1
    mov rsi, r13
    call setb_int
    call ttl_bind
    mov edi, 3
    call bind_now
    call av_db_driver
    cmp eax, 1
    je 2f
    cmp eax, 2
    je 21f
    cstr rdi, "INSERT INTO cache (key, value, expiration) VALUES (?1, 1, ?3) ON CONFLICT (key) DO UPDATE SET value = CASE WHEN cache.expiration <= CAST(?4 AS INTEGER) THEN 1 WHEN CAST(cache.value AS INTEGER) <= CAST(?2 AS INTEGER) THEN CAST(cache.value AS INTEGER) + 1 ELSE CAST(cache.value AS INTEGER) END, expiration = CASE WHEN cache.expiration <= CAST(?4 AS INTEGER) THEN excluded.expiration ELSE cache.expiration END RETURNING CAST(value AS INTEGER), expiration - CAST(?4 AS INTEGER)"
    jmp 3f
21: cstr rdi, "INSERT INTO cache (key, value, expiration) VALUES (?1, '1', CAST(?3 AS BIGINT)) ON CONFLICT (key) DO UPDATE SET value = (CASE WHEN cache.expiration <= CAST(?4 AS BIGINT) THEN 1 WHEN CAST(cache.value AS BIGINT) <= CAST(?2 AS BIGINT) THEN CAST(cache.value AS BIGINT) + 1 ELSE CAST(cache.value AS BIGINT) END)::text, expiration = CASE WHEN cache.expiration <= CAST(?4 AS BIGINT) THEN excluded.expiration ELSE cache.expiration END RETURNING CAST(value AS BIGINT), expiration - CAST(?4 AS BIGINT)"
    jmp 3f
2:  cstr rdi, "INSERT INTO cache (`key`, value, expiration) VALUES (?1, '1', ?3) ON DUPLICATE KEY UPDATE value = IF(expiration <= CAST(?4 AS SIGNED), '1', IF(CAST(value AS SIGNED) <= CAST(?2 AS SIGNED), CAST(CAST(value AS SIGNED) + 1 AS CHAR), value)), expiration = IF(expiration <= CAST(?4 AS SIGNED), VALUES(expiration), expiration)"
    lea rsi, [rip + cbinds]
    mov edx, 4
    call av_db_run
    cstr rdi, "SELECT CAST(value AS SIGNED), expiration - CAST(?4 AS SIGNED) FROM cache WHERE `key` = ?1"
    lea rsi, [rip + cbinds]
    mov edx, 4
    call av_db_prepare
    jmp 4f
3:  lea rsi, [rip + cbinds]
    mov edx, 4
    call av_db_prepare
4:  mov rbx, rax
    mov rdi, rax
    call av_stmt_step
    mov rdi, rbx
    xor esi, esi
    call av_stmt_col_int64
    mov r12, rax
    mov rdi, rbx
    mov esi, 1
    call av_stmt_col_int64
    mov r13, rax
    mov rdi, rbx
    call av_stmt_finalize
    mov rax, r12
    mov rdx, r13
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# (rax = attempts, rdx = seconds left) for key (rdi,rsi) without counting
.globl av_rate_attempts
av_rate_attempts:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    call cache_is_redis
    test eax, eax
    jz 1f
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "cache:"
    call av_redis_key
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    call av_redis_get
    test rax, rax
    jz 10f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    mov r13, rax
    mov rdi, rbx
    mov rsi, r12
    call av_redis_ttl
    test rax, rax
    jns 11f
    xor eax, eax
11: mov rdx, rax
    mov rax, r13
    jmp 9f
10: xor eax, eax
    xor edx, edx
    jmp 9f
1:  xor edi, edi
    mov rsi, rbx
    mov rdx, r12
    call setb
    mov edi, 1
    call bind_now
    call av_db_driver
    cmp eax, 1
    je 2f
    cmp eax, 2
    je 21f
    cstr rdi, "SELECT CAST(value AS INTEGER), expiration - CAST(?2 AS INTEGER) FROM cache WHERE key = ?1 AND expiration > CAST(?2 AS INTEGER)"
    jmp 3f
21: cstr rdi, "SELECT CAST(value AS BIGINT), expiration - CAST(?2 AS BIGINT) FROM cache WHERE key = ?1 AND expiration > CAST(?2 AS BIGINT)"
    jmp 3f
2:  cstr rdi, "SELECT CAST(value AS SIGNED), expiration - CAST(?2 AS SIGNED) FROM cache WHERE `key` = ?1 AND expiration > CAST(?2 AS SIGNED)"
3:  lea rsi, [rip + cbinds]
    mov edx, 2
    call av_db_prepare
    mov rbx, rax
    xor r12d, r12d
    xor r13d, r13d
    mov rdi, rax
    call av_stmt_step
    cmp eax, SQLITE_ROW
    jne 4f
    mov rdi, rbx
    xor esi, esi
    call av_stmt_col_int64
    mov r12, rax
    mov rdi, rbx
    mov esi, 1
    call av_stmt_col_int64
    mov r13, rax
4:  mov rdi, rbx
    call av_stmt_finalize
    mov rax, r12
    mov rdx, r13
9:  pop r13
    pop r12
    pop rbx
    ret

# Reset the attempts for key (rdi,rsi)
.globl av_rate_clear
av_rate_clear:
    jmp av_cache_forget

# ThrottleRequests middleware body:
# av_throttle(rdi = next, rsi = max, rdx = decay seconds, rcx = name C string)
.globl av_throttle
av_throttle:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    call av_sb_reset
    cstr rdi, "throttle:"
    call av_sb_cstr
    mov rdi, r14
    call av_sb_cstr
    mov dil, '|'
    call av_sb_char
    call av_auth_id
    test rax, rax
    jz 1f
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "user:"
    call av_sb_cstr
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call av_sb_mem
    jmp 2f
1:  call av_client_ip
    mov [rsp], rax
    mov [rsp + 8], rdx
    mov rdi, rax
    mov rsi, rdx
    call av_sb_mem
2:  call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    mov rdx, r12
    mov rcx, r13
    call av_rate_hit
    mov r14, rax                      # attempts
    mov r15, rdx                      # seconds left
    cmp r14, r12
    jg .Lblocked
    mov rdi, r12
    cstr rsi, "X-RateLimit-Limit"
    call header_int
    mov rdi, r12
    sub rdi, r14
    cstr rsi, "X-RateLimit-Remaining"
    call header_int
    mov rax, rbx
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    jmp rax
.Lblocked:
    mov edi, 429
    cstr rsi, "Too Many Attempts."
    call av_abort_msg
    mov rdi, r15
    cstr rsi, "Retry-After"
    call header_int
    mov rdi, r12
    cstr rsi, "X-RateLimit-Limit"
    call header_int
    xor edi, edi
    cstr rsi, "X-RateLimit-Remaining"
    call header_int
    call av_now
    lea rdi, [rax + r15]
    cstr rsi, "X-RateLimit-Reset"
    call header_int
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# add response header rsi (C string) = decimal rdi
.globl av_add_header_int
av_add_header_int:
header_int:
    push rbx
    sub rsp, 32
    mov rbx, rsi
    mov rsi, rsp
    call av_itoa
    mov rdi, rsp
    mov rsi, rax
    call av_dup
    mov rsi, rax
    mov rdi, rbx
    call av_add_header
    add rsp, 32
    pop rbx
    ret

# ------------------------------------------------------------------ console --
command "cache:clear", cmd_cache_clear, "Flush the application cache"
cmd_cache_clear:
    sub rsp, 8
    call av_cache_flush
    test eax, eax
    jnz 1f
    cstr rdi, "\n   INFO  Application cache cleared successfully.\n\n"
    call av_print_cstr
    xor eax, eax
1:  add rsp, 8
    ret

command "cache:prune-stale", cmd_cache_prune, "Delete expired cache entries"
cmd_cache_prune:
    sub rsp, 8
    call cache_is_redis
    test eax, eax
    jnz 2f
    xor edi, edi
    call bind_now
    call av_db_driver
    cmp eax, 1
    je 11f
    cmp eax, 2
    je 12f
    cstr rdi, "DELETE FROM cache WHERE expiration <= CAST(? AS INTEGER)"
    jmp 13f
11: cstr rdi, "DELETE FROM cache WHERE expiration <= CAST(? AS SIGNED)"
    jmp 13f
12: cstr rdi, "DELETE FROM cache WHERE expiration <= CAST(? AS BIGINT)"
13: lea rsi, [rip + cbinds]
    mov edx, 1
    call av_db_run
    test eax, eax
    jnz 1f
2:  cstr rdi, "\n   INFO  Expired cache entries pruned.\n\n"
    call av_print_cstr
    xor eax, eax
1:  add rsp, 8
    ret
