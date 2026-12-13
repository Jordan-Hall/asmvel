# remember.s - "Remember me" (Laravel's recaller cookie)
#
# On login with remember=on, a random 60-char token is made. users.remember_token
# holds its SHA-256, and the browser gets "remember_web" = Crypt::encryptString
# ("<id>|<token>") for 400 days. When a request has no logged-in session,
# StartSession decrypts the cookie, checks the token in constant time and logs
# the user in again. Logout, a password reset or a bad cookie ends it.
.include "asmvel.inc"

.set REMEMBER_AGE, 34560000           # 400 days (Laravel: 576000 minutes)

.text
# av_auth_remember(rdi = user id p, rsi = len)
.globl av_auth_remember
av_auth_remember:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 40
    mov rbx, rdi
    mov r12, rsi
    mov edi, 30
    call av_random_hex                # 60 hex chars
    mov r13, rax
    mov r14, rdx
    mov rdi, rax
    mov rsi, rdx
    call av_sha256_hex
    mov [rsp], rax
    mov [rsp + 8], rdx
    mov [rsp + 16], rbx
    mov [rsp + 24], r12
    cstr rdi, "UPDATE users SET remember_token = ? WHERE id = CAST(? AS INTEGER)"
    mov rsi, rsp
    mov edx, 2
    call av_db_run
    call av_sb_reset
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    mov edi, '|'
    call av_sb_char
    mov rdi, r13
    mov rsi, r14
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_encrypt
    mov rdi, rax
    mov rsi, rdx
    mov edx, REMEMBER_AGE
    call set_cookie
    add rsp, 40
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# Called by StartSession before the route runs: log in from the cookie when
# the session has no user.
.globl av_auth_via_remember
av_auth_via_remember:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                       # [0] id bind  [16] sha256(token)
    lea rdi, [rip + k_auth]
    call av_session_get
    test rax, rax
    jnz 9f
    lea rdi, [rip + rem_name]
    call av_cookie
    test rdx, rdx
    jz 9f
    mov rdi, rax
    mov rsi, rdx
    call av_decrypt
    test rax, rax
    jz 8f
    mov rbx, rax                      # "id|token"
    mov r12, rdx
    mov rdi, rax
    mov rcx, rdx
    mov al, '|'
    repne scasb
    jne 8f
    lea r13, [rdi - 1]                # the '|'
    mov r14, r13
    sub r14, rbx                      # id length
    jz 8f
    mov rdi, rbx
    mov rsi, r14
    call av_is_numeric
    test eax, eax
    jz 8f
    lea r15, [r13 + 1]                # token
    lea rsi, [rbx + r12]
    sub rsi, r15
    mov rdi, r15
    call av_sha256_hex
    mov [rsp + 16], rax
    mov [rsp], rbx
    mov [rsp + 8], r14
    cstr rdi, "SELECT remember_token FROM users WHERE id = CAST(? AS INTEGER)"
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    test rax, rax
    jz 8f
    cmp rdx, 64
    jne 8f
    mov rdi, rax
    mov rsi, [rsp + 16]
    mov edx, 64
    call av_memeq_ct
    test eax, eax
    jz 8f
    mov rdi, rbx
    mov rsi, r14
    call av_auth_login
    jmp 9f
8:  xor edi, edi                      # stale or forged: drop the cookie
    xor esi, esi
    xor edx, edx
    call set_cookie
9:  add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# On logout: invalidate every remember cookie of the user, drop this one.
.globl av_auth_forget_remember
av_auth_forget_remember:
    push rbx
    sub rsp, 16
    lea rdi, [rip + k_auth]
    call av_session_get
    test rax, rax
    jz 1f
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "UPDATE users SET remember_token = NULL WHERE id = CAST(? AS INTEGER)"
    mov rsi, rsp
    mov edx, 1
    call av_db_run
1:  lea rdi, [rip + rem_name]
    call av_cookie
    test rdx, rdx
    jz 2f
    xor edi, edi
    xor esi, esi
    xor edx, edx
    call set_cookie
2:  add rsp, 16
    pop rbx
    ret

# set_cookie(rdi = value p, rsi = len, rdx = Max-Age)
set_cookie:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call av_sb_reset
    lea rdi, [rip + rem_name]
    call av_sb_cstr
    mov edi, '='
    call av_sb_char
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    cstr rdi, "; Path=/; HttpOnly; SameSite=Lax; Max-Age="
    call av_sb_cstr
    mov rdi, r13
    call av_sb_int
    call av_is_secure
    test eax, eax
    jz 1f
    cstr rdi, "; Secure"
    call av_sb_cstr
1:  call av_sb_finish
    mov rsi, rax
    cstr rdi, "Set-Cookie"
    call av_add_header
    pop r13
    pop r12
    pop rbx
    ret

.section .rodata
rem_name: .asciz "remember_web"
k_auth:   .asciz "_auth_id"
