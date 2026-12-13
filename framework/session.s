# ============================================================================
#  session.s - database sessions, flash data, CSRF, authentication
# ============================================================================
.include "asmvel.inc"

.equ MAX_SESS,  32
.equ ENT_SIZE,  40          # kp, kl, vp, vl, flags
.equ F_NEW_FLASH, 1         # flashed during this request (kept for the next)
.equ F_OLD_FLASH, 2         # flashed last request (dropped on save)
.equ ID_LEN, 40

.bss
.balign 8
sess_ents:     .skip MAX_SESS * ENT_SIZE
sess_n:        .skip 8
sess_active:   .skip 8
sess_id:       .skip 48
sess_old_id:   .skip 48
sess_had_old:  .skip 8
token_uid_p:   .skip 8
token_uid_l:   .skip 8

.section .rodata
cookie_name:   .asciz "asmvel_session"
k_token:       .asciz "_token"
k_auth:        .asciz "_auth_id"
# Fixed dummy hash, verified when a login email is unknown so the response
# time does not reveal which emails are registered.

.text

# Remember the URL of a successful HTML GET page for redirect()->back()
store_previous_url:
    push rbx
    push r12
    sub rsp, 8
    call av_method
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "GET"
    call av_streq_cstr
    test eax, eax
    jz 9f
    call av_get_status
    cmp rax, 200
    jne 9f
    call av_wants_json
    test eax, eax
    jnz 9f
    cstr rdi, "X-Requested-With"
    call av_header
    test rax, rax
    jnz 9f
    call av_path
    mov rbx, rax
    mov r12, rdx
    call av_sb_reset
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_query_string
    test rdx, rdx
    jz 1f
    mov rbx, rax
    mov r12, rdx
    mov dil, '?'
    call av_sb_char
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
1:  call av_sb_finish
    mov rsi, rax
    cstr rdi, "_previous_url"
    call av_session_put
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# (rax,rdx) = the previous page's URL (session), else the path of the
# Referer header, else "/"
.globl av_previous_url
av_previous_url:
    push rbx
    sub rsp, 16
    cstr rdi, "_previous_url"
    call av_session_get
    test rax, rax
    jnz 9f
    cstr rdi, "Referer"
    call av_header
    test rax, rax
    jz 8f
    mov rdi, rax                      # keep only the path: skip scheme://host
    mov rsi, rdx
    strlit rdx, rcx, "://"
    mov [rsp], rdi
    mov [rsp + 8], rsi
    call av_find
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    test rax, rax
    js 3f
    add rax, 3
1:  cmp rax, rsi
    jae 8f
    cmp byte ptr [rdi + rax], '/'
    je 2f
    inc rax
    jmp 1b
2:  add rdi, rax
    sub rsi, rax
3:  cmp rsi, 0
    je 8f
    cmp byte ptr [rdi], '/'
    jne 8f
    cmp rsi, 1                        # reject "//host" (protocol-relative)
    je 4f
    cmp byte ptr [rdi + 1], '/'
    je 8f
4:  mov rax, rdi
    mov rdx, rsi
    jmp 9f
8:  cstr rax, "/"
    mov edx, 1
9:  add rsp, 16
    pop rbx
    ret

on_request_reset session_reset
session_reset:
    xor eax, eax
    mov [rip + sess_n], rax
    mov [rip + sess_active], rax
    mov [rip + sess_had_old], rax
    mov [rip + token_uid_p], rax
    mov [rip + token_uid_l], rax
    mov [rip + sess_id], al
    mov [rip + sess_old_id], al
    ret
# ------------------------------------------------------------ entry table --
# rax = entry pointer for key (rdi,rsi) or 0
find_ent:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12, rdi
    mov r13, rsi
    lea rbx, [rip + sess_ents]
    mov r14, [rip + sess_n]
1:  test r14, r14
    jz 8f
    cmp [rbx + 8], r13
    jne 2f
    mov rdi, [rbx]
    mov rsi, r12
    mov rdx, r13
    call av_memeq
    test eax, eax
    jnz 9f
2:  add rbx, ENT_SIZE
    dec r14
    jmp 1b
