# ============================================================================
#  cache.s - database cache store and rate limiter
#  (Laravel's Cache facade on the "database" driver, RateLimiter, and the
#  ThrottleRequests middleware)
#
#  Values are text; ttl is in seconds (0 = forever). Rows expire lazily and
#  are pruned by cache:prune-stale or cache:clear.
# ============================================================================
.include "asmvel.inc"

.equ FOREVER, 9999999999

.bss
.balign 16
cbinds: .skip 16 * 4
ttl_buf: .skip 24
n_buf:  .skip 24

.text
# fill bind slot rdi with (rsi,rdx)
setb:
    shl rdi, 4
    lea rax, [rip + cbinds]
    mov [rax + rdi], rsi
    mov [rax + rdi + 8], rdx
    ret

# bind slot rdi = decimal text of rsi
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

# (rax,rdx) = cached value for key (rdi,rsi), or (0,0) when missing/expired
.globl av_cache_get
av_cache_get:
    sub rsp, 8
    mov rdx, rsi
    mov rsi, rdi
    xor edi, edi
    call setb
    cstr rdi, "SELECT value FROM cache WHERE key = ? AND expiration > unixepoch()"
    lea rsi, [rip + cbinds]
    mov edx, 1
    call av_db_value
    add rsp, 8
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
    xor edi, edi
    mov rsi, rbx
    mov rdx, r12
    call setb
    mov edi, 1
    mov rsi, r13
    mov rdx, r14
    test rsi, rsi
    jnz 1f
    cstr rsi, ""
1:  call setb
    call ttl_bind
    cstr rdi, "INSERT INTO cache (key, value, expiration) VALUES (?1, ?2, ?3) ON CONFLICT (key) DO UPDATE SET value = excluded.value, expiration = excluded.expiration"
    lea rsi, [rip + cbinds]
    mov edx, 3
    call av_db_run
    pop r15
    pop r14
    pop r13
    pop r12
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
    call setb_int3
    add rsp, 8
    ret

setb_int3:
    push rbx
    sub rsp, 16
    mov rdi, rsi
    lea rsi, [rip + n_buf]
    call av_itoa
    mov edi, 2
    lea rsi, [rip + n_buf]
    mov rdx, rax
    call setb
    add rsp, 16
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
    xor edi, edi
    mov rsi, rbx
    mov rdx, r12
    call setb
    mov edi, 1
    mov rsi, r13
    mov rdx, r14
    test rsi, rsi
    jnz 1f
    cstr rsi, ""
1:  call setb
    call ttl_bind
    cstr rdi, "INSERT INTO cache (key, value, expiration) VALUES (?1, ?2, ?3) ON CONFLICT (key) DO UPDATE SET value = excluded.value, expiration = excluded.expiration WHERE cache.expiration <= unixepoch()"
    lea rsi, [rip + cbinds]
    mov edx, 3
    call av_db_run
    xor eax, eax
    test rdx, rdx
    setnz al
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# rax = 1 if key (rdi,rsi) was removed
.globl av_cache_forget
av_cache_forget:
    sub rsp, 8
    mov rdx, rsi
    mov rsi, rdi
    xor edi, edi
    call setb
    cstr rdi, "DELETE FROM cache WHERE key = ?"
    lea rsi, [rip + cbinds]
    mov edx, 1
    call av_db_run
    xor eax, eax
    test rdx, rdx
    setnz al
    add rsp, 8
    ret

.globl av_cache_flush
av_cache_flush:
    sub rsp, 8
    cstr rdi, "DELETE FROM cache"
    xor esi, esi
    xor edx, edx
    call av_db_run
    add rsp, 8
    ret