8:  xor ebx, ebx
9:  mov rax, rbx
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# set (rdi,rsi) = (rdx,rcx) with flags r8 ; copies key and value to the arena
set_ent:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    sub rsp, 16
    mov [rsp], r8
    call find_ent
    test rax, rax
    jnz 2f
    mov rax, [rip + sess_n]
    cmp rax, MAX_SESS
    jae 9f
    lea rcx, [rax + 1]
    mov [rip + sess_n], rcx
    imul rax, rax, ENT_SIZE
    lea rbx, [rip + sess_ents]
    add rbx, rax
    mov rdi, r12
    mov rsi, r13
    call av_dup
    mov [rbx], rax
    mov [rbx + 8], rdx
    jmp 3f
2:  mov rbx, rax
3:  mov rdi, r14
    mov rsi, r15
    call av_dup
    mov [rbx + 16], rax
    mov [rbx + 24], rdx
    mov r8, [rsp]
    mov [rbx + 32], r8
9:  add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# remove entry for key (rdi,rsi)
del_ent:
    sub rsp, 8
    call find_ent
    test rax, rax
    jz 9f
    # move the last entry into this slot
    mov rcx, [rip + sess_n]
    dec rcx
    mov [rip + sess_n], rcx
    imul rcx, rcx, ENT_SIZE
    lea rsi, [rip + sess_ents]
    add rsi, rcx
    mov rdi, rax
    mov ecx, ENT_SIZE
    rep movsb
9:  add rsp, 8
    ret

# parse "k=v&k=v" payload (rdi,rsi), keys prefixed with '!' are old flash
parse_payload:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    lea r12, [rdi + rsi]
1:  cmp rbx, r12
    jae 9f
    mov r13, rbx                      # pair start
    mov r14, rbx
2:  cmp r14, r12
    jae 3f
    cmp byte ptr [r14], '&'
    je 3f
    inc r14
    jmp 2b
3:  # pair = [r13, r14); split at '='
    mov r15, r13
4:  cmp r15, r14
    jae 7f                            # no '=': skip
    cmp byte ptr [r15], '='
    je 5f
    inc r15
    jmp 4b
5:  xor eax, eax
    cmp r15, r13
    je 7f
    cmp byte ptr [r13], '!'
    jne 6f
    inc r13
    mov eax, F_OLD_FLASH
6:  mov [rsp + 16], rax
    mov rdi, r13
    mov rsi, r15
    sub rsi, r13
    call av_urldecode
    mov [rsp], rax
    mov [rsp + 8], rdx
    lea rdi, [r15 + 1]
    mov rsi, r14
    sub rsi, rdi
    call av_urldecode
    mov rcx, rdx
    mov rdx, rax
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    mov r8, [rsp + 16]
    call set_ent
7:  lea rbx, [r14 + 1]
    jmp 1b
9:  add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# build the payload in the string builder -> (rax,rdx) arena copy
build_payload:
    push rbx
    push r12
    push r13
    call av_sb_reset
    lea rbx, [rip + sess_ents]
    mov r12, [rip + sess_n]
    xor r13d, r13d                    # wrote anything
1:  test r12, r12
    jz 9f
    test qword ptr [rbx + 32], F_OLD_FLASH
    jnz 4f
    test r13, r13
    jz 2f
    mov dil, '&'
    call av_sb_char
2:  mov r13d, 1
    test qword ptr [rbx + 32], F_NEW_FLASH
    jz 3f
    mov dil, '!'
    call av_sb_char
3:  mov rdi, [rbx]
    mov rsi, [rbx + 8]
    call av_sb_urlencode
    mov dil, '='
    call av_sb_char
    mov rdi, [rbx + 16]
    mov rsi, [rbx + 24]
    call av_sb_urlencode
4:  add rbx, ENT_SIZE
    dec r12
    jmp 1b
9:  call av_sb_finish
    pop r13
    pop r12
    pop rbx
    ret

new_id:
    sub rsp, 8
    mov edi, ID_LEN / 2
    call av_random_hex
    lea rdi, [rip + sess_id]
    mov rsi, rax
    mov ecx, ID_LEN
    rep movsb
    mov byte ptr [rdi], 0
    add rsp, 8
    ret

# ------------------------------------------------------- public session API --
# (rax,rdx) = session value for C string key rdi, or (0,0)
.globl av_session_get
av_session_get:
    push rbx
    mov rbx, rdi
    cmp qword ptr [rip + sess_active], 0
    je 8f
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call find_ent
    test rax, rax
    jz 8f
    mov rdx, [rax + 24]
    mov rax, [rax + 16]
    pop rbx
    ret
8:  xor eax, eax
    xor edx, edx
    pop rbx
    ret

# av_session_put(rdi = key C string, rsi = value, rdx = len)
.globl av_session_put
av_session_put:
    xor r8d, r8d
    jmp put_common

# av_flash(rdi = key C string, rsi = value, rdx = len)  - next request only
.globl av_flash
av_flash:
    mov r8d, F_NEW_FLASH
put_common:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    cmp qword ptr [rip + sess_active], 0
    je 9f
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, r8
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    mov rcx, r13
    mov r8, r14
    call set_ent
9:  add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_session_forget(rdi = key C string)
.globl av_session_forget
av_session_forget:
    push rbx
    mov rbx, rdi
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call del_ent
    pop rbx
    ret

# New session id (keeps data). Prevents session fixation on login.
.globl av_session_regenerate
av_session_regenerate:
    sub rsp, 8
    cmp qword ptr [rip + sess_active], 0
    je 9f
    cmp qword ptr [rip + sess_had_old], 0
    jne 1f
    lea rdi, [rip + sess_old_id]      # remember the id we loaded, delete it on save
    lea rsi, [rip + sess_id]
    mov ecx, ID_LEN + 1
    rep movsb
    mov qword ptr [rip + sess_had_old], 1
1:  call new_id
9:  add rsp, 8
    ret

# Drop all data and regenerate (logout)
.globl av_session_invalidate
av_session_invalidate:
    mov qword ptr [rip + sess_n], 0
    jmp av_session_regenerate

# (rax,rdx) = CSRF token for this session (created on first use)
.globl av_csrf_token
av_csrf_token:
    push rbx
    lea rdi, [rip + k_token]
    call av_session_get
    test rax, rax
    jnz 9f
    cmp qword ptr [rip + sess_active], 0
    je 9f
    mov edi, 20
    call av_random_hex
    mov rbx, rax
    lea rdi, [rip + k_token]
    mov rsi, rax
    mov edx, 40
    call av_session_put
    mov rax, rbx
    mov edx, 40
9:  pop rbx
    ret

# eax = 1 if SESSION_DRIVER == "redis"
sess_is_redis:
    sub rsp, 8
    cstr rdi, "SESSION_DRIVER"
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

# --------------------------------------------------- StartSession middleware --
.globl av_mw_session
av_mw_session:
    push rbx
    push r12
    push r13
    sub rsp, 64                       # binds: 4 x {ptr,len}
    mov rbx, rdi                      # next
    mov qword ptr [rip + sess_n], 0
    mov qword ptr [rip + sess_had_old], 0
    mov qword ptr [rip + sess_active], 1
    lea rdi, [rip + cookie_name]
    call av_cookie
    cmp rdx, ID_LEN
    jne .Lnew
    mov r12, rax
    mov rdi, rax
    mov rsi, rdx
    call av_is_hex
    test eax, eax
    jz .Lnew
    call sess_is_redis
    test eax, eax
    jz .Lload_db
    mov rdi, r12
    mov esi, ID_LEN
    cstr rdx, "session:"
    call av_redis_key
    mov rdi, rax
    mov rsi, rdx
    call av_redis_get
    mov r13, rdx
    jmp .Lload_done
.Lload_db:
    mov [rsp], r12
    mov qword ptr [rsp + 8], ID_LEN
    # lifetime check
    cstr rdi, "SESSION_LIFETIME"
    mov esi, 120
    call av_env_int
    imul r13, rax, 60
    call av_now
    sub rax, r13
    lea rsi, [rsp + 32]
    mov rdi, rax
    call av_itoa
    lea rcx, [rsp + 32]
    mov [rsp + 16], rcx
    mov [rsp + 24], rax
    call av_db_driver
    cmp eax, 1
    je .Lld_my
    cmp eax, 2
    je .Lld_pg
    cstr rdi, "SELECT payload FROM sessions WHERE id = ? AND last_activity > CAST(? AS INTEGER)"
    jmp .Lld_q