# rax = new value. av_cache_increment(key rdi,rsi, rdx = amount, rcx = ttl for
# a new key). An existing key keeps its expiry (like Laravel's increment).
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
    xor edi, edi
    mov rsi, rbx
    mov rdx, r12
    call setb
    mov edi, 1
    mov rsi, r13
    call setb_int
    call ttl_bind
    cstr rdi, "INSERT INTO cache (key, value, expiration) VALUES (?1, CAST(?2 AS INTEGER), ?3) ON CONFLICT (key) DO UPDATE SET value = CASE WHEN cache.expiration > unixepoch() THEN CAST(cache.value AS INTEGER) + CAST(?2 AS INTEGER) ELSE CAST(?2 AS INTEGER) END, expiration = CASE WHEN cache.expiration > unixepoch() THEN cache.expiration ELSE excluded.expiration END RETURNING CAST(value AS INTEGER)"
    lea rsi, [rip + cbinds]
    mov edx, 3
    call av_db_value
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    add rsp, 8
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
# rax = attempts in the current window (capped at max + 1), rdx = seconds
# until the window resets. A hit beyond max does not extend the window.
# av_rate_hit(key rdi,rsi, rdx = max, rcx = decay seconds)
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
    xor edi, edi
    mov rsi, rbx
    mov rdx, r12
    call setb
    mov edi, 1
    mov rsi, r13
    call setb_int
    call ttl_bind
    cstr rdi, "INSERT INTO cache (key, value, expiration) VALUES (?1, 1, ?3) ON CONFLICT (key) DO UPDATE SET value = CASE WHEN cache.expiration <= unixepoch() THEN 1 WHEN CAST(cache.value AS INTEGER) <= CAST(?2 AS INTEGER) THEN CAST(cache.value AS INTEGER) + 1 ELSE CAST(cache.value AS INTEGER) END, expiration = CASE WHEN cache.expiration <= unixepoch() THEN excluded.expiration ELSE cache.expiration END RETURNING CAST(value AS INTEGER), expiration - unixepoch()"
    lea rsi, [rip + cbinds]
    mov edx, 3
    call av_db_prepare
    mov rbx, rax
    mov rdi, rax
    call sqlite3_step@PLT
    mov rdi, rbx
    xor esi, esi
    call sqlite3_column_int64@PLT
    mov r12, rax
    mov rdi, rbx
    mov esi, 1
    call sqlite3_column_int64@PLT
    mov r13, rax
    mov rdi, rbx
    call sqlite3_finalize@PLT
    mov rax, r12
    mov rdx, r13
    pop r15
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
    mov rdx, rsi
    mov rsi, rdi
    xor edi, edi
    call setb
    cstr rdi, "SELECT CAST(value AS INTEGER), expiration - unixepoch() FROM cache WHERE key = ? AND expiration > unixepoch()"
    lea rsi, [rip + cbinds]
    mov edx, 1
    call av_db_prepare
    mov rbx, rax
    xor r12d, r12d
    xor r13d, r13d
    mov rdi, rax
    call sqlite3_step@PLT
    cmp eax, 100                      # SQLITE_ROW
    jne 1f
    mov rdi, rbx
    xor esi, esi
    call sqlite3_column_int64@PLT
    mov r12, rax
    mov rdi, rbx
    mov esi, 1
    call sqlite3_column_int64@PLT
    mov r13, rax
1:  mov rdi, rbx
    call sqlite3_finalize@PLT
    mov rax, r12
    mov rdx, r13
    pop r13
    pop r12
    pop rbx
    ret

# Reset the attempts for key (rdi,rsi)
.globl av_rate_clear
av_rate_clear:
    jmp av_cache_forget

# ThrottleRequests middleware body:
# av_throttle(rdi = next, rsi = max, rdx = decay seconds, rcx = name C string)
# Key: "throttle:<name>|<user id or client ip>". Sends X-RateLimit-Limit /
# X-RateLimit-Remaining, and 429 + Retry-After / X-RateLimit-Reset once over.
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
    cstr rdi, "DELETE FROM cache WHERE expiration <= unixepoch()"
    xor esi, esi
    xor edx, edx
    call av_db_run
    test eax, eax
    jnz 1f
    cstr rdi, "\n   INFO  Expired cache entries pruned.\n\n"
    call av_print_cstr
    xor eax, eax
1:  add rsp, 8
    ret