.Lld_my:
    cstr rdi, "SELECT payload FROM sessions WHERE id = ? AND last_activity > CAST(? AS SIGNED)"
    jmp .Lld_q
.Lld_pg:
    cstr rdi, "SELECT payload FROM sessions WHERE id = ? AND last_activity > CAST(? AS BIGINT)"
.Lld_q:
    mov rsi, rsp
    mov edx, 2
    call av_db_value
    mov r13, rdx
.Lload_done:
    # The row may be gone, but keep the id only when it exists (no fixation).
    test rax, rax
    jz .Lcheck_exists
    push rax
    sub rsp, 8
    lea rdi, [rip + sess_id]
    mov rsi, r12
    mov ecx, ID_LEN
    rep movsb
    mov byte ptr [rdi], 0
    add rsp, 8
    pop rdi
    mov rsi, r13
    call parse_payload
    jmp .Lrun
.Lcheck_exists:                       # missing or expired: brand new session
.Lnew:
    call new_id
.Lrun:
    call av_auth_via_remember         # "remember me" cookie (remember.s)
    call rbx                          # next()
    call store_previous_url
    # ---- persist
    call build_payload
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    call sess_is_redis
    test eax, eax
    jz .Lsave_db
    cstr rdi, "SESSION_LIFETIME"
    mov esi, 120
    call av_env_int
    imul r13, rax, 60                 # ttl seconds
    lea rdi, [rip + sess_id]
    mov esi, ID_LEN
    cstr rdx, "session:"
    call av_redis_key
    mov rdi, rax
    mov rsi, rdx
    mov rdx, [rsp + 16]
    mov rcx, [rsp + 24]
    mov r8, r13
    xor r9d, r9d
    call av_redis_set
    cmp qword ptr [rip + sess_had_old], 0
    je 1f
    lea rdi, [rip + sess_old_id]
    mov esi, ID_LEN
    cstr rdx, "session:"
    call av_redis_key
    mov rdi, rax
    mov rsi, rdx
    call av_redis_del
    jmp 1f
.Lsave_db:
    lea rax, [rip + sess_id]
    mov [rsp], rax
    mov qword ptr [rsp + 8], ID_LEN
    sub rsp, 32
    call av_now
    mov rdi, rax
    mov rsi, rsp
    call av_itoa
    mov rdi, rsp
    mov rsi, rax
    call av_dup
    add rsp, 32
    mov [rsp + 32], rax
    mov [rsp + 40], rdx
    lea rdi, [rip + k_auth]           # user_id column (log out other devices)
    call av_session_get
    mov [rsp + 48], rax
    mov [rsp + 56], rdx
    call av_db_driver
    cmp eax, 1
    je .Lsv_my
    cmp eax, 2
    je .Lsv_pg
    cstr rdi, "INSERT INTO sessions (id, payload, last_activity, user_id) VALUES (?, ?, CAST(? AS INTEGER), CAST(? AS INTEGER)) ON CONFLICT(id) DO UPDATE SET payload = excluded.payload, last_activity = excluded.last_activity, user_id = excluded.user_id"
    jmp .Lsv_run
.Lsv_my:
    cstr rdi, "INSERT INTO sessions (id, payload, last_activity, user_id) VALUES (?, ?, CAST(? AS SIGNED), CAST(? AS SIGNED)) ON DUPLICATE KEY UPDATE payload = VALUES(payload), last_activity = VALUES(last_activity), user_id = VALUES(user_id)"
    jmp .Lsv_run
.Lsv_pg:
    cstr rdi, "INSERT INTO sessions (id, payload, last_activity, user_id) VALUES (?, ?, CAST(? AS BIGINT), CAST(? AS BIGINT)) ON CONFLICT(id) DO UPDATE SET payload = excluded.payload, last_activity = excluded.last_activity, user_id = excluded.user_id"
.Lsv_run:
    mov rsi, rsp
    mov edx, 4
    call av_db_run
    cmp qword ptr [rip + sess_had_old], 0
    je 1f
    lea rax, [rip + sess_old_id]
    mov [rsp], rax
    cstr rdi, "DELETE FROM sessions WHERE id = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_run
1:  # ---- cookie
    call av_sb_reset
    lea rdi, [rip + cookie_name]
    call av_sb_cstr
    mov dil, '='
    call av_sb_char
    lea rdi, [rip + sess_id]
    mov esi, ID_LEN
    call av_sb_mem
    cstr rdi, "; Path=/; HttpOnly; SameSite=Lax; Max-Age="
    call av_sb_cstr
    cstr rdi, "SESSION_LIFETIME"
    mov esi, 120
    call av_env_int
    imul rdi, rax, 60
    call av_sb_int
    call av_is_secure
    test eax, eax
    jz 2f
    cstr rdi, "; Secure"
    call av_sb_cstr
2:  call av_sb_finish
    mov rsi, rax
    # rdx = len already
    cstr rdi, "Set-Cookie"
    call av_add_header
    mov qword ptr [rip + sess_active], 0
    add rsp, 64
    pop r13
    pop r12
    pop rbx
    ret

# ------------------------------------------------------- CSRF middleware ----
.globl av_mw_csrf
av_mw_csrf:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    call av_method
    mov r12, rax
    mov r13, rdx
    mov rdi, r12
    mov rsi, r13
    cstr rdx, "GET"
    call av_streq_cstr
    test eax, eax
    jnz .Lpass
    mov rdi, r12
    mov rsi, r13
    cstr rdx, "HEAD"
    call av_streq_cstr
    test eax, eax
    jnz .Lpass
    mov rdi, r12
    mov rsi, r13
    cstr rdx, "OPTIONS"
    call av_streq_cstr
    test eax, eax
    jnz .Lpass
    call av_path
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "/api/"
    call av_starts_with
    test eax, eax
    jnz .Lpass
    lea rdi, [rip + k_token]
    call av_input
    test rax, rax
    jnz 1f
    cstr rdi, "X-CSRF-TOKEN"
    call av_header
    test rax, rax
    jz .Lfail
1:  mov r12, rax
    mov r13, rdx
    lea rdi, [rip + k_token]
    call av_session_get
    test rax, rax
    jz .Lfail
    cmp rdx, r13
    jne .Lfail
    mov rdi, rax
    mov rsi, r12
    call av_memeq_ct
    test eax, eax
    jz .Lfail
.Lpass:
    mov rax, rbx
    pop r13
    pop r12
    pop rbx
    jmp rax
.Lfail:
    mov edi, 419
    call av_abort
    pop r13
    pop r12
    pop rbx
    ret

# ================================================================ auth =====
# (rax,rdx) = id of the authenticated user (session or API token), or (0,0)
.globl av_auth_id
av_auth_id:
    mov rax, [rip + token_uid_p]
    test rax, rax
    jz 1f
    mov rdx, [rip + token_uid_l]
    ret
1:  lea rdi, [rip + k_auth]
    jmp av_session_get

# Check credentials without logging in.
# av_auth_validate(rdi = email, rsi = len, rdx = password, rcx = len) -> (id) or (0,0)
.globl av_auth_validate
av_auth_validate:
    push rbx
    push r12
    push r13
    sub rsp, 48                       # [0] email bind [16] new hash bind [32] stored hash
    test rdi, rdi
    jz 8f
    test rdx, rdx
    jz 8f
    mov [rsp], rdi
    mov [rsp + 8], rsi
    mov r12, rdx
    mov r13, rcx
    cstr rdi, "SELECT password FROM users WHERE email = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    test rax, rax
    jnz 1f
    mov rdi, r12                      # unknown user: spend the same time hashing
    mov rsi, r13
    call av_hash_password
    jmp 8f
1:  mov [rsp + 32], rax
    mov [rsp + 40], rdx
    mov rcx, rdx
    mov rdx, rax
    mov rdi, r12
    mov rsi, r13
    call av_verify_password
    test eax, eax
    jz 8f
    # Hash::needsRehash -> upgrade the stored hash (driver or cost changed)
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    call av_needs_rehash
    test eax, eax
    jz 2f
    mov rdi, r12
    mov rsi, r13
    call av_hash_password
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    mov rax, [rsp]                    # binds: new hash, email
    mov rdx, [rsp + 8]
    mov [rsp + 32], rax
    mov [rsp + 40], rdx
    cstr rdi, "UPDATE users SET password = ? WHERE email = ?"
    lea rsi, [rsp + 16]
    mov edx, 2
    call av_db_run
2:  cstr rdi, "SELECT id FROM users WHERE email = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  add rsp, 48
    pop r13
    pop r12
    pop rbx
    ret

# Log in by id: av_auth_login(rdi = id, rsi = len)
.globl av_auth_login
av_auth_login:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_session_regenerate
    lea rdi, [rip + k_auth]
    mov rsi, rbx
    mov rdx, r12
    call av_session_put
    lea rdi, [rip + k_token]          # rotate the CSRF token too
    call av_session_forget
    add rsp, 8
    pop r12
    pop rbx
    ret

# rax = 1 on success: av_auth_attempt(email p,l, password p,l)
.globl av_auth_attempt
av_auth_attempt:
    sub rsp, 8
    call av_auth_validate
    test rax, rax
    jz 9f
    mov rdi, rax
    mov rsi, rdx
    call av_auth_login
    mov eax, 1
9:  add rsp, 8
    ret

.globl av_auth_logout
av_auth_logout:
    sub rsp, 8
    call av_auth_forget_remember
    add rsp, 8
    jmp av_session_invalidate

# Issue a new API token for user id (rdi,rsi): stores sha256(token), returns plain
.globl av_auth_issue_token
av_auth_issue_token:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov [rsp + 16], rdi
    mov [rsp + 24], rsi
    mov edi, 32
    call av_random_hex                # 64 hex chars
    mov rbx, rax
    mov r12, rdx
    mov rdi, rax
    mov rsi, rdx
    call av_sha256_hex
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "UPDATE users SET api_token = ? WHERE id = ?"
    mov rsi, rsp
    mov edx, 2
    call av_db_run
    mov rax, rbx
    mov rdx, r12
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

# auth middleware (web: redirect to /login, API: 401 JSON)
.globl av_mw_auth
av_mw_auth:
    push rbx
    mov rbx, rdi
    call av_auth_id
    test rax, rax
    jz 1f
    mov rax, rbx
    pop rbx
    jmp rax
1:  call av_wants_json
    test eax, eax
    jz 2f
    mov edi, 401
    call av_abort
    pop rbx
    ret
2:  cstr rdi, "/login"
    call av_redirect
    pop rbx
    ret

# `verified` middleware (MustVerifyEmail): unverified users go to the notice
# page; JSON clients get 409 "Your email address is not verified."
.globl av_mw_verified
av_mw_verified:
    push rbx
    mov rbx, rdi
    strlit rdi, rsi, "email_verified_at"
    call av_auth_user_col
    test rdx, rdx
    jz 1f
    mov rax, rbx
    pop rbx
    jmp rax
1:  call av_wants_json
    test eax, eax
    jz 2f
    mov edi, 409
    cstr rsi, "Your email address is not verified."
    call av_abort_msg
    pop rbx
    ret
2:  cstr rdi, "/verify-email"
    call av_redirect
    pop rbx
    ret

# guest middleware: logged-in users go to /dashboard
.globl av_mw_guest
av_mw_guest:
    push rbx
    mov rbx, rdi
    call av_auth_id
    test rax, rax
    jnz 1f
    mov rax, rbx
    pop rbx
    jmp rax
1:  cstr rdi, "/dashboard"
    call av_redirect
    pop rbx
    ret

# auth:token middleware - "Authorization: Bearer <token>"
.globl av_mw_token
av_mw_token:
    push rbx
    push r12
    push r13
    sub rsp, 16
    mov rbx, rdi
    cstr rdi, "Authorization"
    call av_header
    mov r12, rax
    mov r13, rdx
    cmp r13, 8
    jbe 8f
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "Bearer "
    call av_starts_with
    test eax, eax
    jz 8f
    lea rdi, [r12 + 7]
    lea rsi, [r13 - 7]
    call av_trim
    test rdx, rdx
    jz 8f
    mov rdi, rax
    mov rsi, rdx
    call av_sha256_hex
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "SELECT id FROM users WHERE api_token = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    test rax, rax
    jz 8f
    mov [rip + token_uid_p], rax
    mov [rip + token_uid_l], rdx
    mov rax, rbx
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    jmp rax
8:  cstr rdi, "WWW-Authenticate"
    strlit rsi, rdx, "Bearer"
    call av_add_header
    mov edi, 401
    call av_abort
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret
